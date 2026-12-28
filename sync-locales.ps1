param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$localeDirectory = Join-Path $ProjectPath "assets/lang"
$sourceDirectory = Join-Path $ProjectPath "src"
if (!(Test-Path $localeDirectory)) { throw "Missing locale directory: $localeDirectory" }
if (!(Test-Path $sourceDirectory)) { throw "Missing Rust source directory: $sourceDirectory" }

$localeFiles = @(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) { throw "No locale JSON files were found in $localeDirectory." }

# Locale filenames vary between source-pack versions. Start with the union
# of existing catalogs, then include every literal passed to the Rust tr!()
# translation macro. Newly added UI text may not exist in any JSON catalog yet.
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

$sourceTextKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$rustFiles = @(Get-ChildItem -Path $sourceDirectory -Filter "*.rs" -File -Recurse)
foreach ($rustFile in $rustFiles) {
    $rustSource = [System.IO.File]::ReadAllText($rustFile.FullName, [System.Text.Encoding]::UTF8)
    $literalMatches = [regex]::Matches($rustSource, 'tr!\s*\(\s*"((?:\\.|[^"\\])*)"')
    foreach ($literalMatch in $literalMatches) {
        $literal = [regex]::Replace($literalMatch.Groups[1].Value, '\\\r?\n[ \t]*', '')
        try {
            $sourceText = [string](ConvertFrom-Json -InputObject ('"' + $literal + '"'))
        } catch {
            throw "Could not decode a tr!() text literal in $($rustFile.FullName): $literal"
        }
        [void]$sourceTextKeys.Add($sourceText)
    }
}
if ($sourceTextKeys.Count -eq 0) {
    throw "No tr!() text literals were found under $sourceDirectory; refusing to make an incomplete locale update."
}
foreach ($key in $sourceTextKeys) {
    [void]$allKeys.Add($key)
}

$added = 0
foreach ($entry in $catalogs) {
    $catalog = $entry.Data
    $changed = $false
    foreach ($key in $allKeys) {
        if (!$catalog.Contains($key)) {
            # Use the actual source-language UI text as a safe fallback until translated.
            $catalog[$key] = $key
            $added++
            $changed = $true
        }
    }
    if ($changed) {
        $json = ConvertTo-Json -InputObject $catalog -Depth 100
        [System.IO.File]::WriteAllText($entry.File.FullName, $json + [Environment]::NewLine, $utf8)
    }
}

Write-Host "Synchronized $($localeFiles.Count) locale catalogs against $($sourceTextKeys.Count) Rust UI text(s); added $added missing fallback text(s)."
