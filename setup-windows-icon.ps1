[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $ProjectPath).Path
$assetDirectory = Join-Path $projectRoot "assets"
New-Item -ItemType Directory -Force -Path $assetDirectory | Out-Null

# Generate the Windows icon directly from Tempo's geometric T mark. The PNG-backed
# ICO frame keeps transparent edges and remains crisp in Start, Search and taskbar UI.
Add-Type -AssemblyName System.Drawing
$bitmap = [System.Drawing.Bitmap]::new(256, 256, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
$graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
$graphics.Clear([System.Drawing.Color]::Transparent)

function New-TempoRoundedPath([single]$X, [single]$Y, [single]$Width, [single]$Height, [single]$Radius) {
    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $diameter = $Radius * 2
    $path.AddArc($X, $Y, $diameter, $diameter, 180, 90)
    $path.AddArc($X + $Width - $diameter, $Y, $diameter, $diameter, 270, 90)
    $path.AddArc($X + $Width - $diameter, $Y + $Height - $diameter, $diameter, $diameter, 0, 90)
    $path.AddArc($X, $Y + $Height - $diameter, $diameter, $diameter, 90, 90)
    $path.CloseFigure()
    return $path
}

$tilePath = New-TempoRoundedPath 8 8 240 240 58
$tileRect = [System.Drawing.RectangleF]::new(8, 8, 240, 240)
$tileBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    $tileRect,
    [System.Drawing.Color]::FromArgb(255, 12, 19, 43),
    [System.Drawing.Color]::FromArgb(255, 19, 22, 58),
    [System.Drawing.Drawing2D.LinearGradientMode]::Vertical
)
$graphics.FillPath($tileBrush, $tilePath)
$edgePen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(150, 71, 115, 177), 3)
$graphics.DrawPath($edgePen, $tilePath)

$topPath = New-TempoRoundedPath 43 41 170 40 9
$topRect = [System.Drawing.RectangleF]::new(43, 41, 170, 40)
$topBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    $topRect,
    [System.Drawing.Color]::FromArgb(255, 31, 158, 255),
    [System.Drawing.Color]::FromArgb(255, 48, 218, 255),
    [System.Drawing.Drawing2D.LinearGradientMode]::Horizontal
)
$graphics.FillPath($topBrush, $topPath)

$stemPath = New-TempoRoundedPath 109 70 38 150 8
$stemRect = [System.Drawing.RectangleF]::new(109, 70, 38, 150)
$stemBrush = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    $stemRect,
    [System.Drawing.Color]::FromArgb(255, 48, 218, 255),
    [System.Drawing.Color]::FromArgb(255, 20, 111, 239),
    [System.Drawing.Drawing2D.LinearGradientMode]::Vertical
)
$graphics.FillPath($stemBrush, $stemPath)

$pngStream = [System.IO.MemoryStream]::new()
$bitmap.Save($pngStream, [System.Drawing.Imaging.ImageFormat]::Png)
$pngBytes = $pngStream.ToArray()
$icoBytes = [byte[]]::new(22 + $pngBytes.Length)
$icoBytes[0] = 0
$icoBytes[1] = 0
$icoBytes[2] = 1
$icoBytes[3] = 0
$icoBytes[4] = 1
$icoBytes[5] = 0
$icoBytes[6] = 0
$icoBytes[7] = 0
$icoBytes[8] = 0
$icoBytes[9] = 0
[BitConverter]::GetBytes([UInt16]1).CopyTo($icoBytes, 10)
[BitConverter]::GetBytes([UInt16]32).CopyTo($icoBytes, 12)
[BitConverter]::GetBytes([UInt32]$pngBytes.Length).CopyTo($icoBytes, 14)
[BitConverter]::GetBytes([UInt32]22).CopyTo($icoBytes, 18)
[Array]::Copy($pngBytes, 0, $icoBytes, 22, $pngBytes.Length)
$iconPath = Join-Path $assetDirectory "tempo.ico"
[IO.File]::WriteAllBytes($iconPath, $icoBytes)

$graphics.Dispose()
$bitmap.Dispose()
$pngStream.Dispose()
$tileBrush.Dispose()
$edgePen.Dispose()
$topBrush.Dispose()
$stemBrush.Dispose()
$tilePath.Dispose()
$topPath.Dispose()
$stemPath.Dispose()

if ((Get-Item -LiteralPath $iconPath).Length -lt 1000) { throw "Generated Tempo ICO is unexpectedly small." }
$buildSource = Join-Path (Get-Location).Path "windows-icon-build.rs"
if (!(Test-Path -LiteralPath $buildSource)) { throw "Tempo's Windows build script is missing: $buildSource" }
Copy-Item -LiteralPath $buildSource -Destination (Join-Path $projectRoot "build.rs") -Force

$manifestPath = Join-Path $projectRoot "Cargo.toml"
$manifest = [IO.File]::ReadAllText($manifestPath)
if ($manifest -notmatch '(?m)^winres\s*=\s*"0\.1\.12"\s*$') {
    $header = "[build-dependencies]"
    $position = $manifest.IndexOf($header, [StringComparison]::Ordinal)
    if ($position -ge 0) {
        $position += $header.Length
        $manifest = $manifest.Insert($position, [Environment]::NewLine + 'winres = "0.1.12"')
    } else {
        $manifest = $manifest.TrimEnd() + [Environment]::NewLine + [Environment]::NewLine +
            $header + [Environment]::NewLine + 'winres = "0.1.12"' + [Environment]::NewLine
    }
}
if ($manifest -notmatch '(?m)^winres\s*=\s*"0\.1\.12"\s*$') {
    throw "Could not configure the Windows resource compiler dependency."
}
[IO.File]::WriteAllText($manifestPath, $manifest, [Text.UTF8Encoding]::new($false))

$build = [IO.File]::ReadAllText((Join-Path $projectRoot "build.rs"))
if (!$build.Contains('set_icon("assets/tempo.ico")') -or !$build.Contains('set("ProductName", "Tempo")') -or
    !$build.Contains('set("ProductVersion", version)')) {
    throw "Windows icon/version resource build script verification failed."
}
Write-Host "Generated Tempo's T icon and prepared 1.10.3 Windows version resources."
