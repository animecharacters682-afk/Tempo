[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $ProjectPath).Path
$assetDirectory = Join-Path $projectRoot "assets"
New-Item -ItemType Directory -Force -Path $assetDirectory | Out-Null

$iconSource = Join-Path (Get-Location).Path "assets/tempo.ico"
$buildSource = Join-Path (Get-Location).Path "windows-icon-build.rs"
if (!(Test-Path -LiteralPath $iconSource)) { throw "Tempo's Windows icon asset is missing: $iconSource" }
if (!(Test-Path -LiteralPath $buildSource)) { throw "Tempo's Windows build script is missing: $buildSource" }
if ((Get-Item -LiteralPath $iconSource).Length -lt 1000) { throw "Tempo's Windows icon file is unexpectedly small." }

Copy-Item -LiteralPath $iconSource -Destination (Join-Path $assetDirectory "tempo.ico") -Force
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
Write-Host "Prepared Tempo's T app icon and 1.10.3 Windows version resources."
