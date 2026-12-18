# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
# Host-only contract checks. Production methods are copied verbatim into a Java 21 fixture.
$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot '../src/com/android/settings/homepage/KleeAccountHeader.java'
$source = [IO.File]::ReadAllText($path).Replace("`r", "")
function Get-HeaderBlock([string]$Start, [string]$End) {
    $first = $source.IndexOf($Start, [StringComparison]::Ordinal)
    $last = $source.IndexOf($End, [StringComparison]::Ordinal)
    if ($first -lt 0 -or $last -le $first) { throw "Missing range $Start" }
    $source.Substring($first, $last - $first)
}
$definitions = Get-HeaderBlock 'private static final String GOOGLE' 'private final Activity mActivity'
$read = Get-HeaderBlock 'static State readState' 'private void bind'
$intent = Get-HeaderBlock 'static Intent signInIntent' 'private void open'
$fixture = @"
import java.util.*;
class CheckAccountRoutes {
    $definitions
    static class Context {
        Object user = new Object();
        AccountManager manager = new AccountManager();
        UserManager users = new UserManager();
        DevicePolicyManager policy = new DevicePolicyManager();
        Object getUser() { return user; }
        <T> T getSystemService(Class<T> type) {
            return type.cast(type == UserManager.class ? users : policy);
        }
    }
    static class AccountManager {
        int count;
        boolean restricted;
        AuthenticatorDescription[] providers = {};
        static AccountManager get(Context c) { return c.manager; }
        Object[] getAccountsByType(String type) {
            if (!"com.google".equals(type)) throw new AssertionError();
            if (restricted) throw new SecurityException();
            return new Object[count];
        }
        AuthenticatorDescription[] getAuthenticatorTypes() { return providers; }
    }
    record AuthenticatorDescription(String type, String packageName) {}
    static class UserManager {
        static final String DISALLOW_MODIFY_ACCOUNTS = "no_modify_accounts";
        boolean blocked;
        boolean hasUserRestriction(String restriction) { return blocked; }
    }
    static class DevicePolicyManager {
        String[] types;
        String[] getAccountTypesWithManagementDisabled() { return types; }
    }
    static class AddAccountSettings {}
    static class Settings {
        static final String ACTION_ADD_ACCOUNT = "android.settings.ADD_ACCOUNT_SETTINGS";
        static final String EXTRA_ACCOUNT_TYPES = "account_types";
    }
    static class Intent {
        static final String EXTRA_USER = "android.intent.extra.USER";
        String action;
        Class<?> target;
        Map<String,Object> extras = new HashMap<>();
        Intent(String action) { this.action = action; }
        Intent setClass(Context context, Class<?> c) { target = c; return this; }
        Intent putExtra(String key, Object value) { extras.put(key, value); return this; }
    }
    $read
    $intent
    static void check(Context c, State expected, String name) {
        State actual = readState(c);
        if (actual != expected) throw new AssertionError(name + " / " + actual);
        System.out.println("PASS " + name);
    }
    public static void main(String[] args) {
        Context c = new Context();
        check(c, State.UNAVAILABLE, "no providers");
        c.manager.providers = new AuthenticatorDescription[]{
            new AuthenticatorDescription("com.google", "test.unrelated"),
            new AuthenticatorDescription("work", "com.google.android.gms")};
        check(c, State.UNAVAILABLE, "wrong type or package");
        c.manager.providers[0] = new AuthenticatorDescription("com.google", "com.google.android.gms");
        check(c, State.SIGN_IN, "Play services with nullable policy list");
        c.policy.types = new String[]{"work"};
        check(c, State.SIGN_IN, "unrelated policy");
        c.users.blocked = true;
        check(c, State.RESTRICTED, "user restriction");
        c.users.blocked = false;
        c.policy.types = new String[]{"com.google"};
        check(c, State.RESTRICTED, "Google account policy");
        c.policy = null;
        c.manager.providers[0] = new AuthenticatorDescription("com.google", "com.google.android.gsf.login");
        check(c, State.SIGN_IN, "legacy provider without device policy service");
        c.manager.count = 1;
        check(c, State.MANAGE, "existing account");
        c.manager.count = 3;
        check(c, State.MANAGE, "multiple accounts");
        c.manager.restricted = true;
        check(c, State.RESTRICTED, "account query denied");
        Intent i = signInIntent(c);
        if (!Settings.ACTION_ADD_ACCOUNT.equals(i.action) || i.target != AddAccountSettings.class
                || i.extras.get(Intent.EXTRA_USER) != c.user
                || !Arrays.equals((String[]) i.extras.get(Settings.EXTRA_ACCOUNT_TYPES),
                        new String[]{"com.google"})) throw new AssertionError("Google filter");
        System.out.println("PASS explicit current-user Google-only intent");
    }
}
"@
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('KleeRoutes_' + [Guid]::NewGuid().ToString('N') + '.java')
try {
    [IO.File]::WriteAllText($tmp, $fixture)
    & java --source 21 $tmp
    if ($LASTEXITCODE) { throw 'Account route contract failed' }
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }
}
