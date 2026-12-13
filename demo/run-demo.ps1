[CmdletBinding()]
param(
    [switch]$ConvertOnly,
    [string]$ImagePath,
    [string]$InputDirectory,
    [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Draw-Image($Canvas, $Image, $Destination, $Source, $Interpolation) {
    $graphics = [Drawing.Graphics]::FromImage($Canvas)
    try {
        $graphics.Clear([Drawing.Color]::Black)
        $graphics.InterpolationMode = $Interpolation
        $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
        $graphics.DrawImage($Image, $Destination, $Source, [Drawing.GraphicsUnit]::Pixel)
    } finally {
        $graphics.Dispose()
    }
}

if (-not $PSBoundParameters.ContainsKey('OutputDirectory')) {
    $OutputDirectory = $PSScriptRoot
} elseif (-not $ConvertOnly) {
    throw '-OutputDirectory requires -ConvertOnly.'
}

$supportedExtensions = '.png', '.jpg', '.jpeg', '.bmp'
if ($ImagePath) {
    $image = Get-Item -LiteralPath $ImagePath
    if ($image.PSIsContainer -or $image.Extension -notin $supportedExtensions) {
        throw 'Choose a PNG, JPEG or BMP image.'
    }
} else {
    if (-not $InputDirectory) {
        $InputDirectory = Join-Path $PSScriptRoot 'input'
    }
    $images = @(Get-ChildItem -LiteralPath $InputDirectory -File |
        Where-Object Extension -in $supportedExtensions)
    if ($images.Count -ne 1) {
        throw "Put exactly one PNG, JPEG or BMP image in '$InputDirectory'. Found $($images.Count)."
    }
    $image = $images[0]
}

Write-Host "1. Input image: $($image.Name)"
$photo = [Drawing.Bitmap]::new($image.FullName)
try {
    # Apply the camera's EXIF orientation before measuring the digit.
    $orientationTag = 0x0112
    if ($photo.PropertyIdList -contains $orientationTag) {
        $rotation = @{
            2 = 'RotateNoneFlipX'; 3 = 'Rotate180FlipNone'; 4 = 'Rotate180FlipX'
            5 = 'Rotate90FlipX';   6 = 'Rotate90FlipNone';  7 = 'Rotate270FlipX'; 8 = 'Rotate270FlipNone'
        }[[int]$photo.GetPropertyItem($orientationTag).Value[0]]
        if ($rotation) { $photo.RotateFlip([Drawing.RotateFlipType]$rotation) }
    }

    # Bound the work on large photos and retain the original aspect ratio.
    $scale = [Math]::Min(1.0, 256.0 / [Math]::Max($photo.Width, $photo.Height))
    $width = [Math]::Max(1, [int][Math]::Round($photo.Width * $scale))
    $height = [Math]::Max(1, [int][Math]::Round($photo.Height * $scale))
    $reduced = [Drawing.Bitmap]::new($width, $height)
    $fullPhoto = [Drawing.Rectangle]::new(0, 0, $photo.Width, $photo.Height)
    $fullReduced = [Drawing.Rectangle]::new(0, 0, $width, $height)
    Draw-Image $reduced $photo $fullReduced $fullPhoto HighQualityBilinear
} finally {
    $photo.Dispose()
}

try {
    $gray = [double[]]::new($width * $height)
    $borderSum = 0.0
    $borderCount = 0
    for ($y = 0; $y -lt $height; $y++) {
        for ($x = 0; $x -lt $width; $x++) {
            $pixel = $reduced.GetPixel($x, $y)
            $value = 0.299 * $pixel.R + 0.587 * $pixel.G + 0.114 * $pixel.B
            $gray[$y * $width + $x] = $value
            if ($x -eq 0 -or $x -eq ($width - 1) -or $y -eq 0 -or $y -eq ($height - 1)) {
                $borderSum += $value
                $borderCount++
            }
        }
    }

    # MNIST uses bright ink on a dark background. Detect polarity at the border.
    $background = $borderSum / $borderCount
    $polarity = if ($background -ge 128) { -1 } else { 1 }
    $maxContrast = 0.0
    for ($i = 0; $i -lt $gray.Length; $i++) {
        $gray[$i] = ($gray[$i] - $background) * $polarity
        $maxContrast = [Math]::Max($maxContrast, $gray[$i])
    }
    if ($maxContrast -lt 25) {
        throw 'No clear digit found. Use one handwritten digit with strong contrast and a plain border.'
    }

    $cropThreshold = [Math]::Max(20.0, $maxContrast * 0.25)
    $left = $width
    $right = -1
    $top = $height
    $bottom = -1
    for ($y = 0; $y -lt $height; $y++) {
        for ($x = 0; $x -lt $width; $x++) {
            if ($gray[$y * $width + $x] -ge $cropThreshold) {
                $left = [Math]::Min($left, $x)
                $right = [Math]::Max($right, $x)
                $top = [Math]::Min($top, $y)
                $bottom = [Math]::Max($bottom, $y)
            }
        }
    }

    $digitWidth = $right - $left + 1
    $digitHeight = $bottom - $top + 1
    $ink = [Drawing.Bitmap]::new($digitWidth, $digitHeight)
    try {
        $noiseFloor = $cropThreshold * 0.5
        $mass = 0.0
        $weightedX = 0.0
        $weightedY = 0.0
        for ($y = 0; $y -lt $digitHeight; $y++) {
            for ($x = 0; $x -lt $digitWidth; $x++) {
                $contrast = $gray[($top + $y) * $width + $left + $x]
                $level = [int](255 * [Math]::Max(0.0, ($contrast - $noiseFloor) / ($maxContrast - $noiseFloor)))
                $ink.SetPixel($x, $y, [Drawing.Color]::FromArgb($level, $level, $level))
                $mass += $level
                $weightedX += ($x + 0.5) * $level
                $weightedY += ($y + 0.5) * $level
            }
        }

        # Fit the digit in a 20x20 box and center its ink on the 32x32 canvas.
        $modelSide = 32
        $fit = 20.0 / [Math]::Max($digitWidth, $digitHeight)
        $fitWidth = [Math]::Max(1, [int][Math]::Round($digitWidth * $fit))
        $fitHeight = [Math]::Max(1, [int][Math]::Round($digitHeight * $fit))
        $centerX = ($weightedX / $mass) * $fitWidth / $digitWidth
        $centerY = ($weightedY / $mass) * $fitHeight / $digitHeight
        $offsetX = [int][Math]::Round($modelSide / 2 - $centerX)
        $offsetY = [int][Math]::Round($modelSide / 2 - $centerY)
        $padding = 2
        $offsetX = [Math]::Max($padding, [Math]::Min($modelSide - $padding - $fitWidth, $offsetX))
        $offsetY = [Math]::Max($padding, [Math]::Min($modelSide - $padding - $fitHeight, $offsetY))
        $target = [Drawing.Rectangle]::new($offsetX, $offsetY, $fitWidth, $fitHeight)
        $crop = [Drawing.Rectangle]::new(0, 0, $digitWidth, $digitHeight)
        $normalized = [Drawing.Bitmap]::new($modelSide, $modelSide)
        Draw-Image $normalized $ink $target $crop HighQualityBilinear
    } finally {
        $ink.Dispose()
    }
} finally {
    $reduced.Dispose()
}

$binPath = Join-Path $OutputDirectory 'digit.bin'
try {
    # The binary is 1024 little-endian float32 pixels in row-major order.
    $pixels = [single[]]::new($modelSide * $modelSide)
    for ($y = 0; $y -lt $modelSide; $y++) {
        for ($x = 0; $x -lt $modelSide; $x++) {
            $pixels[$y * $modelSide + $x] = $normalized.GetPixel($x, $y).R / 255.0
        }
    }
    $bytes = [byte[]]::new($pixels.Length * 4)
    [Buffer]::BlockCopy($pixels, 0, $bytes, 0, $bytes.Length)

    $preview = [Drawing.Bitmap]::new(256, 256)
    try {
        $previewArea = [Drawing.Rectangle]::new(0, 0, 256, 256)
        $modelArea = [Drawing.Rectangle]::new(0, 0, $modelSide, $modelSide)
        Draw-Image $preview $normalized $previewArea $modelArea NearestNeighbor
        $preview.Save((Join-Path $OutputDirectory 'digit.preview.png'), [Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $preview.Dispose()
    }
    [IO.File]::WriteAllBytes($binPath, $bytes)
} finally {
    $normalized.Dispose()
}

Write-Host '2. Wrote digit.bin (4096 bytes) and digit.preview.png.'
if ($ConvertOnly) { return }

Write-Host '3. Running MASM inference:'
Push-Location -LiteralPath $PSScriptRoot
try {
    & .\lenet.exe
    if ($LASTEXITCODE -ne 0) { throw "lenet.exe exited with code $LASTEXITCODE." }
} finally {
    Pop-Location
}
