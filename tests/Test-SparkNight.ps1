# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
# Run on an unlocked portrait cupid using simplified Chinese and normal text size.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Serial,
    [string] $Adb = 'adb'
)
$ErrorActionPreference = 'Stop'
function Invoke-SparkShell([string]$Command) {
    $response = & $Adb -s $Serial shell $Command
    if ($LASTEXITCODE) { throw 'ADB command failed' }
    $response
}
function Confirm-SparkScreen([string]$name) {
    $top = Invoke-SparkShell 'dumpsys activity activities | grep topResumedActivity= | head -1'
    if ($top -notmatch "com.android.settings/.*$name ") { throw "Expected $name in foreground" }
}
$locked = Invoke-SparkShell 'dumpsys window policy | grep "showing=" | head -1'
if ($locked -notmatch 'showing=false') { throw 'Unlock the phone before testing' }
Invoke-SparkShell 'am start -W --activity-clear-top -n "com.android.settings/.Settings\$FirmwareVersionActivity" >/dev/null; sleep 1.5'
Confirm-SparkScreen 'FirmwareVersionActivity'
$dump = Invoke-SparkShell 'f=/data/local/tmp/klee-egg-$$.xml; uiautomator dump "$f" >/dev/null && cat "$f"; rm -f "$f"'
[xml]$tree = $dump -join ''
$row = $tree.SelectSingleNode("//node[@package='com.android.settings' and @resource-id='android:id/title' and @text='Android 版本']")
if (!$row -or $row.bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') {
    throw 'Missing Android version preference'
}
$x = [int](([int]$Matches[1] + [int]$Matches[3]) / 2)
$y = [int](([int]$Matches[2] + [int]$Matches[4]) / 2)
$tap = "input tap $x $y"
Invoke-SparkShell "$tap; $tap; sleep .8"
Confirm-SparkScreen 'FirmwareVersionActivity'
'PASS double tap stays on version page'
Invoke-SparkShell "$tap; sleep .65; $tap; sleep .65; $tap; sleep .75"
Confirm-SparkScreen 'FirmwareVersionActivity'
'PASS slow taps stay on version page'
Invoke-SparkShell "$tap; $tap; $tap; sleep 1"
Confirm-SparkScreen 'SparkNightActivity'
'PASS fast triple tap launches the experience'
Invoke-SparkShell 'input tap 320 780; input swipe 650 1000 650 1000 1400; sleep .6'
Confirm-SparkScreen 'SparkNightActivity'
Invoke-SparkShell 'input keyevent KEYCODE_BACK; sleep .75'
Confirm-SparkScreen 'FirmwareVersionActivity'
'PASS tap, hold and return'
