[CmdletBinding()]
param(
    [string] $ScreenshotPath,
    [switch] $NoClipboard
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

if (-not $ScreenshotPath) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = [Windows.Forms.OpenFileDialog]::new()
    try {
        $picker.Title = 'Choose the screenshot you just took in WoW Forever'
        $picker.Filter = 'WoW screenshots (*.jpg;*.jpeg;*.png)|*.jpg;*.jpeg;*.png'
        $defaultFolder = Join-Path $PSScriptRoot '..\..\..\Screenshots'
        if (Test-Path -LiteralPath $defaultFolder -PathType Container) {
            $picker.InitialDirectory = (Resolve-Path -LiteralPath $defaultFolder).Path
        }
        if ($picker.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { return }
        $ScreenshotPath = $picker.FileName
    } finally {
        $picker.Dispose()
    }
}

$screenshot = Get-Item -LiteralPath $ScreenshotPath
if ($screenshot.PSIsContainer -or $screenshot.Directory.Name -ine 'Screenshots' -or
    $screenshot.Name -notmatch '^[A-Za-z0-9_.-]+\.(jpg|jpeg|png)$') {
    throw 'Choose the original JPG or PNG in the running Forever client''s Screenshots folder.'
}

$width = 512
$height = 256
$pixelFormat = [Drawing.Imaging.PixelFormat]::Format32bppArgb
$bitmap = [Drawing.Bitmap]::new($width, $height, $pixelFormat)
try {
    $source = [Drawing.Image]::FromFile($screenshot.FullName)
    try {
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        try {
            $graphics.Clear([Drawing.Color]::Black)
            $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $scale = [Math]::Min($width / $source.Width, $height / $source.Height)
            $imageWidth = [int]($source.Width * $scale)
            $imageHeight = [int]($source.Height * $scale)
            $x = [int](($width - $imageWidth) / 2)
            $y = [int](($height - $imageHeight) / 2)
            $graphics.DrawImage($source, $x, $y, $imageWidth, $imageHeight)
        } finally {
            $graphics.Dispose()
        }
    } finally {
        $source.Dispose()
    }

    # Match Adventurers Diary's uncompressed, bottom-left 32-bit TGA artwork.
    $header = [byte[]](0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        ($width -band 255), ($width -shr 8), ($height -band 255), ($height -shr 8), 32, 8)
    $rowBytes = $width * 4
    $data = [byte[]]::new($header.Length + $rowBytes * $height)
    $header.CopyTo($data, 0)
    $rect = [Drawing.Rectangle]::new(0, 0, $width, $height)
    $pixels = $bitmap.LockBits($rect, [Drawing.Imaging.ImageLockMode]::ReadOnly, $pixelFormat)
    try {
        for ($row = 0; $row -lt $height; $row++) {
            $address = [IntPtr]::Add($pixels.Scan0, ($height - 1 - $row) * $pixels.Stride)
            [Runtime.InteropServices.Marshal]::Copy($address, $data, $header.Length + $row * $rowBytes, $rowBytes)
        }
    } finally {
        $bitmap.UnlockBits($pixels)
    }
} finally {
    $bitmap.Dispose()
}

$id = [Guid]::NewGuid().ToString('N').Substring(0, 12)
$destination = Join-Path $PSScriptRoot 'Imported'
[IO.Directory]::CreateDirectory($destination) | Out-Null
$outputPath = Join-Path $destination "$id.tga"
[IO.File]::WriteAllBytes($outputPath, $data)
$command = "/sdshot $($screenshot.Name) $id"

Write-Output $command
if (-not $NoClipboard) {
    try {
        Set-Clipboard -Value $command
        Write-Host 'Copied to clipboard. Paste the command into WoW before reloading.'
    } catch {
        Write-Warning 'Clipboard unavailable. Copy the printed command into WoW before reloading.'
    }
}
