param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$localeDirectory = Join-Path $ProjectPath "assets/lang"
$englishPath = Join-Path $localeDirectory "en.json"
if (!(Test-Path $englishPath)) { throw "Missing English locale source: $englishPath" }

$english = [System.IO.File]::ReadAllText($englishPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
if ($english -isnot [System.Collections.IDictionary]) {
    throw "English locale must be a JSON object."
}

$localeFiles = @(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) { throw "No locale JSON files were found." }

$added = 0
$removed = 0
foreach ($localeFile in $localeFiles) {
    if ($localeFile.Name -eq "en.json") { continue }

    $translations = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($translations -isnot [System.Collections.IDictionary]) {
        throw "Locale file is not a JSON object: $($localeFile.Name)"
    }

    $changed = $false
    foreach ($key in @($translations.Keys)) {
        if (!$english.Contains($key)) {
            $translations.Remove($key)
            $removed++
            $changed = $true
        }
    }
    foreach ($key in $english.Keys) {
        if (!$translations.Contains($key)) {
            $translations[$key] = $english[$key]
            $added++
            $changed = $true
        }
    }

    if ($changed) {
        $json = ConvertTo-Json -InputObject $translations -Depth 100
        [System.IO.File]::WriteAllText($localeFile.FullName, $json + "`n", $utf8)
    }
}

Write-Host "Synchronized locale catalogs with en.json: added $added fallback text(s), removed $removed obsolete text(s)."
