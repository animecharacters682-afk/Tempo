param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$localeDirectory = Join-Path $ProjectPath "assets/lang"
if (!(Test-Path $localeDirectory)) { throw "Missing locale directory: $localeDirectory" }

$localeFiles = @(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) { throw "No locale JSON files were found in $localeDirectory." }

# Locale filenames vary between source-pack versions. Treat the union of
# source-text keys as canonical so this works without assuming en.json exists.
$catalogs = @()
$allKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($localeFile in $localeFiles) {
    $catalog = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($catalog -isnot [System.Collections.IDictionary]) {
        throw "Locale file is not a JSON object: $($localeFile.Name)"
    }
    $catalogs += ,@{ File = $localeFile; Data = $catalog }
    foreach ($key in $catalog.Keys) {
        [void]$allKeys.Add([string]$key)
    }
}

$added = 0
foreach ($entry in $catalogs) {
    $catalog = $entry.Data
    $changed = $false
    foreach ($key in $allKeys) {
        if (!$catalog.Contains($key)) {
            # Use the canonical source text as a safe fallback until translated.
            $catalog[$key] = $key
            $added++
            $changed = $true
        }
    }
    if ($changed) {
        $json = ConvertTo-Json -InputObject $catalog -Depth 100
        [System.IO.File]::WriteAllText($entry.File.FullName, $json + "`n", $utf8)
    }
}

Write-Host "Synchronized $($localeFiles.Count) locale catalogs; added $added missing fallback text(s)."
