param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"

function Read-Text([string]$Path) {
    if (!(Test-Path $Path)) { throw "Required release file is missing: $Path" }
    return [System.IO.File]::ReadAllText($Path)
}
function Write-Text([string]$Path, [string]$Value) {
    [System.IO.File]::WriteAllText($Path, $Value, [System.Text.UTF8Encoding]::new($false))
}

# The API is authoritative for admin privileges; the desktop source must not embed owner identity.
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$gui = Read-Text $guiPath
$requiredGui = @(
    'fn owner_access(&self) -> bool',
    'login.admin',
    'fn owner_dashboard(&mut self, ui: &mut Ui)',
    'api::change(&token, id, &changed)',
    'api::set_pinned(&token, id, pinned)',
    'api::remove(&token, id)'
)
foreach ($fragment in $requiredGui) {
    if (!$gui.Contains($fragment)) { throw "Owner dashboard authorization or feature check failed: missing $fragment" }
}
if ($gui.Contains("OWNER_DISCORD_ID") -or $gui -match '\b\d{18,21}\b') {
    throw "The desktop client source must not embed a Discord owner identifier."
}
# The original top navigation and the redesigned sidebar use different guarded routes.
$ownerNavigationGuard = $gui.Contains('*page != Page::Owner || owner_access') -or $gui.Contains('if self.owner_access(){') -or $gui.Contains('if self.owner_access() {')
if (!$ownerNavigationGuard) {
    throw "Owner Dashboard navigation is not filtered to the authorized owner."
}
if (!$gui.Contains('Page::Owner if !self.owner_access() => self.owner_denied(ui)')) {
    throw "Owner Dashboard route is missing its second access check."
}

# Ship as semantic version 1.0.0 (displayed in the app as 1.00).
$manifestPath = Join-Path $ProjectPath "Cargo.toml"
$manifest = Read-Text $manifestPath
if ($manifest -notmatch '(?m)^version = "1\.0\.0"$') {
    $updated = [regex]::Replace($manifest, '(?m)^version = "[^"]+"$', 'version = "1.0.0"', 1)
    if ($updated -eq $manifest) { throw "Could not locate package version in Cargo.toml." }
    $manifest = $updated
    Write-Text $manifestPath $manifest
}

# Thin LTO enables cross-crate release optimization without forcing single-unit code generation.
$releaseProfile = [regex]::Match($manifest, '(?ms)^\[profile\.release\]\r?\n.*?(?=^\[|\z)')
if (!$releaseProfile.Success) {
    throw "Could not find the Cargo release profile for thin LTO."
}
if ($releaseProfile.Value -notmatch '(?m)^lto\s*=\s*"thin"
$lockPath = Join-Path $ProjectPath "Cargo.lock"
if (Test-Path $lockPath) {
    $lock = Read-Text $lockPath
    $updated = [regex]::Replace($lock, '(?ms)(\[\[package\]\]\r?\nname = "zyroflow"\r?\nversion = )"[^"]+"', '$1"1.0.0"', 1)
    if ($updated -eq $lock -and $lock -notmatch '(?ms)\[\[package\]\]\r?\nname = "zyroflow"\r?\nversion = "1\.0\.0"') {
        throw "Could not update ZyroFlow's Cargo.lock package version."
    }
    Write-Text $lockPath $updated
}

# Give the release a user-facing 1.00 label without breaking semver/API comparisons.
$changelogSourcePath = Join-Path $ProjectPath "src/changelog.rs"
$changelogSource = Read-Text $changelogSourcePath
if (!$changelogSource.Contains('pub const DISPLAY: &str')) {
    $anchor = 'pub const CURRENT: &str = env!("CARGO_PKG_VERSION");'
    if (!$changelogSource.Contains($anchor)) { throw "Could not locate changelog version constant." }
    $changelogSource = $changelogSource.Replace(
        $anchor,
        $anchor + [Environment]::NewLine + 'pub const DISPLAY: &str = "1.00";'
    )
    Write-Text $changelogSourcePath $changelogSource
}

$aboutPath = Join-Path $ProjectPath "src/gui/about.rs"
$about = Read-Text $aboutPath
$about = $about.Replace('format!("Version {VERSION}")', 'format!("Version {}", changelog::DISPLAY)')
$about = $about.Replace('format!("ZyroFlow {VERSION}")', 'format!("ZyroFlow {}", changelog::DISPLAY)')
Write-Text $aboutPath $about

$gui = Read-Text $guiPath
$gui = $gui.Replace('concat!("ZyroFlow ", env!("CARGO_PKG_VERSION"))', 'format!("ZyroFlow {}", changelog::DISPLAY)')
Write-Text $guiPath $gui

# Add a release entry once, preserving the previous 0.1.0 history.
$changelogPath = Join-Path $ProjectPath "changelog.json"
$history = (Read-Text $changelogPath) | ConvertFrom-Json
$prior = @($history.versions | Where-Object { $_.version -ne "1.0.0" })
$release = [pscustomobject]@{
    version = "1.0.0"
    date = "2026-12-23"
    changes = @(
        "Introduced a refreshed ZyroFlow workspace with clearer navigation and a redesigned Discovery experience.",
        "Added visible download and like totals to published community macros.",
        "Improved macro browsing, catalogue search and interaction feedback.",
        "Promoted ZyroFlow to its first 1.00 release line with consistent version labels and release metadata."
    )
}
$history.versions = @($release) + $prior
Write-Text $changelogPath (ConvertTo-Json -InputObject $history -Depth 12)

$readmePath = Join-Path $ProjectPath "README.md"
$readme = Read-Text $readmePath
$readme = [regex]::Replace($readme, '^# ZyroFlow [^\r\n]+', '# ZyroFlow 1.00 — Windows desktop macro application', 1)
# Discovery administration is a private capability, not a public release-note item.
$readme = [regex]::Replace($readme, '(?ms)^## Discovery ownership\s*\r?\n.*?(?=\r?\n## |\z)', '')
Write-Text $readmePath ($readme.TrimEnd() + [Environment]::NewLine)

# Public-facing metadata must never identify the private owner account or admin console.
$publicText = (Read-Text $changelogPath) + [Environment]::NewLine + (Read-Text $readmePath)
if ($publicText -match '\b\d{18,21}\b|Owner Dashboard|admin=true|ZYROFLOW_ADMIN_DISCORD_IDS') {
    throw "Private owner/admin details leaked into public release metadata."
}

$notesPath = Join-Path $ProjectPath "BUILD-NOTES.txt"
if (Test-Path $notesPath) {
    $notes = Read-Text $notesPath
    $notes = [regex]::Replace($notes, '^ZYROFLOW [^\r\n]+', 'ZYROFLOW 1.00 — RELEASE BUILD', 1)
    Write-Text $notesPath $notes
}

Write-Host "Configured ZyroFlow 1.00 release metadata."
) {
    if ($releaseProfile.Value -match '(?m)^lto\s*=') {
        throw "Cargo release profile already defines a different LTO mode; refusing to overwrite it."
    }
    $replacement = '1lto = "thin"' + [Environment]::NewLine
    $manifest = [regex]::Replace($manifest, '(?m)^(\[profile\.release\]\r?\n)', $replacement, 1)
    if (!$manifest.Contains('lto = "thin"')) {
        throw "Could not enable thin LTO in Cargo.toml."
    }
    Write-Text $manifestPath $manifest
}

# Keep the committed lockfile in step with the package manifest.
$lockPath = Join-Path $ProjectPath "Cargo.lock"
if (Test-Path $lockPath) {
    $lock = Read-Text $lockPath
    $updated = [regex]::Replace($lock, '(?ms)(\[\[package\]\]\r?\nname = "zyroflow"\r?\nversion = )"[^"]+"', '$1"1.0.0"', 1)
    if ($updated -eq $lock -and $lock -notmatch '(?ms)\[\[package\]\]\r?\nname = "zyroflow"\r?\nversion = "1\.0\.0"') {
        throw "Could not update ZyroFlow's Cargo.lock package version."
    }
    Write-Text $lockPath $updated
}

# Give the release a user-facing 1.00 label without breaking semver/API comparisons.
$changelogSourcePath = Join-Path $ProjectPath "src/changelog.rs"
$changelogSource = Read-Text $changelogSourcePath
if (!$changelogSource.Contains('pub const DISPLAY: &str')) {
    $anchor = 'pub const CURRENT: &str = env!("CARGO_PKG_VERSION");'
    if (!$changelogSource.Contains($anchor)) { throw "Could not locate changelog version constant." }
    $changelogSource = $changelogSource.Replace(
        $anchor,
        $anchor + [Environment]::NewLine + 'pub const DISPLAY: &str = "1.00";'
    )
    Write-Text $changelogSourcePath $changelogSource
}

$aboutPath = Join-Path $ProjectPath "src/gui/about.rs"
$about = Read-Text $aboutPath
$about = $about.Replace('format!("Version {VERSION}")', 'format!("Version {}", changelog::DISPLAY)')
$about = $about.Replace('format!("ZyroFlow {VERSION}")', 'format!("ZyroFlow {}", changelog::DISPLAY)')
Write-Text $aboutPath $about

$gui = Read-Text $guiPath
$gui = $gui.Replace('concat!("ZyroFlow ", env!("CARGO_PKG_VERSION"))', 'format!("ZyroFlow {}", changelog::DISPLAY)')
Write-Text $guiPath $gui

# Add a release entry once, preserving the previous 0.1.0 history.
$changelogPath = Join-Path $ProjectPath "changelog.json"
$history = (Read-Text $changelogPath) | ConvertFrom-Json
$prior = @($history.versions | Where-Object { $_.version -ne "1.0.0" })
$release = [pscustomobject]@{
    version = "1.0.0"
    date = "2026-12-23"
    changes = @(
        "Introduced a refreshed ZyroFlow workspace with clearer navigation and a redesigned Discovery experience.",
        "Added visible download and like totals to published community macros.",
        "Improved macro browsing, catalogue search and interaction feedback.",
        "Promoted ZyroFlow to its first 1.00 release line with consistent version labels and release metadata."
    )
}
$history.versions = @($release) + $prior
Write-Text $changelogPath (ConvertTo-Json -InputObject $history -Depth 12)

$readmePath = Join-Path $ProjectPath "README.md"
$readme = Read-Text $readmePath
$readme = [regex]::Replace($readme, '^# ZyroFlow [^\r\n]+', '# ZyroFlow 1.00 — Windows desktop macro application', 1)
# Discovery administration is a private capability, not a public release-note item.
$readme = [regex]::Replace($readme, '(?ms)^## Discovery ownership\s*\r?\n.*?(?=\r?\n## |\z)', '')
Write-Text $readmePath ($readme.TrimEnd() + [Environment]::NewLine)

# Public-facing metadata must never identify the private owner account or admin console.
$publicText = (Read-Text $changelogPath) + [Environment]::NewLine + (Read-Text $readmePath)
if ($publicText -match '\b\d{18,21}\b|Owner Dashboard|admin=true|ZYROFLOW_ADMIN_DISCORD_IDS') {
    throw "Private owner/admin details leaked into public release metadata."
}

$notesPath = Join-Path $ProjectPath "BUILD-NOTES.txt"
if (Test-Path $notesPath) {
    $notes = Read-Text $notesPath
    $notes = [regex]::Replace($notes, '^ZYROFLOW [^\r\n]+', 'ZYROFLOW 1.00 — RELEASE BUILD', 1)
    Write-Text $notesPath $notes
}

Write-Host "Configured ZyroFlow 1.00 release metadata."
