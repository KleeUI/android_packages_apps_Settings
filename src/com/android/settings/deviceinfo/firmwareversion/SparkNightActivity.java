/*
 * Copyright 2026 The KleeUI Project
 * SPDX-License-Identifier: Apache-2.0
 */

package com.android.settings.deviceinfo.firmwareversion;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.os.UserManager;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.widget.FrameLayout;
import android.widget.ImageView;

import com.android.settings.R;
import com.android.settings.Utils;

import java.util.Random;

/** A private fireworks display reached through the Android version preference. */
public final class SparkNightActivity extends Activity {
    private Sky mSky;

    public static Intent launchIntent(Context context) {
        return new Intent(context, SparkNightActivity.class).setAction(Intent.ACTION_MAIN)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (restricted()) {
            finish();
            return;
        }
        getWindow().setDecorFitsSystemWindows(false);
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xff091448);
        ImageView night = new ImageView(this);
        night.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        night.setScaleType(ImageView.ScaleType.MATRIX);
        night.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> {
            if (night.getDrawable() == null) return;
            int width = night.getDrawable().getIntrinsicWidth();
            int height = night.getDrawable().getIntrinsicHeight();
            float factor = Math.max((float) (r - l) / width, (float) (b - t) / height);
            android.graphics.Matrix transform = new android.graphics.Matrix();
            transform.setScale(factor, factor);
            transform.postTranslate((r - l - width * factor) / 2f, (b - t - height * factor) * .64f);
            night.setImageMatrix(transform);
        });
        night.setImageResource(R.drawable.klee_spark_night);
        root.addView(night, -1, -1);
        mSky = new Sky(this);
        root.addView(mSky, -1, -1);
        setContentView(root);
        WindowInsetsController bars = getWindow().getInsetsController();
        if (bars != null) {
            bars.setSystemBarsBehavior(
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            bars.hide(WindowInsets.Type.systemBars());
        }
    }

    private boolean restricted() {
        UserManager users = getSystemService(UserManager.class);
        return Utils.isMonkeyRunning() || users == null
                || users.hasUserRestriction(UserManager.DISALLOW_FUN);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (restricted() || mSky == null) {
            finish();
            return;
        }
        mSky.start();
    }

    @Override
    protected void onPause() {
        if (mSky != null) mSky.stop();
        super.onPause();
    }

    private static final class Sky extends View {
        private static final int CREAM = 0xffffeac0;
        private static final int[] COLORS = {
                0xffff694e, 0xffffbe46, 0xffff81ac, 0xff7bf3dd, 0xffab9bff
        };
        private static final int MAX_BURSTS = 12;
        private final Burst[] mBursts = new Burst[MAX_BURSTS];
        private final Paint mPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint mText = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path mLeaf = new Path();
        private final Path mStar = new Path();
        private final Random mRandom = new Random();
        private final float mDensity;
        private final String mHint, mBrand, mTitle;
        private final float[] mDust = new float[3 * 56];
        private Insets mSafe = Insets.NONE;
        private boolean mActive, mHolding, mMotion;
        private int mNext, mPointer = -1;
        private float mX, mY;
        private boolean mTap;
        private long mStart, mNextShot;
        private final Runnable mShow = new Runnable() {
            @Override
            public void run() {
                if (!mActive || !mHolding || !mMotion) return;
                final float radius = Math.min(getWidth(), getHeight()) * .17f;
                double a = mNext * 2.4;
                shoot(mX + radius * (float) Math.cos(a),
                        mY + radius * (float) Math.sin(a), false);
                postDelayed(this, 235);
            }
        };

        Sky(Context context) {
            super(context);
            mDensity = getResources().getDisplayMetrics().density;
            mTitle = getResources().getString(R.string.klee_spark_name);
            mHint = getResources().getString(R.string.klee_spark_hint);
            mBrand = getResources().getString(R.string.klee_firmware_brand)
                    + "  ·  Android " + Build.VERSION.RELEASE_OR_PREVIEW_DISPLAY;
            setContentDescription(getResources().getString(R.string.klee_spark_name)
                    + ". " + mHint);
            setClickable(true);
            setFocusable(true);
            setOnLongClickListener(v -> {
                if (mPointer < 0) {
                    mX = getWidth() / 2f;
                    mY = getHeight() * .36f;
                    salute();
                } else {
                    mHolding = true;
                    if (mMotion) mShow.run(); else shoot(mX, mY, true);
                }
                return true;
            });
            mText.setTextAlign(Paint.Align.CENTER);
            mText.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
            mText.setShadowLayer(4 * mDensity, 0, mDensity, 0xe5090e30);
            mPaint.setStrokeCap(Paint.Cap.ROUND);
            for (int i = 0; i < mDust.length; i++) mDust[i] = mRandom.nextFloat();
            for (int i = 0; i < MAX_BURSTS; i++) mBursts[i] = new Burst();
            // One rounded, heart-shaped leaf. Four copies make the KleeUI crest.
            mLeaf.moveTo(0, -.10f);
            mLeaf.cubicTo(-.10f, -.23f, -.53f, -.51f, -.43f, -.78f);
            mLeaf.cubicTo(-.37f, -1.01f, -.12f, -1.05f, 0, -.87f);
            mLeaf.cubicTo(.12f, -1.05f, .37f, -1.01f, .43f, -.78f);
            mLeaf.cubicTo(.53f, -.51f, .10f, -.23f, 0, -.10f);
            mLeaf.close();
            mStar.moveTo(0, -1);
            mStar.quadTo(.11f, -.11f, .77f, 0);
            mStar.quadTo(.11f, .11f, 0, 1);
            mStar.quadTo(-.11f, .11f, -.77f, 0);
            mStar.quadTo(-.11f, -.11f, 0, -1);
        }

        @Override
        public WindowInsets onApplyWindowInsets(WindowInsets insets) {
            mSafe = insets.getInsetsIgnoringVisibility(WindowInsets.Type.displayCutout()
                    | WindowInsets.Type.systemBars());
            invalidate();
            return insets;
        }

        void start() {
            mActive = true;
            mMotion = ValueAnimator.areAnimatorsEnabled();
            mStart = SystemClock.uptimeMillis();
            if (getWidth() > 0) salute();
        }

        void stop() {
            mActive = false;
            mTap = false;
            endTouch();
            cancelLongPress();
        }

        @Override
        protected void onSizeChanged(int w, int h, int oldW, int oldH) {
            if (mActive && w > 0 && h > 0) salute();
        }

        private void salute() {
            mNext = 0;
            mNextShot = 0;
            for (Burst b : mBursts) b.born = 0;
            launch(.50f, .365f, .29f, 0, 0, true);
            launch(.19f, .236f, .135f, 1, 440, false);
            launch(.82f, .475f, .16f, 2, 810, false);
            launch(.79f, .253f, .085f, 3, 1220, false);
            launch(.21f, .502f, .105f, 4, 1520, false);
            invalidate();
        }

        private void launch(float x, float y, float size, int color, int delay, boolean clover) {
            float w = getWidth(), h = getHeight();
            Burst b = mBursts[mNext++ % MAX_BURSTS];
            b.x = Math.max(.04f, Math.min(.96f, x)) * w;
            b.y = Math.max(.07f, Math.min(.68f, y)) * h;
            b.r = size * Math.min(w, h * 1.05f);
            b.clover = clover;
            b.color = COLORS[color % COLORS.length];
            b.glow = new RadialGradient(0, 0, 1, b.color, b.color & 0xffffff,
                    Shader.TileMode.CLAMP);
            b.born = SystemClock.uptimeMillis() + delay;
            b.rotation = mRandom.nextFloat() * 6.28f;
        }

        private void shoot(float x, float y, boolean tap) {
            if (!mActive || getWidth() == 0 || getHeight() == 0) return;
            if (!mMotion) {
                for (Burst b : mBursts) b.born = 0;
            }
            launch(x / getWidth(), y / getHeight(), tap ? .24f : .145f,
                    mNext, 0, tap || mNext % 3 == 0);
            mNextShot = SystemClock.uptimeMillis() + 3000;
            invalidate();
        }

        @Override
        public boolean performClick() {
            super.performClick();
            shoot(mTap ? mX : getWidth() * .5f, mTap ? mY : getHeight() * .36f, true);
            mTap = false;
            performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
            return true;
        }

        private void endTouch() {
            mHolding = false;
            mPointer = -1;
            removeCallbacks(mShow);
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            int action = event.getActionMasked();
            if (action == MotionEvent.ACTION_DOWN) mPointer = event.getPointerId(0);
            int index = event.findPointerIndex(mPointer);
            if (index >= 0) {
                mX = event.getX(index);
                mY = event.getY(index);
            }
            mTap = action == MotionEvent.ACTION_UP && !mHolding && index >= 0;
            boolean handled = super.onTouchEvent(event);
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL
                    || (action == MotionEvent.ACTION_POINTER_UP && index == event.getActionIndex())) {
                endTouch();
            }
            return handled;
        }

        private void clover(Canvas c, float radius, int color, int alpha, float tilt) {
            c.save();
            c.rotate(tilt);
            c.scale(radius, radius);
            mPaint.setColor(color);
            mPaint.setAlpha(alpha);
            for (int i = 0; i < 4; i++) {
                c.drawPath(mLeaf, mPaint);
                c.rotate(90);
            }
            mPaint.setColor(CREAM);
            mPaint.setAlpha(alpha);
            c.drawCircle(0, 0, .086f, mPaint);
            c.restore();
        }

        private void sparkle(Canvas c, float x, float y, float size, int alpha) {
            mPaint.setColor(CREAM);
            mPaint.setAlpha(alpha);
            c.save();
            c.translate(x, y);
            c.scale(size, size);
            c.drawPath(mStar, mPaint);
            c.restore();
        }

        @Override
        protected void onDraw(Canvas c) {
            final float w = getWidth(), h = getHeight();
            final float scale = Math.min(mDensity, Math.min(w, h) / 332f);
            final long now = SystemClock.uptimeMillis();
            final float time = mMotion ? (now - mStart) / 1000f : 1.25f;
            if (mActive && mMotion && time > 3.4f && now >= mNextShot && !mHolding) {
                launch(.18f + mRandom.nextFloat() * .64f, .22f + mRandom.nextFloat() * .30f,
                        .105f + mRandom.nextFloat() * .08f, mNext, 0, mNext % 3 == 0);
                mNextShot = now + 2250;
            }
            // Small warm motes drift up from the water. No physics depends on frame rate.
            for (int i = 0; i < mDust.length; i += 3) {
                float z = mDust[i + 2];
                float y = (mDust[i + 1] + time * (.01f + z * .018f)) % 1f;
                float x = mDust[i] * w + 9 * scale * (float) Math.sin(time + i);
                sparkle(c, x, h * (.92f - y * .78f), scale * (1 + 2.7f * z),
                        (int) (165 * Math.sin(Math.PI * y)));
            }
            for (Burst b : mBursts) {
                if (b.born == 0) continue;
                float age = mMotion ? (now - b.born) / 1000f : 1f;
                if (age >= 0 && age < 2.8f) drawBurst(c, b, age, scale);
            }
            c.save();
            c.translate((w + mSafe.left - mSafe.right) / 2f,
                    Math.max(h * .36f, mSafe.top + 58 * scale));
            float crest = Math.min(w * .13f, h * .105f);
            c.save();
            float halo = crest * 1.42f;
            c.scale(halo, halo);
            mPaint.setColor(0xbb111744);
            c.drawCircle(0, 0, 1f, mPaint);
            mPaint.setStyle(Paint.Style.STROKE);
            mPaint.setStrokeWidth(.013f);
            mPaint.setColor(0xffffd690);
            c.drawCircle(0, 0, .992f, mPaint);
            mPaint.setStrokeWidth(.005f);
            c.drawCircle(0, 0, .936f, mPaint);
            mPaint.setStyle(Paint.Style.FILL);
            c.restore();
            for (int a = 0; a < 4; a++) {
                sparkle(c, 0, -halo, 6 * scale, 255);
                c.rotate(90);
            }
            float tilt = -10f + 4 * (float) Math.sin(time * 1.3);
            clover(c, crest * 1.07f, CREAM, 255, tilt);
            clover(c, crest, 0xffec493a, 255, tilt);
            clover(c, crest * .48f, CREAM, 255, tilt);
            c.restore();

            float x = (w + mSafe.left - mSafe.right) / 2f;
            mText.setColor(CREAM);
            mText.setLetterSpacing(.14f);
            mText.setTextSize(14 * scale);
            c.drawText(mBrand, x, Math.max(h * .11f, mSafe.top + 22 * scale), mText);
            mText.setTextSize(17 * scale);
            mText.setLetterSpacing(.08f);
            mText.setColor(Color.WHITE);
            c.drawText(mTitle, x,
                    h - mSafe.bottom - 51 * scale, mText);
            mText.setTextSize(12 * scale);
            mText.setLetterSpacing(.05f);
            mText.setColor(0xffffdfab);
            c.drawText(mHint, x, h - mSafe.bottom - 26 * scale, mText);
            if (mActive && mMotion) postInvalidateDelayed(24);
        }

        private void drawBurst(Canvas c, Burst b, float age, float scale) {
            if (age < .42f) {
                float t = age / .42f;
                float from = getHeight() * .745f;
                float y = b.y + (from - b.y) * (1 - t) * (1 - t);
                mPaint.setColor(b.color);
                mPaint.setStrokeWidth(scale * 1.3f);
                c.drawLine(b.x, y, b.x, y + scale * 30 * (1 - t), mPaint);
                sparkle(c, b.x, y, scale * 6, 255);
                return;
            }
            float t = (age - .42f) / 2.38f;
            float spread = 1f - (float) Math.pow(1f - t, 5);
            float opacity = Math.min(1f, (1 - t) * 1.55f);
            c.save();
            c.translate(b.x, b.y);
            c.save();
            float size = b.r * (spread + .45f);
            c.scale(size, size);
            mPaint.setShader(b.glow);
            mPaint.setAlpha((int) (118 * (1 - t)));
            c.drawCircle(0, 0, 1, mPaint);
            mPaint.setShader(null);
            c.restore();
            // Ring, shorter inner rays and the four lobes share a ballistic falloff.
            int rays = b.clover ? 80 : 52;
            for (int i = 0; i < rays; i++) {
                double a = Math.PI * 2 * i / rays + b.rotation;
                float shape = b.clover ? .79f + .21f * (float) Math.cos(4 * a + .7f) : 1;
                float length = b.r * shape * (i % 3 == 0 ? .67f : 1f) * (1 - .09f * mDust[i]);
                float dx = length * (float) Math.cos(a);
                float dy = length * (float) Math.sin(a);
                float fall = b.r * t * t * (.45f + mDust[i] * .55f);
                float x = dx * spread, y = dy * spread + fall;
                float trail = (.13f + .45f * (1 - spread)) * (1 - t);
                mPaint.setStrokeWidth(scale * (i % 3 == 0 ? .78f : 1.2f));
                mPaint.setColor(i % 4 == 0 ? CREAM : b.color);
                mPaint.setAlpha((int) (220 * opacity));
                c.drawLine(x - dx * trail, y - dy * trail - fall * .2f, x, y, mPaint);
                if (i % 7 == 0) {
                    sparkle(c, x, y, scale * (2.1f + 2.4f * mDust[i]), (int) (255 * opacity));
                } else {
                    mPaint.setColor(CREAM);
                    mPaint.setAlpha((int) (215 * opacity));
                    c.drawCircle(x, y, 1.05f * scale, mPaint);
                }
            }
            if (b.clover) {
                clover(c, b.r * .34f * spread, CREAM, (int) (255 * opacity), t * 60 - 30);
                clover(c, b.r * .30f * spread, b.color, (int) (255 * opacity), t * 60 - 30);
            }
            c.restore();
        }

        private static final class Burst {
            long born;
            float x, y, r, rotation;
            int color;
            boolean clover;
            RadialGradient glow;
        }
    }
}
