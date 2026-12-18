/*
 * Copyright 2026 The KleeUI Project
 * SPDX-License-Identifier: Apache-2.0
 */
package com.android.settings.homepage;

import android.accounts.Account;
import android.accounts.AccountManager;
import android.accounts.AuthenticatorDescription;
import android.accounts.OnAccountsUpdateListener;
import android.app.Activity;
import android.app.admin.DevicePolicyManager;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.database.ContentObserver;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.UserManager;
import android.provider.ContactsContract;
import android.provider.ContactsContract.CommonDataKinds.Photo;
import android.provider.ContactsContract.CommonDataKinds.StructuredName;
import android.provider.ContactsContract.Data;
import android.provider.ContactsContract.Profile;
import android.provider.ContactsContract.RawContacts;
import android.provider.Settings;
import android.view.View;
import android.widget.ImageView;
import android.widget.TextView;
import android.widget.Toast;

import androidx.appcompat.app.AlertDialog;

import com.android.settings.R;
import com.android.settings.accounts.AddAccountSettings;
import com.android.settingslib.utils.ThreadUtils;

import java.util.Arrays;

/** Routes the homepage card through the current user's system account flow. */
final class KleeAccountHeader {
    private static final String GOOGLE = "com.google";

    enum State { SIGN_IN, MANAGE, UNAVAILABLE, RESTRICTED }

    private final Activity mActivity;
    private final ImageView mAvatar;
    private final TextView mTitle;
    private final TextView mSummary;
    private int mGeneration;
    private int mPhotoGeneration;
    private AlertDialog mDialog;
    private boolean mActive;
    private boolean mWatchingContacts;
    private boolean mWatchingAccounts;
    private final Handler mHandler = new Handler(Looper.getMainLooper());
    private final Runnable mRefreshPhoto = this::loadPhoto;
    private final OnAccountsUpdateListener mAccountListener = accounts -> {
        if (mActive) {
            clearIdentity();
            refresh(false);
        }
    };
    private final ContentObserver mProfileObserver = new ContentObserver(mHandler) {
        @Override
        public void onChange(boolean selfChange) {
            if (mActive && mWatchingContacts) {
                mHandler.removeCallbacks(mRefreshPhoto);
                mHandler.postDelayed(mRefreshPhoto, 750);
            }
        }
    };

    KleeAccountHeader(Activity activity) {
        mActivity = activity;
        View card = activity.requireViewById(R.id.klee_google_card);
        mTitle = card.requireViewById(R.id.klee_google_title);
        mSummary = card.requireViewById(R.id.klee_google_summary);
        mAvatar = card.requireViewById(R.id.klee_google_avatar);
        card.setOnClickListener(v -> refresh(true));
    }

    void start() {
        if (mActive) return;
        mActive = true;
        try {
            AccountManager.get(mActivity).addOnAccountsUpdatedListener(
                    mAccountListener, mHandler, false, new String[]{GOOGLE});
            mWatchingAccounts = true;
        } catch (SecurityException ignored) {
            // A restricted profile may only read account state on resume.
        }
        refresh(false);
    }

    void stop() {
        mActive = false;
        ++mGeneration;
        if (mWatchingAccounts) {
            AccountManager.get(mActivity).removeOnAccountsUpdatedListener(mAccountListener);
            mWatchingAccounts = false;
        }
        clearIdentity();
        if (mDialog != null) {
            mDialog.dismiss();
            mDialog = null;
        }
    }

    private void refresh(boolean open) {
        // Re-check on tap: an authenticator or account may have changed since onResume.
        final int request = ++mGeneration;
        final Context context = mActivity.getApplicationContext();
        ThreadUtils.postOnBackgroundThread(() -> {
            State state = readState(context);
            ThreadUtils.postOnMainThread(() -> {
                if (request != mGeneration || mActivity.isFinishing() || mActivity.isDestroyed()) {
                    return;
                }
                bind(state);
                if (open) {
                    open(state);
                }
            });
        });
    }

    static State readState(Context context) {
        try {
            AccountManager manager = AccountManager.get(context);
            if (manager.getAccountsByType(GOOGLE).length > 0) {
                return State.MANAGE;
            }
            DevicePolicyManager policy = context.getSystemService(DevicePolicyManager.class);
            String[] disabled = policy == null ? null : policy.getAccountTypesWithManagementDisabled();
            if (context.getSystemService(UserManager.class)
                    .hasUserRestriction(UserManager.DISALLOW_MODIFY_ACCOUNTS)
                    || (disabled != null && Arrays.asList(disabled).contains(GOOGLE))) {
                return State.RESTRICTED;
            }
            for (AuthenticatorDescription auth : manager.getAuthenticatorTypes()) {
                if (GOOGLE.equals(auth.type) && ("com.google.android.gms".equals(auth.packageName)
                        || "com.google.android.gsf.login".equals(auth.packageName))) {
                    return State.SIGN_IN;
                }
            }
        } catch (SecurityException e) {
            return State.RESTRICTED;
        }
        return State.UNAVAILABLE;
    }

    private void bind(State state) {
        mTitle.setText(state == State.MANAGE
                ? R.string.klee_google_signed_in : R.string.klee_sign_in);
        int summary = switch (state) {
            case SIGN_IN -> R.string.klee_google_subtitle;
            case MANAGE -> R.string.klee_google_manage;
            case RESTRICTED -> R.string.klee_google_blocked;
            case UNAVAILABLE -> R.string.klee_google_missing;
        };
        mSummary.setText(summary);
        if (state != State.MANAGE) {
            stopPhotos();
            mAvatar.setImageResource(R.drawable.klee_settings_avatar);
        } else if (!mWatchingContacts) {
            mAvatar.setImageResource(R.drawable.ic_account_circle_24dp);
            try {
                mActivity.getContentResolver().registerContentObserver(
                        ContactsContract.AUTHORITY_URI, true, mProfileObserver);
                mWatchingContacts = true;
            } catch (SecurityException ignored) {
                // The settings data provider may still have a picture.
            }
            loadPhoto();
        }
    }

    private void stopPhotos() {
        ++mPhotoGeneration;
        mHandler.removeCallbacks(mRefreshPhoto);
        if (mWatchingContacts) {
            mActivity.getContentResolver().unregisterContentObserver(mProfileObserver);
            mWatchingContacts = false;
        }
    }

    private void clearIdentity() {
        stopPhotos();
        mTitle.setText(R.string.klee_google_signed_in);
        mAvatar.setImageResource(R.drawable.ic_account_circle_24dp);
    }

    private void loadPhoto() {
        final int request = ++mPhotoGeneration;
        final Context context = mActivity.getApplicationContext();
        ThreadUtils.postOnBackgroundThread(() -> {
            Identity identity = lookupIdentity(context);
            mHandler.post(() -> {
                if (!mActive || request != mPhotoGeneration) return;
                if (identity.avatar != null) {
                    mAvatar.setImageBitmap(identity.avatar);
                } else {
                    mAvatar.setImageResource(R.drawable.ic_account_circle_24dp);
                }
                mTitle.setText(identity.name == null || identity.name.isBlank()
                        ? context.getString(R.string.klee_google_signed_in) : identity.name);
            });
        });
    }

    private static final class Identity {
        String name;
        Bitmap avatar;
    }

    // Use the current user's first Google account. Never mix in the aggregate profile,
    // photos from other raw contacts, or a work profile belonging to another user.
    private static Identity lookupIdentity(Context context) {
        Identity result = new Identity();
        try {
            AccountManager manager = AccountManager.get(context);
            Account[] accounts = manager.getAccountsByType(GOOGLE);
            if (accounts.length == 0) return result;
            Account account = accounts[0];
            result.avatar = settingsPhoto(context, account);
            readProfile(context, account, result);
            Account[] current = manager.getAccountsByType(GOOGLE);
            if (current.length == 0 || !account.equals(current[0])) return new Identity();
        } catch (RuntimeException ignored) {
            // Account access can disappear while the query is in flight.
            return new Identity();
        }
        return result;
    }

    private static Bitmap settingsPhoto(Context context, Account account) {
        try {
            Intent lookup = new Intent("android.content.action.SETTINGS_ACCOUNT_DATA");
            for (ResolveInfo provider : context.getPackageManager()
                    .queryIntentContentProviders(lookup, PackageManager.MATCH_SYSTEM_ONLY)) {
                if (provider.providerInfo == null || !provider.providerInfo.exported) continue;
                Uri uri = new Uri.Builder().scheme("content")
                        .authority(provider.providerInfo.authority).build();
                Bundle data = context.getContentResolver().call(uri, "getAccountAvatar", null, null);
                if (data != null && account.name.equals(data.getString("account_name"))) {
                    return data.getParcelable("account_avatar", Bitmap.class);
                }
            }
        } catch (RuntimeException ignored) {
            // This provider is optional. Use the account-specific profile below.
        }
        return null;
    }

    private static void readProfile(Context context, Account account, Identity result) {
        String id;
        try (Cursor raw = context.getContentResolver().query(Profile.CONTENT_RAW_CONTACTS_URI,
                new String[]{RawContacts._ID}, RawContacts.ACCOUNT_TYPE + "=? AND "
                        + RawContacts.ACCOUNT_NAME + "=? AND " + RawContacts.DELETED + "=0",
                new String[]{account.type, account.name}, null)) {
            if (raw == null || raw.getCount() != 1 || !raw.moveToFirst()) return;
            id = raw.getString(0);
        } catch (RuntimeException ignored) {
            return;
        }
        Uri data = Uri.withAppendedPath(Profile.CONTENT_URI, ContactsContract.Contacts.Data.CONTENT_DIRECTORY);
        try (Cursor rows = context.getContentResolver().query(data,
                new String[]{Data.MIMETYPE, StructuredName.DISPLAY_NAME, Photo.PHOTO},
                Data.RAW_CONTACT_ID + "=? AND " + Data.MIMETYPE + " IN (?,?)",
                new String[]{id, StructuredName.CONTENT_ITEM_TYPE, Photo.CONTENT_ITEM_TYPE},
                Data.IS_PRIMARY + " DESC")) {
            if (rows == null) return;
            while (rows.moveToNext()) {
                if (StructuredName.CONTENT_ITEM_TYPE.equals(rows.getString(0)) && result.name == null) {
                    String name = rows.getString(1);
                    if (name != null && !name.contains("@")) result.name = name;
                } else if (Photo.CONTENT_ITEM_TYPE.equals(rows.getString(0))
                        && result.avatar == null && !rows.isNull(2)) {
                    byte[] bytes = rows.getBlob(2);
                    BitmapFactory.Options options = new BitmapFactory.Options();
                    options.inSampleSize = 1;
                    options.inJustDecodeBounds = true;
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
                    while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 512) {
                        options.inSampleSize *= 2;
                    }
                    options.inJustDecodeBounds = false;
                    result.avatar = BitmapFactory.decodeByteArray(bytes, 0, bytes.length, options);
                }
            }
        } catch (RuntimeException ignored) {
            // Keep the provider avatar if the local profile is unavailable.
        }
    }

    static Intent signInIntent(Context context) {
        return new Intent(Settings.ACTION_ADD_ACCOUNT)
                .setClass(context, AddAccountSettings.class)
                .putExtra(Settings.EXTRA_ACCOUNT_TYPES, new String[]{GOOGLE})
                .putExtra(Intent.EXTRA_USER, context.getUser());
    }

    private void open(State state) {
        switch (state) {
            case MANAGE -> manageAccounts();
            case SIGN_IN -> launch(signInIntent(mActivity));
            default -> {
                if (mDialog != null && mDialog.isShowing()) {
                    return;
                }
                mDialog = new AlertDialog.Builder(mActivity)
                        .setTitle(R.string.klee_google_signed_in)
                        .setMessage(state == State.RESTRICTED
                                ? R.string.klee_google_blocked_detail : R.string.klee_google_explain)
                        .setNegativeButton(android.R.string.cancel, null)
                        .setPositiveButton(R.string.accounts_and_backup_manage_accounts_title,
                                (dialog, which) -> manageAccounts())
                        .show();
            }
        }
    }

    private void manageAccounts() {
        launch(new Intent(Settings.ACTION_SYNC_SETTINGS).setPackage(mActivity.getPackageName()));
    }

    private void launch(Intent intent) {
        try {
            mActivity.startActivity(intent);
        } catch (ActivityNotFoundException | SecurityException e) {
            Toast.makeText(mActivity, R.string.klee_google_problem, Toast.LENGTH_SHORT).show();
        }
    }
}
