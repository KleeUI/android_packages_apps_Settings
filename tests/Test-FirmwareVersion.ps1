# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
# On an unlocked cupid with zh-CN, portrait orientation and normal text size.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Serial,
    [string] $Adb = 'adb'
)
$ErrorActionPreference = 'Stop'
function Invoke-VersionShell([string]$Command) {
    $result = & $Adb -s $Serial shell $Command
    if ($LASTEXITCODE) { throw 'Device shell command failed' }
    $result
}
function Get-VersionRows {
    $dump = Invoke-VersionShell 'f=/data/local/tmp/klee-version-$$.xml; uiautomator dump "$f" >/dev/null && cat "$f"; rm -f "$f"'
    [xml]$tree = $dump -join ''
    $nodes = $tree.SelectNodes("//node[@package='com.android.settings' and @resource-id='android:id/title']")
    if (!$nodes.Count) { throw 'No version information' }
    $banner = $tree.SelectSingleNode("//node[@resource-id='com.android.settings:id/klee_banner_version']")
    if ($banner -and $banner.text -cne $release) { throw 'Wrong banner version' }
    $left = $null
    foreach ($node in $nodes) {
        $value = $node.ParentNode.SelectSingleNode(".//node[@resource-id='android:id/summary']")
        foreach ($line in @($node,$value)) {
            if (!$line -or $line.bounds -notmatch '^\[(\d+),') { continue }
            if ($null -eq $left) { $left = [int]$Matches[1] }
            if ([int]$Matches[1] -ne $left) { throw "Unexpected horizontal inset for $($node.text)" }
        }
        [pscustomobject]@{Name=$node.text; Value=$value.text}
    }
}
function Confirm-VersionRow($rows, [string]$name, [string]$expected) {
    $match = @($rows | Where-Object Name -eq $name)
    if ($match.Count -ne 1 -or $match[0].Value -cne $expected) { throw "Check failed for $name" }
    "PASS $name"
}
$locked = Invoke-VersionShell 'dumpsys window policy | grep "showing=" | head -1'
if ($locked -notmatch 'showing=false') { throw 'Unlock the phone before testing' }
if ((Invoke-VersionShell 'getprop ro.product.device') -ne 'cupid') { throw 'This layout test expects cupid' }
$release = Invoke-VersionShell 'getprop ro.klee.version'
if (!$release) { $release = '1.0' }
if ($release -notmatch '^V') { $release = 'V'+$release }
$android = Invoke-VersionShell 'getprop ro.build.version.release'
$patch = [datetime]::ParseExact((Invoke-VersionShell 'getprop ro.build.version.security_patch'),'yyyy-MM-dd',[cultureinfo]::InvariantCulture)
$kernel = Invoke-VersionShell 'uname -r'
$radio = Invoke-VersionShell 'getprop gsm.version.baseband'
try {
    Invoke-VersionShell 'am start -W --activity-clear-top -n "com.android.settings/.Settings\$FirmwareVersionActivity" >/dev/null; sleep 1.5'
    $top = @(Get-VersionRows)
    $expected = 'Android 版本','KleeUI version','Maintainer','Android 安全更新'
    if (@(Compare-Object $expected @($top.Name | Select-Object -First 4) -SyncWindow 0).Count) {
        throw 'Unexpected order on initial screen'
    }
    Confirm-VersionRow $top 'Android 版本' $android
    Confirm-VersionRow $top 'KleeUI version' $release
    Confirm-VersionRow $top 'Maintainer' 'herobrinejjjj'
    Confirm-VersionRow $top 'Android 安全更新' ($patch.ToString('yyyy年M月d日'))
    Invoke-VersionShell 'input swipe 760 1870 760 530 370; sleep 1.2'
    $bottom = @(Get-VersionRows)
    $names = $bottom.Name -join ','
    if ($names -notmatch '基带版本,内核版本,(Google Play 系统更新,)?Build 号') { throw 'Unexpected order after scrolling' }
    if ($radio) { Confirm-VersionRow $bottom '基带版本' $radio }
    $detail = ($bottom | Where-Object Name -eq '内核版本').Value
    if (!$detail -or !$detail.StartsWith($kernel)) { throw 'Incorrect kernel release' }
    'PASS kernel release and remaining rows'
} finally {
    Invoke-VersionShell 'input keyevent KEYCODE_BACK'
}
