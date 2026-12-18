# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
# For an unlocked test device in simplified Chinese, without a signed-in account.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Serial,
    [string] $Adb='adb',
    [switch] $GoogleServices,
    [switch] $RowsOnly
)
$ErrorActionPreference='Stop'
function Invoke-SettingsShell([string]$Command){
    $result = & $Adb -s $Serial shell $Command
    if($LASTEXITCODE){throw "ADB failed running $Command"}
    $result
}
function Get-SettingsUi {
    $code = 'f=/data/local/tmp/klee-ui-$$.xml; uiautomator dump "$f" >/dev/null && cat "$f"; rm -f "$f"'
    $xml = (Invoke-SettingsShell $code) -join ""
    if ($xml -notlike '*<hierarchy*') {throw 'No UI tree'}
    [xml]$xml
}
function Find-SettingsItem($tree,[string]$Condition) {
    $node=$tree.SelectSingleNode("//node[@package='com.android.settings' and $Condition]")
    if(!$node){throw "Missing element $Condition"}
    if($node.bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$'){throw "Bad UI bounds"}
    [pscustomobject]@{X=[int](($Matches[1] -as [int])+($Matches[3] -as [int]))/2;
                      Y=[int](($Matches[2] -as [int])+($Matches[4] -as [int]))/2;
                      Top=[int]$Matches[2]; Bottom=[int]$Matches[4]; Text=$node.text}
}
function Open-SettingsItem($Item){
    $x=[int]$Item.X
    $y=[int]$Item.Y
    Invoke-SettingsShell "input tap $x $y; sleep 1"
}
function Confirm-SettingsActivity([string]$name) {
    $top = Invoke-SettingsShell 'dumpsys activity activities |grep topResumedActivity=|head -1'
    if ($top -notmatch $name){throw "Expected $name"}
    "PASS $name"
}
$locked = Invoke-SettingsShell 'dumpsys window policy|grep "showing="|head -1'
if ($locked -notmatch 'showing=false') { throw 'Test requires unlocked phone' }
$homeActivity = 'com.android.settings/.homepage.SettingsHomepageActivity'
Invoke-SettingsShell 'am start -W -a android.settings.SETTINGS >/dev/null; sleep 1'
Confirm-SettingsActivity $homeActivity
$first=Get-SettingsUi
if ($RowsOnly) {
    # Check full clickable rows rather than their text baselines.
    function Get-HomeRow([string] $Name) {
        Find-SettingsItem $first "@clickable='true' and .//node[@text='$Name' and @resource-id='android:id/title']"
    }
    try {
        $network=Get-HomeRow '网络和互联网'
        $connected=Get-HomeRow '已连接的设备'
        $apps=Get-HomeRow '应用'
        $notifications=Get-HomeRow '通知'
        if ($network.Bottom -ne $connected.Top -or $apps.Bottom -ne $notifications.Top) {
            throw 'Adjacent items do not meet'
        }
        if ($apps.Top -le $connected.Bottom) { throw 'Category spacing lost' }
        "PASS both row pairs meet, group gap $($apps.Top - $connected.Bottom) px"
        foreach ($row in $network,$connected,$apps) {
            Open-SettingsItem $row
            $top=Invoke-SettingsShell 'dumpsys activity activities |grep topResumedActivity=|head -1'
            if ($top -match $homeActivity -or $top -notmatch 'com.android.settings/') {
                throw "Row did not open Settings at y=$($row.Y)"
            }
            "PASS row y=$($row.Y) opened $($top.Trim())"
            Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 0.9'
            Confirm-SettingsActivity $homeActivity
        }
    } finally {
        Invoke-SettingsShell 'input keyevent KEYCODE_HOME'
    }
    return
}
$card=Find-SettingsItem $first "@resource-id='com.android.settings:id/klee_google_card' and @clickable='true'"
$sub=Find-SettingsItem $first "@resource-id='com.android.settings:id/klee_google_summary'"
$title=Find-SettingsItem $first "@resource-id='com.android.settings:id/klee_google_title'"
$firstRow=Find-SettingsItem $first "@text='网络和互联网'"
$search=Find-SettingsItem $first "@resource-id='com.android.settings:id/search_action_bar' and @clickable='true'"
$expected = if ($GoogleServices) { '账号、同步与备份' } else { '此设备缺少 Google 服务' }
if($sub.Text -ne $expected -or $title.Text -ne '登录 Google 账号'){
    throw 'Test requires zh-CN, signed out and the expected service state'
}
if ($card.Bottom -ge $firstRow.Top -or $card.Top -le $search.Bottom) { throw 'Card order' }
"PASS Google card heading and vertical order"
try {
    if (!$GoogleServices) {
        Open-SettingsItem $card
        $dialog=Get-SettingsUi
        $manage=Find-SettingsItem $dialog "@text='管理账号'"
        $null=Find-SettingsItem $dialog "contains(@text,'Google Play 服务')"
        'PASS unavailable dialog'
        Open-SettingsItem $manage
        Confirm-SettingsActivity 'ManageAccountsDashboardActivity|AccountsDashboardActivity'
        Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 1'
        Confirm-SettingsActivity $homeActivity
    }
    Open-SettingsItem $search
    Confirm-SettingsActivity 'com.android.settings.intelligence/|SearchActivity'
    Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 0.8'
    if ((Invoke-SettingsShell 'dumpsys activity activities |grep topResumedActivity=|head -1') -notmatch $homeActivity) {
        Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 0.9'
    }
    Confirm-SettingsActivity $homeActivity
    $row=Find-SettingsItem (Get-SettingsUi) "@text='网络和互联网'"
    Open-SettingsItem $row
    Confirm-SettingsActivity 'NetworkDashboardActivity|NetworkProviderSettingsActivity|SubSettings'
    Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 1'
    Confirm-SettingsActivity $homeActivity
    if ($GoogleServices) {
        $current=Get-SettingsUi
        $title=Find-SettingsItem $current "@resource-id='com.android.settings:id/klee_google_title'"
        if ($title.Text -ne '登录 Google 账号') { throw 'Account state changed' }
        Open-SettingsItem (Find-SettingsItem $current "@resource-id='com.android.settings:id/klee_google_card'")
        $route='com\.google\.android\.gms/[^ ]*(?:auth\.|AddAccount|SignIn)[A-Za-z0-9_.$]+'
        for ($try=0; $try -lt 20; $try++) {
            $top=Invoke-SettingsShell 'dumpsys activity activities |grep topResumedActivity=|head -1'
            if ($top -match $route) { break }
            Start-Sleep -Milliseconds 500
        }
        if ($top -notmatch $route) { throw 'Google sign-in activity did not open' }
        "PASS Google authenticator opened $($Matches[0])"
        Start-Sleep -Seconds 4
        $top=Invoke-SettingsShell 'dumpsys activity activities |grep topResumedActivity=|head -1'
        if ($top -notmatch $route) { throw 'Google authentication activity exited early' }
        if ($Matches[0].EndsWith('ErrorActivity')) {
            $network=Invoke-SettingsShell 'dumpsys connectivity |grep "Active default network:"|head -1'
            if ($network -notmatch 'network: none') { throw 'Google returned an error with an active network' }
            'BLOCKED Google reports an error with no active network. No online sign-in test.'
        } else {
            'Google authentication flow reached. Sign-in was not attempted.'
        }
        # Stop before the account form. No credentials, consent or account changes.
        Invoke-SettingsShell 'input keyevent KEYCODE_BACK; sleep 1'
    }
} finally {
    Invoke-SettingsShell 'input keyevent KEYCODE_HOME'
}
