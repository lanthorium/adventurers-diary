# Run in Windows PowerShell. All images and outputs are synthetic and local.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Join-Path ([IO.Path]::GetTempPath()) ('ad-portrait-test-' + [Guid]::NewGuid().ToString('N'))
$screenshots = Join-Path $root 'Screenshots'
$addon = Join-Path $root 'Interface\AddOns\AdventurersDiary'
$importer = Join-Path $PSScriptRoot '..\Tools\Import-Portraits.ps1'
$redKey = '0123456789abcdef'
$greenKey = 'fedcba9876543210'
$invalidKey = 'bbbbbbbbbbbbbbbb'

function Fill($Graphics, $Color, $X, $Y, $Width, $Height) {
    $brush = [Drawing.SolidBrush]::new($Color)
    try { $Graphics.FillRectangle($brush, [Drawing.RectangleF]::new($X, $Y, $Width, $Height)) }
    finally { $brush.Dispose() }
}

function Paint-Tile($Graphics, $Image, [int] $Slot, [string] $Key, $Color, [switch] $Corrupt) {
    $w = $Image.Width / 8.0
    $h = $Image.Height / 4.0
    $x = ($Slot % 8) * $w
    $y = [Math]::Floor($Slot / 8) * $h
    $size = [Math]::Min($w * 0.86, $h * 0.65)
    Fill $Graphics $Color ($x + ($w - $size) / 2) ($y + $h * 0.04) $size $size
    $prefix = 'ad71' + $Key
    $sum = 0
    foreach ($letter in $prefix.ToCharArray()) { $sum = ($sum * 31 + [int]$letter) % 65521 }
    if ($Corrupt) { $sum++ }
    $marker = $prefix + $sum.ToString('x4')
    for ($i = 0; $i -lt $marker.Length; $i++) {
        $digit = [Convert]::ToInt32($marker.Substring($i, 1), 16)
        $red = 16 + 74 * [Math]::Floor($digit / 4)
        $green = 16 + 74 * ($digit % 4)
        $color = [Drawing.Color]::FromArgb($red, $green, 128)
        Fill $Graphics $color ($x + $w * (0.05 + ($i % 12) * 0.075)) `
            ($y + $h * (0.74 + [Math]::Floor($i / 12) * 0.11)) ($w * 0.075) ($h * 0.11)
    }
}

function Make-Sheet($Width, $Height, $File, $Format, [scriptblock] $Paint) {
    $image = [Drawing.Bitmap]::new($Width, $Height)
    try {
        $graphics = [Drawing.Graphics]::FromImage($image)
        try {
            $graphics.Clear([Drawing.Color]::Black)
            & $Paint $graphics $image
        } finally { $graphics.Dispose() }
        $image.Save((Join-Path $screenshots $File), $Format)
    } finally { $image.Dispose() }
}

function Check-Crop($Folder, $Key, $Dominant) {
    $data = [IO.File]::ReadAllBytes((Join-Path $Folder "$Key.tga"))
    $center = 18 + (32 * 64 + 32) * 4
    if ($data.Length -ne (18 + 64 * 64 * 4) -or $data[2] -ne 2 -or $data[12] -ne 64 -or
        $data[14] -ne 64 -or $data[16] -ne 32 -or $data[$center + $Dominant] -lt 180) {
        throw "The TGA for $Key did not preserve the expected crop."
    }
}

try {
    [void][IO.Directory]::CreateDirectory($screenshots)
    [void][IO.Directory]::CreateDirectory($addon)
    [IO.File]::WriteAllText((Join-Path $addon 'AdventurersDiary.toc'), '')
    Make-Sheet 1280 720 '01.png' ([Drawing.Imaging.ImageFormat]::Png) {
        param($g, $image)
        Paint-Tile $g $image 6 $redKey ([Drawing.Color]::Red)
        Paint-Tile $g $image 13 $invalidKey ([Drawing.Color]::Blue) -Corrupt
    }
    Make-Sheet 1920 1080 '02.jpg' ([Drawing.Imaging.ImageFormat]::Jpeg) {
        param($g, $image)
        Paint-Tile $g $image 31 $greenKey ([Drawing.Color]::Lime)
        Paint-Tile $g $image 0 $redKey ([Drawing.Color]::Blue)
    }
    & $importer -GameRoot $root -ScreenshotPath (Join-Path $screenshots '01.png')
    & $importer -GameRoot $root
    $output = Join-Path $addon 'Portraits'
    Check-Crop $output $redKey 2
    Check-Crop $output $greenKey 1
    if (@(Get-ChildItem -LiteralPath $output -File).Count -ne 2) { throw 'Unexpected imported files.' }
    if (@(Get-ChildItem -LiteralPath $screenshots -File).Count -ne 2) { throw 'Input screenshots changed.' }
    Write-Output 'Portrait importer crop, resize, JPEG, checksum, and first-image checks passed.'
} finally {
    if ([IO.Directory]::Exists($root)) {
        $resolved = (Resolve-Path -LiteralPath $root).Path
        if ($resolved -eq [IO.Path]::GetFullPath($root) -and (Split-Path -Leaf $resolved) -match '^ad-portrait-test-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolved -Recurse
        }
    }
}
