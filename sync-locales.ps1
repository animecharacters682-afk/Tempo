param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$project = (Resolve-Path $ProjectPath).Path
$target = $env:TEMPO_BUILD_TARGET
if ([string]::IsNullOrWhiteSpace($target)) {
    throw "TEMPO_BUILD_TARGET is required so the locale export runs for the current build platform."
}

$localeDirectory = Join-Path $project "assets/lang"
if (!(Test-Path $localeDirectory)) {
    throw "Missing locale directory: $localeDirectory"
}
if (@(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File).Count -eq 0) {
    throw "No locale JSON files were found in $localeDirectory."
}

# Export the exact UI strings with Rust's own parser, the same source used by
# every_language_has_every_text_and_no_other. This avoids a second parser here.
$exportPath = Join-Path $project ".tempo-texts-for-translators.json"
if (Test-Path $exportPath) {
    Remove-Item -LiteralPath $exportPath -Force
}
$previousTextsPath = $env:ZYROFLOW_TEXTS
try {
    $env:ZYROFLOW_TEXTS = $exportPath
    Push-Location $project
    try {
        Write-Host "Exporting canonical UI strings for $target."
        & cargo test --release --bin zyroflow --target $target texts_for_translators -- --ignored
        if ($LASTEXITCODE -ne 0) {
            throw "Tempo's translator-export test failed for target $target."
        }
    } finally {
        Pop-Location
    }
} finally {
    if ($null -eq $previousTextsPath) {
        Remove-Item Env:ZYROFLOW_TEXTS -ErrorAction SilentlyContinue
    } else {
        $env:ZYROFLOW_TEXTS = $previousTextsPath
    }
}

if (!(Test-Path $exportPath)) {
    throw "The Rust translator test did not create its expected text export."
}

try {
    $python = if ($IsWindows) { "python" } else { "python3" }
    & $python (Join-Path $PSScriptRoot "sync-locales.py") $localeDirectory $exportPath
    if ($LASTEXITCODE -ne 0) {
        throw "Cross-platform locale synchronization failed."
    }
} finally {
    Remove-Item -LiteralPath $exportPath -Force -ErrorAction SilentlyContinue
}
