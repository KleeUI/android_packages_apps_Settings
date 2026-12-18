# Copyright 2026 The KleeUI Project
# SPDX-License-Identifier: Apache-2.0
#
# Compare lossless screenshots of the unscrolled 1080x2400 Settings home,
# normal font scale. An optional Google services row may precede Network.
# Supply -OffsetY to force the original reference coordinates plus an offset.
# .\Measure-SettingsRows.ps1 -Path .\light.png,.\light-new.png | Format-Table
# RGB distances are Euclidean in 8-bit sRGB, relative to each image's colors.
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position=0)][string[]]$Path,
    [int]$OffsetY = 0
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Get-RgbDistance($a, $b) {
    $r = [int]$a.R - $b.R
    $g = [int]$a.G - $b.G
    $bDiff = [int]$a.B - $b.B
    [Math]::Sqrt($r*$r + $g*$g + $bDiff*$bDiff)
}

function Find-SettingsRows($image) {
    # The left side of each icon tile has 110 solid pixels. Locate the tile
    # centers independently, since removing a divider also moves later rows.
    $start = 580
    $color = $image.GetPixel(104, $start).ToArgb()
    $centers = @()
    for ($y = $start + 1; $y -le 1550; ++$y) {
        $pixel = $image.GetPixel(104, $y).ToArgb()
        if ($color -eq $pixel) { continue }
        $mid = [int](($start + $y) / 2)
        if ([Math]::Abs(($y - $start) - 110) -le 2 -and
            $image.GetPixel(818, $mid).ToArgb() -ne $color) {
            # The Wi-Fi glyph has two arcs and a dot separated by two
            # unpainted bands on its centerline. Skip earlier tiles.
            if ($centers.Count -or (
                $image.GetPixel(143, $mid - 18).ToArgb() -ne $color -and
                $image.GetPixel(143, $mid - 11).ToArgb() -eq $color -and
                $image.GetPixel(143, $mid - 3).ToArgb() -ne $color -and
                $image.GetPixel(143, $mid + 7).ToArgb() -eq $color -and
                $image.GetPixel(143, $mid + 18).ToArgb() -ne $color)) {
                $centers += $mid
                if ($centers.Count -eq 3) { return $centers }
            }
        }
        $start = $y
        $color = $pixel
    }
    throw 'Could not locate Network, Connected devices and Apps. Check layout or pass -OffsetY.'
}

function Measure-RowGap($image, [int]$center) {
    # Count the longest run of background-colored rows. Sample away from
    # rounded corners, text and icons. A partial-width divider is not a gap.
    $run = $longest = 0
    $peak = 0.0
    $fill = $image.GetPixel(818, $center - 52)
    for ($y = $center - 46; $y -le $center + 46; ++$y) {
        $background = $image.GetPixel(12, $y).ToArgb()
        $hits = 0
        foreach ($x in 142, 315, 540, 818, 925) {
            if ($image.GetPixel($x, $y).ToArgb() -eq $background) { ++$hits }
        }
        if ($hits -ge 4) { ++$run } else { $run = 0 }
        $longest = [Math]::Max($longest, $run)
        $peak = [Math]::Max($peak, (Get-RgbDistance $fill $image.GetPixel(818, $y)))
    }
    [pscustomobject]@{ GapPx = $longest; DividerRgb = [Math]::Round($peak, 2) }
}

foreach ($file in $Path) {
    $bitmap = [Drawing.Bitmap]::new((Resolve-Path -LiteralPath $file).Path)
    try {
        if ($bitmap.Width -ne 1080 -or $bitmap.Height -ne 2400) { throw "Expected 1080x2400: $file" }
        $rows = if ($PSBoundParameters.ContainsKey('OffsetY')) {
            923, 1112, 1340 | ForEach-Object { $_ + $OffsetY }
        } else {
            Find-SettingsRows $bitmap
        }
        $inside = Measure-RowGap $bitmap (($rows[0] + $rows[1]) / 2)
        $outside = Measure-RowGap $bitmap (($rows[1] + $rows[2]) / 2)
        # Measure the card fill and the strongest edge (including any stroke).
        $edge = $fill = 0.0
        foreach ($y in $rows) {
            $bg = $bitmap.GetPixel(12, $y)
            $surface = $bitmap.GetPixel(818, $y)
            if ((Get-RgbDistance $surface $bitmap.GetPixel(108, $y)) -lt 15) {
                throw "Row icon missing at y=$y. Check screen position or -OffsetY."
            }
            $fill += Get-RgbDistance $bg $surface
            $max = 0.0
            foreach ($x in 32..72) {
                $max = [Math]::Max($max, (Get-RgbDistance $bg $bitmap.GetPixel($x, $y)))
            }
            $edge += $max
        }
        [pscustomobject]@{
            File = $file
            RowCentersY = $rows -join ','
            SameGroupGapPx = $inside.GapPx
            BetweenGroupsPx = $outside.GapPx
            DividerRgb = $inside.DividerRgb
            CardEdgeRgb = [Math]::Round($edge / 3, 2)
            CardFillRgb = [Math]::Round($fill / 3, 2)
        }
    } finally {
        $bitmap.Dispose()
    }
}
