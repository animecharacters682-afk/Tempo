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

# Keep this list and extraction behavior in sync with src/lang.rs::tests::texts().
# That test is the authority: broad scans or regexes also capture comments,
# helper code, and test-only strings that are not part of the shipped UI.
$sourceFiles = @(
    "api.rs",
    "changelog.rs",
    "discord.rs",
    "engine.rs",
    "gui.rs",
    "gui/about.rs",
    "look.rs",
    "macros.rs",
    "settings.rs",
    "tray.rs",
    "widgets.rs"
)
$sourceTextKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)

foreach ($relativePath in $sourceFiles) {
    $sourcePath = Join-Path $sourceDirectory $relativePath
    if (!(Test-Path $sourcePath)) { throw "Required translation source is missing: $sourcePath" }

    $code = [System.IO.File]::ReadAllText($sourcePath, [System.Text.Encoding]::UTF8)
    # The unit test reads only production code, up to this exact test-module marker.
    $testMarker = "#[cfg(test)]" + [char]10 + "mod tests"
    $testAt = $code.IndexOf($testMarker, [System.StringComparison]::Ordinal)
    if ($testAt -ge 0) { $code = $code.Substring(0, $testAt) }

    $searchFrom = 0
    while ($true) {
        $at = $code.IndexOf("tr!(", $searchFrom, [System.StringComparison]::Ordinal)
        if ($at -lt 0) { break }
        $searchFrom = $at + 4

        # Ignore a tr!( occurrence that is the tail of a longer identifier,
        # such as include_str!(...).
        if ($at -gt 0) {
            $before = $code[$at - 1]
            if ([char]::IsLetterOrDigit($before) -or $before -eq '_') { continue }
        }

        $cursor = $at + 4
        while ($cursor -lt $code.Length -and [char]::IsWhiteSpace($code[$cursor])) { $cursor++ }
        if ($cursor -ge $code.Length -or $code[$cursor] -ne '"') { continue }
        $cursor++

        $builder = [System.Text.StringBuilder]::new()
        $closed = $false
        while ($cursor -lt $code.Length) {
            $letter = $code[$cursor]
            $cursor++

            if ($letter -eq '"') {
                $closed = $true
                break
            }

            if ($letter -ne '\') {
                [void]$builder.Append($letter)
                continue
            }

            if ($cursor -ge $code.Length) { break }
            $escaped = $code[$cursor]
            $cursor++

            if ($escaped -eq 'n') {
                [void]$builder.Append([char]10)
            } elseif ($escaped -eq 'u') {
                # Rust's text extractor skips the opening brace, reads hex
                # digits through '}', then appends that Unicode scalar.
                if ($cursor -ge $code.Length -or $code[$cursor] -ne '{') {
                    throw "Malformed Unicode escape in translation text in $sourcePath."
                }
                $cursor++
                $hexStart = $cursor
                while ($cursor -lt $code.Length -and $code[$cursor] -ne '}') { $cursor++ }
                if ($cursor -ge $code.Length) { throw "Unclosed Unicode escape in $sourcePath." }
                $hex = $code.Substring($hexStart, $cursor - $hexStart)
                $cursor++
                try {
                    $codePoint = [Convert]::ToInt32($hex, 16)
                    [void]$builder.Append([char]::ConvertFromUtf32($codePoint))
                } catch {
                    throw "Invalid Unicode escape in $sourcePath."
                }
            } elseif ($escaped -eq [char]10) {
                # A backslash followed by a newline joins the next source line;
                # the Rust test consumes all indentation whitespace as well.
                while ($cursor -lt $code.Length -and [char]::IsWhiteSpace($code[$cursor])) { $cursor++ }
            } else {
                # Match the Rust test: escaped quotes and slashes become that character.
                [void]$builder.Append($escaped)
            }
        }

        if (!$closed) { throw "Unclosed tr!() string literal in $sourcePath." }
        [void]$sourceTextKeys.Add($builder.ToString())
    }
}

# Mirror the language test's sanity checks before touching translation files.
if ($sourceTextKeys.Count -le 200 -or !$sourceTextKeys.Contains("Paste a macro")) {
    throw "Extracted only $($sourceTextKeys.Count) UI texts; refusing to synchronize an incomplete catalog."
}

$orderedKeys = [string[]]::new($sourceTextKeys.Count)
$sourceTextKeys.CopyTo($orderedKeys)
[Array]::Sort($orderedKeys, [System.StringComparer]::Ordinal)

$added = 0
$removed = 0
foreach ($localeFile in $localeFiles) {
    $catalog = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($catalog -isnot [System.Collections.IDictionary]) {
        throw "Locale file is not a JSON object: $($localeFile.Name)"
    }

    $changed = $false

    # Remove obsolete keys; the test rejects entries that no longer exist in code.
    foreach ($existingKey in @($catalog.Keys)) {
        if (!$sourceTextKeys.Contains([string]$existingKey)) {
            [void]$catalog.Remove($existingKey)
            $removed++
            $changed = $true
        }
    }

    # Add every current source-language string. Existing translations remain intact.
    foreach ($key in $orderedKeys) {
        if (!$catalog.Contains($key)) {
            $catalog[$key] = $key
            $added++
            $changed = $true
        }
    }

    if ($changed) {
        $json = ConvertTo-Json -InputObject $catalog -Depth 100
        [System.IO.File]::WriteAllText($localeFile.FullName, $json + [Environment]::NewLine, $utf8)
    }
}

Write-Host "Synchronized $($localeFiles.Count) locale catalogs against exactly $($sourceTextKeys.Count) Rust UI texts; added $added missing fallback(s), removed $removed obsolete key(s)."
