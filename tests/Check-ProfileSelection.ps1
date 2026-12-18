# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
# Host-only fixture for the actual account selection, profile queries and photo callback.
$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot '../src/com/android/settings/homepage/KleeAccountHeader.java'
$source = [IO.File]::ReadAllText($path).Replace("`r", "")
$first = $source.IndexOf('private void loadPhoto()', [StringComparison]::Ordinal)
$last = $source.IndexOf('static Intent signInIntent(', [StringComparison]::Ordinal)
if ($first -lt 0 -or $last -le $first) { throw 'Missing profile methods in KleeAccountHeader' }
$methods = $source.Substring($first, $last - $first)
$google = [regex]::Match($source, 'private static final String GOOGLE = "[^"]+";').Value
if (!$google) { throw 'Missing account type in KleeAccountHeader' }
$fixture = @"
import java.util.*;
class CheckProfileSelection {
    $google
    $methods
    static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }
    record Account(String name, String type) {}
    static final Account A = new Account("first@example.invalid", "com.google");
    static final Account B = new Account("second@example.invalid", "com.google");
    static class AccountManager {
        Account[] accounts = {A, B};
        boolean denied;
        static AccountManager get(Context c) { return c.manager; }
        Account[] getAccountsByType(String type) {
            require("com.google".equals(type), "account type");
            if (denied) throw new SecurityException();
            return accounts;
        }
    }
    record Uri(String path) {
        static Uri withAppendedPath(Uri base, String part) { return new Uri(base.path + "/" + part); }
        static class Builder {
            String path;
            Builder scheme(String scheme) { path = scheme + "://"; return this; }
            Builder authority(String authority) { path += authority; return this; }
            Uri build() { return new Uri(path); }
        }
    }
    record Intent(String action) {}
    record Provider(String authority, boolean exported) {}
    record ResolveInfo(Provider providerInfo) {}
    static class PackageManager {
        static final int MATCH_SYSTEM_ONLY = 0x100000;
        List<ResolveInfo> queryIntentContentProviders(Intent i, int flags) {
            require("android.content.action.SETTINGS_ACCOUNT_DATA".equals(i.action)
                    && flags == MATCH_SYSTEM_ONLY, "only system account providers");
            return List.of(new ResolveInfo(null), new ResolveInfo(new Provider("private", false)),
                    new ResolveInfo(new Provider("settings", true)));
        }
    }
    record Bitmap(String value) {}
    static final Bitmap PROVIDER = new Bitmap("provider");
    static final Bitmap LOCAL = new Bitmap("local");
    static class BitmapFactory {
        static class Options { int inSampleSize, outWidth, outHeight; boolean inJustDecodeBounds; }
        static Bitmap decodeByteArray(byte[] bytes, int offset, int length, Options opts) {
            if (bytes.length == 0) return null;
            require(bytes[0] == 1, "wrong contact photo");
            if (opts.inJustDecodeBounds) {
                opts.outWidth = 2048;
                opts.outHeight = 1024;
                return null;
            }
            require(opts.inSampleSize == 4, "limit decoded photo to 512px");
            return LOCAL;
        }
    }
    record Bundle(String name, Bitmap image) {
        String getString(String key) {
            require("account_name".equals(key), "provider identity key");
            return name;
        }
        <T> T getParcelable(String key, Class<T> type) {
            require("account_avatar".equals(key), "provider image key");
            return type.cast(image);
        }
    }
    static class Profile {
        static final Uri CONTENT_URI = new Uri("profile");
        static final Uri CONTENT_RAW_CONTACTS_URI = new Uri("profile/raw_contacts");
    }
    static class ContactsContract {
        static class Contacts { static class Data { static final String CONTENT_DIRECTORY = "data"; } }
    }
    static class RawContacts {
        static final String _ID="_id", ACCOUNT_TYPE="account_type", ACCOUNT_NAME="account_name",
                DELETED="deleted";
    }
    static class Data {
        static final String MIMETYPE="mimetype", RAW_CONTACT_ID="raw_contact_id", IS_PRIMARY="is_primary";
    }
    static class StructuredName { static final String DISPLAY_NAME="data1", CONTENT_ITEM_TYPE="name"; }
    static class Photo { static final String PHOTO="data15", CONTENT_ITEM_TYPE="photo"; }
    static class Cursor implements AutoCloseable {
        final Object[][] rows;
        int position = -1;
        static int open;
        Cursor(Object[][] values) { rows = values; open++; }
        int getCount() { return rows.length; }
        boolean moveToFirst() { position = 0; return rows.length > 0; }
        boolean moveToNext() { return ++position < rows.length; }
        String getString(int i) { return (String) rows[position][i]; }
        boolean isNull(int i) { return rows[position][i] == null; }
        byte[] getBlob(int i) { return (byte[]) rows[position][i]; }
        public void close() { open--; }
    }
    static class Context {
        final AccountManager manager = new AccountManager();
        Bundle provider;
        int matches = 1;
        boolean denyProvider, denyRaw, denyData;
        Runnable afterQuery = () -> {};
        String name = "Jamie";
        byte[] photo = {1};
        Account expected = A;
        int calls;
        Context getApplicationContext() { return this; }
        String getString(int id) { return "Google account"; }
        PackageManager getPackageManager() { return new PackageManager(); }
        Context getContentResolver() { return this; }
        Bundle call(Uri uri, String method, String arg, Bundle extras) {
            calls++;
            require("content://settings".equals(uri.path) && "getAccountAvatar".equals(method)
                    && arg == null && extras == null, "provider selection or PII disclosure");
            if (denyProvider) throw new SecurityException();
            return provider;
        }
        Cursor query(Uri uri, String[] columns, String where, String[] args, String sort) {
            calls++;
            if ("profile/raw_contacts".equals(uri.path)) {
                require(Arrays.equals(columns, new String[]{"_id"})
                        && "account_type=? AND account_name=? AND deleted=0".equals(where)
                        && Arrays.equals(args, new String[]{expected.type, expected.name}),
                        "select the active Google account's non-deleted profile");
                if (denyRaw) throw new SecurityException();
                return new Cursor(switch (matches) {
                    case 0 -> new Object[0][];
                    case 1 -> new Object[][]{{"9223372034707292161"}};
                    default -> new Object[][]{{"11"}, {"12"}};
                });
            }
            require(matches == 1 && "profile/data".equals(uri.path)
                    && Arrays.equals(columns, new String[]{"mimetype", "data1", "data15"})
                    && "raw_contact_id=? AND mimetype IN (?,?)".equals(where)
                    && Arrays.equals(args, new String[]{"9223372034707292161", "name", "photo"})
                    && "is_primary DESC".equals(sort), "profile data must belong to one raw contact");
            if (denyData) throw new SecurityException();
            afterQuery.run();
            return new Cursor(new Object[][]{{"name", name, null}, {"photo", null, photo}});
        }
    }
    static void check(String label, Context c, String name, Bitmap photo) {
        Identity actual = lookupIdentity(c);
        require(Objects.equals(name, actual.name) && actual.avatar == photo, label);
        require(Cursor.open == 0, "cursor leaked");
        System.out.println("PASS " + label);
    }
    // Hold UI callbacks until the test explicitly dispatches them.
    static class ThreadUtils { static void postOnBackgroundThread(Runnable r) { r.run(); } }
    static class R {
        static class string { static final int klee_google_signed_in = 1; }
        static class drawable { static final int ic_account_circle_24dp = 2; }
    }
    static class View {
        String title;
        Bitmap image;
        void setText(String value) { title = value; }
        void setImageBitmap(Bitmap value) { image = value; }
        void setImageResource(int id) { image = null; }
    }
    static class Handler extends ArrayDeque<Runnable> { void post(Runnable r) { add(r); } }
    final Handler mHandler = new Handler();
    final Context mActivity = new Context();
    final View mAvatar = new View(), mTitle = new View();
    boolean mActive = true;
    int mPhotoGeneration;
    void checkCallbacks() {
        loadPhoto();
        mActivity.manager.accounts = new Account[]{B};
        mActivity.expected = B;
        mActivity.name = "Taylor";
        mActivity.provider = new Bundle(B.name, PROVIDER);
        loadPhoto();
        mHandler.removeLast().run();
        mHandler.removeFirst().run();
        require(mAvatar.image == PROVIDER && "Taylor".equals(mTitle.title), "stale account");
        System.out.println("PASS old result arriving after account switch");
        mActivity.manager.denied = true;
        loadPhoto();
        mHandler.remove().run();
        require(mAvatar.image == null && "Google account".equals(mTitle.title), "reset avatar");
        System.out.println("PASS permission loss clears previous identity");
        mActivity.manager.denied = false;
        loadPhoto();
        mActive = false;
        mHandler.remove().run();
        require(mAvatar.image == null && "Google account".equals(mTitle.title), "inactive host");
        System.out.println("PASS stopped screen ignores deferred result");
    }
    public static void main(String[] args) {
        Context c = new Context();
        c.manager.accounts = new Account[0];
        check("signed out", c, null, null);
        require(c.calls == 0, "do not read profile when signed out");
        c = new Context();
        c.provider = new Bundle(B.name, PROVIDER);
        c.matches = 0;
        check("reject secondary account photo", c, null, null);
        c.matches = 2;
        check("reject ambiguous profiles", c, null, null);
        c.matches = 1;
        check("matched local profile with foreign provider photo", c, "Jamie", LOCAL);
        c.provider = new Bundle(A.name, PROVIDER);
        check("matching system avatar takes precedence", c, "Jamie", PROVIDER);
        c.denyRaw = true;
        check("contacts permission denied, keep trusted photo", c, null, PROVIDER);
        c = new Context();
        c.denyProvider = true;
        check("provider denied, use matched profile", c, "Jamie", LOCAL);
        c.photo = null;
        check("name without photo", c, "Jamie", null);
        c.photo = new byte[0];
        c.name = A.name;
        check("invalid photo and email in display name", c, null, null);
        c.denyData = true;
        check("profile permission revoked during data lookup", c, null, null);
        Context switched = new Context();
        switched.afterQuery = () -> switched.manager.accounts = new Account[]{B, A};
        check("account changed during query", switched, null, null);
        switched.manager.accounts = new Account[]{A};
        switched.afterQuery = () -> switched.manager.denied = true;
        check("account permission revoked during query", switched, null, null);
        new CheckProfileSelection().checkCallbacks();
    }
}
"@
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('KleeProfile_' + [Guid]::NewGuid().ToString('N') + '.java')
try {
    [IO.File]::WriteAllText($tmp, $fixture)
    & java --source 21 $tmp
    if ($LASTEXITCODE) { throw 'Account profile selection checks failed' }
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }
}
