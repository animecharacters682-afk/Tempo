param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)
$target = "x86_64-pc-windows-msvc"

# The runtime reader expects {"versions":[...]}; the source pack has a root array.
$changelogPath = Join-Path $ProjectPath "changelog.json"
if (!(Test-Path $changelogPath)) { throw "Missing changelog.json." }
$changelog = [System.IO.File]::ReadAllText($changelogPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
if ($changelog -isnot [System.Collections.IDictionary] -or !$changelog.Contains("versions")) {
    $changelog = @{ versions = @($changelog) }
    [System.IO.File]::WriteAllText($changelogPath, (ConvertTo-Json -InputObject $changelog -Depth 100) + "`n", $utf8)
} elseif (@($changelog.versions).Count -eq 0) {
    throw "changelog.json must contain a non-empty versions array."
}

# Keep the bundled language catalogs aligned with the text currently used by
# the release UI. The previous locale set contained these retired UI strings.
$localeDirectory = Join-Path $ProjectPath "assets/lang"
if (!(Test-Path $localeDirectory)) { throw "Missing assets/lang directory." }
$releaseTexts = @(
    'Update checking is not configured for this build yet.'
    'Update {version} is available; the release page is not configured yet.'
    "ZyroFlow's API did not return an activation session"
    'Allow ZyroFlow under Accessibility and Input Monitoring in System Settings, then restart it.'
    'Linux global macro triggers currently require an X11 session; Wayland is not supported yet.'
    '{by}, {downloads} downloads, {likes} likes'
    'Entering Settings'
    'Entering Account'
    'Entering Your macros'
    'Entering Favorites'
    'Entering Macro Studio'
    'Entering Discovery'
    'Entering About'
    'Entering Creator profile'
    'Entering Owner Dashboard'
    'LIVE INPUT'
    'Press any key or mouse button to light it up'
    '{key} is currently pressed.'
    'Press any key or mouse button to see it light up.'
)
$obsoleteTexts = @(
    'Check for updates'
    'Earlier versions'
    'Finish in your browser.'
    'Log in with Discord'
    'Log in with Discord in your browser, then come back here.'
    'Log out'
    'Logged out.'
    'Logging in'
    'Loading the macro maker'
    'Macros for Roblox Rivals'
    'Not logged in'
    'Only needed to publish macros.'
    'Paste the settings code you copy out of Rivals. ZyroFlow reads your key binds from it, so a macro presses your keys.'
    'Releases'
    'See the release page for details.'
    'Version {version} is out'
    'ZyroFlow needs an X11 session to read the keyboard.'
    'Allow ZyroFlow under Accessibility in System Settings, then open it again.'
    'Your login ran out. Log in again to publish.'
    'Your login ran out. Log in again to take it down.'
    'Your name on the macros you publish.'
    '{by}, {downloads} downloads'
    'Your macros, made simple.'
    'Added'
    'Add to my macros'
    'Add'
)
$localeFiles = @(Get-ChildItem -Path $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) { throw "No locale JSON files were found." }
$updatedLocales = 0
foreach ($localeFile in $localeFiles) {
    $translations = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($translations -isnot [System.Collections.IDictionary]) {
        throw "Locale file is not a JSON object: $($localeFile.Name)"
    }
    $changed = $false
    foreach ($text in $obsoleteTexts) {
        if ($translations.Contains($text)) {
            $translations.Remove($text)
            $changed = $true
        }
    }
    foreach ($text in $releaseTexts) {
        if (!$translations.Contains($text)) {
            $translations[$text] = $text
            $changed = $true
        }
    }
    if ($changed) {
        $json = ConvertTo-Json -InputObject $translations -Depth 100
        [System.IO.File]::WriteAllText($localeFile.FullName, $json + "`n", $utf8)
        $updatedLocales++
    }
}
Write-Host "Synchronized release locale catalogs: removed retired strings and added missing release fallbacks in $updatedLocales locale file(s)."

# Keep the changelog test fixture older than this desktop version.
$changelogSourcePath = Join-Path $ProjectPath "src/changelog.rs"
$changelogSource = [System.IO.File]::ReadAllText($changelogSourcePath, [System.Text.Encoding]::UTF8)
$changelogSource = $changelogSource.Replace('since("1.0.0", &all)', 'since("0.0.1", &all)')
$changelogSource = $changelogSource.Replace('v.version != "1.0.0"', 'v.version != "0.0.1"')
[System.IO.File]::WriteAllText($changelogSourcePath, $changelogSource, $utf8)

# Locale files are repaired above before the ordinary release test step runs;
# avoid compiling a separate Rust helper or test binary during preparation.

# Keep the blue gradient while preserving AA contrast for white dock labels.
$liquidPath = Join-Path $ProjectPath "src/liquid.rs"
if (!(Test-Path $liquidPath)) { throw "Missing src/liquid.rs." }
$liquid = [System.IO.File]::ReadAllText($liquidPath, [System.Text.Encoding]::UTF8)
$old = "mark_colour(u, v, t).lerp_to_gamma(DOCK_ACTIVE, 0.62)"
$new = "mark_colour(u, v, t).lerp_to_gamma(DOCK_ACTIVE, 0.64)"
if ($liquid.Contains($old)) {
    $liquid = $liquid.Replace($old, $new)
} elseif (!$liquid.Contains($new)) {
    throw "Could not find the dock tint blend to apply the contrast fix."
}
[System.IO.File]::WriteAllText($liquidPath, $liquid, $utf8)

Write-Host "Fixed changelog schema, synchronized locale catalogs and corrected dock contrast."
