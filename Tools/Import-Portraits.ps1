[CmdletBinding()]
param(
    [string] $GameRoot = (Join-Path $PSScriptRoot '..\..\..\..'),
    [string[]] $ScreenshotPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

# The 8 by 4 contact sheet protocol is shared with UI/Windows/PortraitExport.lua.
# Each tile identifies itself using 24 colour samples, including a checksum.
function Read-PortraitKey([Drawing.Bitmap] $Image, [double] $X, [double] $Y, [double] $Width, [double] $Height) {
    $digits = [Text.StringBuilder]::new(24)
    for ($i = 0; $i -lt 24; $i++) {
        $col = $i % 12
        $row = [Math]::Floor($i / 12)
        $px = [int][Math]::Floor($X + $Width * (0.05 + ($col + 0.5) * 0.075))
        $py = [int][Math]::Floor($Y + $Height * (0.74 + ($row + 0.5) * 0.11))
        $pixel = $Image.GetPixel($px, $py)
        $red = [int][Math]::Round(($pixel.R - 16) / 74)
        $green = [int][Math]::Round(($pixel.G - 16) / 74)
        if ($red -lt 0 -or $red -gt 3 -or $green -lt 0 -or $green -gt 3 -or
            [Math]::Abs($pixel.R - (16 + 74 * $red)) -gt 33 -or
            [Math]::Abs($pixel.G - (16 + 74 * $green)) -gt 33 -or [Math]::Abs($pixel.B - 128) -gt 55) { return }
        [void]$digits.Append((4 * $red + $green).ToString('x'))
        if ($i -eq 3 -and $digits.ToString() -cne 'ad71') { return }
    }
    $marker = $digits.ToString()
    $content = $marker.Substring(0, 20)
    $checksum = 0
    foreach ($character in $content.ToCharArray()) { $checksum = ($checksum * 31 + [int]$character) % 65521 }
    if ($marker.Substring(20) -ceq $checksum.ToString('x4')) { return $content.Substring(4) }
}

function Write-Portrait([Drawing.Bitmap] $Image, [Drawing.RectangleF] $Crop, [string] $Destination) {
    $size = 64
    $format = [Drawing.Imaging.PixelFormat]::Format32bppArgb
    $portrait = [Drawing.Bitmap]::new($size, $size, $format)
    try {
        $graphics = [Drawing.Graphics]::FromImage($portrait)
        try {
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $graphics.DrawImage($Image, [Drawing.RectangleF]::new(0, 0, $size, $size), $Crop, [Drawing.GraphicsUnit]::Pixel)
        } finally { $graphics.Dispose() }

        $header = [byte[]](0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, $size, 0, $size, 0, 32, 8)
        $rowBytes = $size * 4
        $data = [byte[]]::new($header.Length + $rowBytes * $size)
        $header.CopyTo($data, 0)
        $bits = $portrait.LockBits([Drawing.Rectangle]::new(0, 0, $size, $size), [Drawing.Imaging.ImageLockMode]::ReadOnly, $format)
        try {
            for ($row = 0; $row -lt $size; $row++) {
                $address = [IntPtr]::Add($bits.Scan0, ($size - 1 - $row) * $bits.Stride)
                [Runtime.InteropServices.Marshal]::Copy($address, $data, $header.Length + $row * $rowBytes, $rowBytes)
            }
        } finally { $portrait.UnlockBits($bits) }
    } finally { $portrait.Dispose() }

    # Keep the first imported photo if a later sheet contains the same key.
    $temporary = $Destination + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllBytes($temporary, $data)
        [IO.File]::Move($temporary, $Destination)
    } catch [IO.IOException] {
        if (-not [IO.File]::Exists($Destination)) { throw }
        return $false
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
    return $true
}

$root = (Resolve-Path -LiteralPath $GameRoot).Path
$addon = Join-Path $root 'Interface\AddOns\AdventurersDiary'
if (-not (Test-Path -LiteralPath (Join-Path $addon 'AdventurersDiary.toc') -PathType Leaf)) {
    throw 'Set -GameRoot to the WoW Forever folder containing Interface and Screenshots.'
}
$destinationFolder = Join-Path $addon 'Portraits'
$screenshots = Join-Path $root 'Screenshots'
$files = if ($ScreenshotPath) { Get-Item -LiteralPath $ScreenshotPath } elseif (Test-Path -LiteralPath $screenshots -PathType Container) {
    Get-ChildItem -LiteralPath $screenshots -File
}
$imported = 0
$existing = 0
$seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($file in $files | Where-Object { $_.Extension -in '.jpg', '.jpeg', '.png' } | Sort-Object LastWriteTime, Name) {
    try { $image = [Drawing.Bitmap]::new($file.FullName) } catch {
        Write-Warning "Could not open $($file.Name)."
        continue
    }
    try {
        $width = $image.Width / 8.0
        $height = $image.Height / 4.0
        $size = [Math]::Min($width * 0.86, $height * 0.65)
        for ($cell = 0; $cell -lt 32; $cell++) {
            $x = ($cell % 8) * $width
            $y = [Math]::Floor($cell / 8) * $height
            $key = Read-PortraitKey $image $x $y $width $height
            if (-not $key -or -not $seen.Add($key)) { continue }
            $destination = Join-Path $destinationFolder ($key + '.tga')
            if ([IO.File]::Exists($destination)) { $existing++; continue }
            [IO.Directory]::CreateDirectory($destinationFolder) | Out-Null
            $crop = [Drawing.RectangleF]::new(($x + ($width - $size) / 2), ($y + $height * 0.04), $size, $size)
            if (Write-Portrait $image $crop $destination) { $imported++ } else { $existing++ }
        }
    } finally { $image.Dispose() }
}
if ($imported -eq 0 -and $existing -eq 0) {
    Write-Output 'No portrait sheets found. Use /sd portraits in WoW to capture a JPG or PNG sheet.'
} else {
    Write-Output "Imported $imported portrait(s). $existing already saved. Start WoW again to see them."
}
