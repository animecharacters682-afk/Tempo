[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$guiPath = Join-Path $root "src/gui.rs"
$soundPath = Join-Path $root "src/sound.rs"
$utf8 = [Text.UTF8Encoding]::new($false)

foreach ($path in @($guiPath, $soundPath)) {
    if (!(Test-Path -LiteralPath $path)) { throw "Required source file is missing: $path" }
}

$gui = [IO.File]::ReadAllText($guiPath).Replace("\`r\`n", "\`n")
$sound = [IO.File]::ReadAllText($soundPath).Replace("\`r\`n", "\`n")

# The Macro Studio patch added a new five-note Z/T entry sound. Restore the
# previous page-open behavior instead: keep the existing navigation cue.
$entryCallPattern = '(?s)if self\.shot\.is_none\(\)\s*\{\s*if self\.ready\(\)\s*&&\s*page\.loading_label\(\)\.is_some\(\)\s*&&\s*!calm\(\)\s*\{\s*sound::zyro_entry\(\);\s*\}\s*else\s*\{\s*sound::navigate\(\);\s*\}\s*\}'
$entryCallCount = [regex]::Matches($gui, $entryCallPattern).Count
if ($entryCallCount -eq 1) {
    $gui = [regex]::Replace($gui, $entryCallPattern, 'if self.shot.is_none() { sound::navigate(); }', 1)
} elseif ($entryCallCount -gt 1) {
    throw "Found multiple T-entry sound call blocks; refusing to alter ambiguous audio code."
}

# Remove only the new zyro_entry function introduced by the Macro Studio patch.
# Keep navigate/click/success/error/download and all other existing sound functions.
$entryFunctionPattern = '(?ms)^///[^\r\n]*signature Z-entry cue[^\r\n]*\r?\n^pub fn zyro_entry\(\) \{\r?\n.*?^\}\r?\n?'
$entryFunctionCount = [regex]::Matches($sound, $entryFunctionPattern).Count
if ($entryFunctionCount -eq 1) {
    $sound = [regex]::Replace($sound, $entryFunctionPattern, '', 1)
} elseif ($entryFunctionCount -gt 1) {
    throw "Found multiple T-entry sound definitions; refusing to alter ambiguous audio code."
} elseif ($sound.Contains("pub fn zyro_entry()")) {
    throw "Found an unexpected T-entry function shape; refusing to alter it automatically."
}

if ($gui.Contains("sound::zyro_entry()") -or $sound.Contains("pub fn zyro_entry()")) {
    throw "The unwanted T-entry sound is still connected."
}
if (!$gui.Contains("sound::navigate()")) {
    throw "The existing navigation sound call was not preserved."
}

[IO.File]::WriteAllText($guiPath, $gui, $utf8)
[IO.File]::WriteAllText($soundPath, $sound, $utf8)
Write-Host "Removed only the unrequested T-entry cue; preserved the existing navigation and UI sounds."
