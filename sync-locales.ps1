param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$project = (Resolve-Path $ProjectPath).Path
$target = $env:TEMPO_BUILD_TARGET
if ([string]::IsNullOrWhiteSpace($target)) {
    throw "TEMPO_BUILD_TARGET is required so the locale export runs for the current build platform."
}

$localeDirectory = Join-Path $project "assets/lang"
if (!(Test-Path $localeDirectory)) {
    throw "Missing locale directory: $localeDirectory"
}
$localeFiles = @(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) {
    throw "No locale JSON files were found in $localeDirectory."
}

# Do not duplicate Rust string parsing here. Ask the app's own ignored
# translator-export test to emit the exact canonical list used by its
# every_language_has_every_text_and_no_other test. This also avoids OS-specific
# CRLF/LF, escape, and multiline-continuation differences.
$exportPath = Join-Path $project ".tempo-texts-for-translators.json"
if (Test-Path $exportPath) {
    Remove-Item -LiteralPath $exportPath -Force
}

$previousTextsPath = $env:ZYROFLOW_TEXTS
try {
    $env:ZYROFLOW_TEXTS = $exportPath
    Push-Location $project
    try {
        Write-Host "Exporting canonical UI strings with the Rust translator test for target $target."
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
    $exportJson = [System.IO.File]::ReadAllText($exportPath, [System.Text.Encoding]::UTF8)
$sourceTexts = @(ConvertFrom-Json -InputObject $exportJson)
} finally {
    Remove-Item -LiteralPath $exportPath -Force -ErrorAction SilentlyContinue
}

$sourceTextKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($text in $sourceTexts) {
    if ($text -isnot [string]) {
        throw "The Rust translator export contains a non-string entry."
    }
    [void]$sourceTextKeys.Add($text)
}

if ($sourceTextKeys.Count -le 200 -or !$sourceTextKeys.Contains("Paste a macro")) {
    throw "The Rust translator export is incomplete ($($sourceTextKeys.Count) texts); refusing to alter locale catalogs."
}

$added = 0
$removed = 0
foreach ($localeFile in $localeFiles) {
    $catalog = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($catalog -isnot [System.Collections.IDictionary]) {
        throw "Locale file is not a JSON object: $($localeFile.Name)"
    }

    $changed = $false

    # The unit test rejects obsolete keys, so remove only keys absent from
    # the exact source list. Existing translations are kept unchanged.
    foreach ($existingKey in @($catalog.Keys)) {
        if (!$sourceTextKeys.Contains([string]$existingKey)) {
            [void]$catalog.Remove($existingKey)
            $removed++
            $changed = $true
        }
    }

    # These three retired multiline/long-form entries were present in the
    # Indonesian catalog even though the Rust translator export omitted them.
    # Remove them explicitly as a regression guard, then assert below.
    $knownRetiredTexts = @(
        "IF YOU PAID FOR THIS SOFTWARE OR RECEIVED IT AS PART OF A BUNDLE FOLLOWING PAYMENT,`nYOU HAVE BEEN SCAMMED AND SHOULD DEMAND YOUR MONEY BACK IMMEDIATELY."
        "The most keys it presses a second. It holds back a macro that is faster than the game can follow, and paces one that repeats with no waits of its own."
        "Recording, {count} presses and releases so far. Play it in Rivals or here, then press Stop or Esc. Clicks of the left and right mouse buttons are left out."
    )
    foreach ($retiredText in $knownRetiredTexts) {
        if ($catalog.Contains($retiredText)) {
            [void]$catalog.Remove($retiredText)
            $removed++
            $changed = $true
        }
    }

    # Add missing UI strings using the source-language text as a valid fallback.
    foreach ($key in $sourceTextKeys) {
        if (!$catalog.Contains($key)) {
            $catalog[$key] = $key
            $added++
            $changed = $true
        }
    }

    foreach ($retiredText in $knownRetiredTexts) {
        if ($catalog.Contains($retiredText)) {
            throw "Retired locale text remains in $($localeFile.Name): $retiredText"
        }
    }

    if ($changed) {
        $json = ConvertTo-Json -InputObject $catalog -Depth 100
        [System.IO.File]::WriteAllText($localeFile.FullName, $json + [Environment]::NewLine, $utf8)
    }
}

Write-Host "Synchronized $($localeFiles.Count) locale catalogs against $($sourceTextKeys.Count) canonical Rust UI strings; added $added fallback(s), removed $removed obsolete key(s)."
