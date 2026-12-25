[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$src = Join-Path $root "src"
$logoPath = Join-Path $src "logo.rs"
if (!(Test-Path -LiteralPath $logoPath)) { throw "Could not find the logo source: $logoPath" }

$utf8 = [Text.UTF8Encoding]::new($false)
function Read-Utf8([string]$Path) { return [IO.File]::ReadAllText($Path) }
function Write-Utf8([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, $utf8) }

# Replace the old four-piece Z with a four-piece T. The top bar enters from the sides;
# the two stem halves meet in the middle, so the existing intro choreography remains usable.
$logo = Read-Utf8 $logoPath
$tBars = @'
/// Render scanlines of a geometric T: a split top rail and a two-piece vertical stem.
pub fn bars(rows: usize, open: [f32; 4]) -> Vec<Bar> {
    let mut result = Vec::new();
    if rows == 0 { return result; }
    let h = 1.0 / rows as f32;
    for row in 0..rows {
        let y = (row as f32 + 0.5) * h;
        let y0 = row as f32 * h;
        let band = h * 0.70;

        // Top rail, split into two pieces that meet in the centre.
        if (0.15..=0.31).contains(&y) {
            let (dx0, dy0) = (-0.025 * open[0], -0.045 * open[0]);
            let (dx1, dy1) = (0.025 * open[1], -0.045 * open[1]);
            result.push(Bar { x0: 0.17 + dx0, x1: 0.50 + dx0, y0: y0 + dy0, y1: y0 + dy0 + band, piece: 0 });
            result.push(Bar { x0: 0.50 + dx1, x1: 0.83 + dx1, y0: y0 + dy1, y1: y0 + dy1 + band, piece: 1 });
        }

        // Upper half of the stem.
        if (0.27..=0.57).contains(&y) {
            let dx = 0.025 * open[2];
            let dy = -0.025 * open[2];
            result.push(Bar { x0: 0.425 + dx, x1: 0.575 + dx, y0: y0 + dy, y1: y0 + dy + band, piece: 2 });
        }

        // Lower half of the stem.
        if (0.53..=0.85).contains(&y) {
            let dx = -0.025 * open[3];
            let dy = 0.025 * open[3];
            result.push(Bar { x0: 0.425 + dx, x1: 0.575 + dx, y0: y0 + dy, y1: y0 + dy + band, piece: 3 });
        }
    }
    result
}
'@
$barsPattern = '(?s)pub fn bars\(rows: usize, open: \[f32; 4\]\) -> Vec<Bar> \{.*?^\}'
$barsRegex = [regex]::new($barsPattern, [Text.RegularExpressions.RegexOptions]::Multiline)
if ($barsRegex.Matches($logo).Count -ne 1) { throw "Could not safely locate the four-piece logo geometry." }
$logo = $barsRegex.Replace($logo, $tBars.TrimEnd(), 1)
$logo = $logo.Replace("geometric Z mark", "geometric T mark").Replace("forward-flowing Z", "Tempo T")
Write-Utf8 $logoPath $logo

# Rebrand user-facing source strings while leaving legacy environment variable names intact.
Get-ChildItem -LiteralPath $src -Filter "*.rs" -Recurse -File | ForEach-Object {
    $path = $_.FullName
    $text = Read-Utf8 $path
    $text = $text.Replace("ZyroFlow", "Tempo")
    $text = [regex]::Replace($text, '"([^"]*)"', [Text.RegularExpressions.MatchEvaluator]{
        param($match)
        $literal = $match.Value
        if ($literal -match '^"ZYROFLOW_[A-Z0-9_]+"$') { return $literal }
        return $literal.Replace("ZYROFLOW", "TEMPO").Replace("zyroflow", "tempo")
    })

    # Keep existing local app data and persisted preferences; upgrading must not hide saved macros.
    $text = $text.Replace('storage_dir("Tempo")', 'storage_dir("ZyroFlow")')
    $text = $text.Replace('"Tempo.account.preferences"', '"zyroflow.account.preferences"')
    $text = $text.Replace('"tempo.account.preferences"', '"zyroflow.account.preferences"')
    $text = $text.Replace('eframe::storage_dir("Tempo")', 'eframe::storage_dir("ZyroFlow")')

    # New files use .tempo. Old .lore and .zyroflow files remain readable.
    $text = $text.Replace(".zyroflow", ".tempo")
    if ($path -match '[\\/]main\.rs$') {
        $text = $text.Replace('file.to_lowercase().ends_with(".tempo") || file.to_lowercase().ends_with(".lore") || file.to_lowercase().ends_with(".zyroflow")',
            'ends_with(".tempo") || file.to_lowercase().ends_with(".lore") || file.to_lowercase().ends_with(".zyroflow")')
    }
    if ($path -match '[\\/]filetype\.rs$') {
        $text = $text.Replace('(r"Software\Classes\.tempo", "Tempo.macro"),',
            '(r"Software\Classes\.tempo", "Tempo.macro"),' + [Environment]::NewLine +
            '        (r"Software\Classes\.zyroflow", "Tempo.macro"),')
        $text = $text.Replace('["tempo","lore"]', '["tempo","lore","zyroflow"]')
        # Preserve the original MIME identity while advertising every supported macro extension.
        $text = $text.Replace("application/x-tempo", "application/x-zyroflow")
        $globPattern = '<glob pattern=\\?"\*\.tempo\\?"/>\s*<glob pattern=\\?"\*\.lore\\?"/>'
        $globMatch = [regex]::Match($text, $globPattern)
        if ($globMatch.Success) {
            $escape = if ($globMatch.Value.Contains('\')) { '\' } else { '' }
            $quote = [string][char]34
            $open = '<glob pattern=' + $escape + $quote
            $close = $escape + $quote + '/>'
            $replacement = $open + '*.tempo' + $close + $open + '*.zyroflow' + $close + $open + '*.lore' + $close
            $text = $text.Remove($globMatch.Index, $globMatch.Length).Insert($globMatch.Index, $replacement)
        }
        if (!$text.Contains('application/x-zyroflow') -or !$text.Contains('*.zyroflow')) {
            throw "Could not preserve Tempo's legacy Linux macro MIME registration."
        }
    }
    Write-Utf8 $path $text
}

# Rename the Z sound cue functions after the existing build patches have installed them.
$soundPath = Join-Path $src "sound.rs"
$sound = Read-Utf8 $soundPath
$sound = $sound.Replace("zyro_entry", "tempo_entry").Replace("zyro_impact", "tempo_impact")
$sound = $sound.Replace("signature Z-entry", "signature T-entry").Replace("Z pieces meet", "T pieces meet")

# Assemble the full music-reduced SFX from small repository parts.
$sfxDirectory = Join-Path $PSScriptRoot "sfx"
$sfxParts = @(Get-ChildItem -LiteralPath $sfxDirectory -Filter "tempo-impact-*.b64" -File | Sort-Object Name)
if ($sfxParts.Count -ne 4) { throw "Expected the four complete Tempo SFX audio parts." }
$encodedAudio = ($sfxParts | ForEach-Object { [IO.File]::ReadAllText($_.FullName).Trim() }) -join ""
if ($encodedAudio.Length -ne 7212) { throw "Tempo SFX audio parts have an unexpected combined length." }
try { $audioBytes = [Convert]::FromBase64String($encodedAudio) } catch { throw "Tempo SFX audio parts could not be decoded: $_" }
if ($audioBytes.Length -ne 5408 -or $audioBytes[0] -ne 0x49 -or $audioBytes[1] -ne 0x44 -or $audioBytes[2] -ne 0x33) {
    throw "The complete Tempo SFX asset failed its MP3 size/header check."
}
$assetsDirectory = Join-Path $root "assets"
New-Item -ItemType Directory -Force -Path $assetsDirectory | Out-Null
[IO.File]::WriteAllBytes((Join-Path $assetsDirectory "tempo-impact.mp3"), $audioBytes)
$impactPattern = '(?ms)^pub fn tempo_impact\(\) \{.*?^\}'
$impactRegex = [regex]::new($impactPattern)
if ($impactRegex.Matches($sound).Count -ne 1) { throw "Could not safely find the T intro sound function." }
$impactFunction = @'
/// Full-length music-reduced sound effect, played from the start of the T animation.
pub fn tempo_impact() {
    if !ENABLED.load(Ordering::Relaxed) { return; }
    let master = f32::from_bits(MASTER.load(Ordering::Relaxed));
    let ui = f32::from_bits(UI.load(Ordering::Relaxed));
    let gain = (master * ui * 0.64).clamp(0.0, 0.48);
    if gain <= 0.001 { return; }
    std::thread::spawn(move || {
        let Ok((_stream, handle)) = OutputStream::try_default() else { return };
        let Ok(sink) = Sink::try_new(&handle) else { return };
        let audio: &'static [u8] = include_bytes!("../assets/tempo-impact.mp3");
        let Ok(source) = rodio::Decoder::new(std::io::Cursor::new(audio)) else { return };
        sink.append(source.amplify(gain));
        sink.sleep_until_end();
    });
}
'@
$sound = $impactRegex.Replace($sound, $impactFunction.TrimEnd(), 1)
$sound = $sound.Replace("Original synthesized Tempo UI sounds. All sounds are generated at runtime; no third-party audio assets.", "Tempo UI sounds with a full-length, music-reduced T intro effect embedded.")
Write-Utf8 $soundPath $sound

$widgetsPath = Join-Path $src "widgets.rs"
$widgets = Read-Utf8 $widgetsPath
$widgets = $widgets.Replace("four Z pieces", "four T pieces").Replace("Z pieces", "T pieces").Replace("Z-piece", "T-piece")

# Keep all T styles on the same 1.90-second landing so the full SFX ends on impact.
$widgets = $widgets.Replace('pub const MOVE: (f32, f32) = (0.2, 1.75);', 'pub const MOVE: (f32, f32) = (0.2, 1.90);')
$landingPattern = '(?ms)fn landing\(self\) -> f32 \{\s*if self\.style == IntroStyle::V1 \{ MOVE\.1 \} else \{ MOVE\.1 - 0\.2 - roll\(self\.seed\) \* 0\.2 \}\s*\}'
$landingRegex = [regex]::new($landingPattern)
if ($landingRegex.Matches($widgets).Count -eq 1) {
    $widgets = $landingRegex.Replace($widgets, 'fn landing(self) -> f32 { MOVE.1 }', 1)
} elseif (!$widgets.Contains('fn landing(self) -> f32 { MOVE.1 }')) {
    throw "Could not synchronize every T animation style to the full SFX."
}
if (!$widgets.Contains('pub const MOVE: (f32, f32) = (0.2, 1.90);')) {
    throw "The T animation flight duration was not updated to match the full SFX."
}

Write-Utf8 $widgetsPath $widgets

$guiPath = Join-Path $src "gui.rs"
$gui = Read-Utf8 $guiPath
$gui = $gui.Replace("sound::zyro_entry()", "sound::tempo_entry()").Replace("sound::zyro_impact()", "sound::tempo_impact()")
# Start the full cue with the T animation, and let the page wait for its final hit.
$gui = $gui.Replace("into >= self.intro_style.impact_time()", "into >= 0.0")
$gui = $gui.Replace("t >= self.intro_style.impact_time()", "t >= 0.0")
$gui = $gui.Replace("const PAGE_INTRO: f32 = MOVE.1 + 0.55;", "const PAGE_INTRO: f32 = MOVE.1 + 0.70;")
if (!$gui.Contains("into >= 0.0") -or !$gui.Contains("t >= 0.0") -or !$gui.Contains("const PAGE_INTRO: f32 = MOVE.1 + 0.70;")) {
    throw "The complete T sound was not synchronized to both intro animations."
}
# The logo texture remains stored under its existing internal field name.
$gui = $gui.Replace("self.tempo.get_or_insert_with(mark)", "self.zyroflow.get_or_insert_with(mark)")
if ($gui.Contains("self.tempo.get_or_insert_with(mark)")) { throw "Tempo logo texture field rename was not reconciled." }
$gui = $gui.Replace("Z page-entry intro", "T page-entry intro").Replace("Z-entry", "T-entry")
# The saved macro import action stays neutral; the new extension is offered alongside legacy formats.
$gui = $gui.Replace('add_filter("Macro files", &["lore"])', 'add_filter("Macro files", &["tempo", "lore", "zyroflow"])')

# Final sidebar layout pass: place the dashboard under the macro switch and make the rail scroll.
$railStart = $gui.IndexOf("    fn workspace_rail(")
$railEnd = $gui.IndexOf("    fn top_navigation(", $railStart)
if ($railStart -lt 0 -or $railEnd -lt 0) { throw "Could not locate the final workspace rail for Owner Dashboard placement." }
$rail = $gui.Substring($railStart, $railEnd - $railStart)
$ownerButton = '            self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");'
$bottomUpStart = $rail.IndexOf("        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {")
if ($bottomUpStart -lt 0) { throw "Could not locate the workspace rail's pinned footer." }

# Remove the old dashboard row above the playback toggle, but keep the OWNER heading.
$oldOwnerIndex = $rail.IndexOf($ownerButton)
if ($oldOwnerIndex -ge 0 -and $oldOwnerIndex -lt $bottomUpStart) {
    $rail = $rail.Remove($oldOwnerIndex, $ownerButton.Length)
    $bottomUpStart = $rail.IndexOf("        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {")
}
$footer = $rail.Substring($bottomUpStart)
if (!$footer.Contains($ownerButton)) {
    $accountEnd = [regex]::Match($footer, '(?m)^ {16}self\.account_at\(ui, account, true\);\r?\n^ {12}\}')
    if (!$accountEnd.Success) { throw "Could not find the sidebar account card to anchor the Owner Dashboard link." }
    $ownerRow = [Environment]::NewLine + @'
            if self.owner_access() {
                ui.add_space(8.0);
                self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");
            }
'@
    $footer = $footer.Insert($accountEnd.Index + $accountEnd.Length, $ownerRow)
    $rail = $rail.Substring(0, $bottomUpStart) + $footer
}
$gui = $gui.Substring(0, $railStart) + $rail + $gui.Substring($railEnd)

$oldSidebarShow = '.show(ctx, |ui| self.workspace_rail(ui, t, status.macros_disabled));'
$newSidebarShow = @'
.show(ctx, |ui| {
                egui::ScrollArea::vertical()
                    .id_salt("tempo-owner-sidebar-scroll")
                    .auto_shrink([false, false])
                    .show(ui, |ui| self.workspace_rail(ui, t, status.macros_disabled));
            });
'@
if ($gui.Contains($oldSidebarShow)) {
    $gui = $gui.Replace($oldSidebarShow, $newSidebarShow.Trim())
} elseif (!$gui.Contains('tempo-owner-sidebar-scroll')) {
    throw "Could not locate the left sidebar panel to make it scrollable."
}


Write-Utf8 $guiPath $gui

# The separate import patch inserts the picker before this branding stage, so apply the same filter there.
$importPath = Join-Path (Get-Location).Path "import-macro-files.ps1"
if (Test-Path -LiteralPath $importPath) {
    $importer = Read-Utf8 $importPath
    $importer = $importer.Replace('&["lore"]', '&["tempo", "lore", "zyroflow"]')
    Write-Utf8 $importPath $importer
}

# Keep bundled starter macros attributed to Tempo in the product UI, not as a fake verified creator.
$directoryPath = Join-Path $root "assets/directory.json"
if (Test-Path -LiteralPath $directoryPath) {
    $directory = Read-Utf8 $directoryPath | ConvertFrom-Json -AsHashtable
    foreach ($macro in $directory) {
        if ($macro.author -eq "ZyroFlow" -or $macro.author -eq "Lore") {
            $macro.author = "Tempo"
            $macro.verified = $false
        }
    }
    Write-Utf8 $directoryPath (ConvertTo-Json -InputObject @($directory) -Depth 50)
}

$langDir = Join-Path $root "assets/lang"
if (Test-Path -LiteralPath $langDir) {
    Get-ChildItem -LiteralPath $langDir -Filter "*.json" -File | ForEach-Object {
        $text = Read-Utf8 $_.FullName
        $text = $text.Replace("ZyroFlow", "Tempo").Replace("ZYROFLOW", "TEMPO").Replace(".zyroflow", ".tempo")
        Write-Utf8 $_.FullName $text
    }
}

$cargoPath = Join-Path $root "Cargo.toml"
if (Test-Path -LiteralPath $cargoPath) {
    $cargo = Read-Utf8 $cargoPath
    Write-Utf8 $cargoPath ($cargo.Replace("ZyroFlow", "Tempo"))
}

$projectReadmePath = Join-Path $root "README.md"
if (Test-Path -LiteralPath $projectReadmePath) {
    $projectReadme = Read-Utf8 $projectReadmePath
    Write-Utf8 $projectReadmePath ($projectReadme.Replace("ZyroFlow", "Tempo"))
}

$changelogPath = Join-Path $root "changelog.json"
if (Test-Path -LiteralPath $changelogPath) {
    $text = Read-Utf8 $changelogPath
    Write-Utf8 $changelogPath ($text.Replace("ZyroFlow", "Tempo").Replace("ZYROFLOW", "TEMPO"))
}

# No product name change is allowed to move the existing local data directory.
foreach ($path in @((Join-Path $src "gui.rs"), (Join-Path $src "instance.rs"), (Join-Path $src "filetype.rs"))) {
    $text = Read-Utf8 $path
    $text = $text.Replace('storage_dir("Tempo")', 'storage_dir("ZyroFlow")')
    Write-Utf8 $path $text
}


# Align the animation test with the intentional shared landing time used by the full-length T sound.
$oldLandingChecks = @'
            if style == IntroStyle::V1 {
                assert_eq!(intro.landing(), MOVE.1);
                assert_eq!(intro.origins(room), FROM.map(|side| vec2(side * TRAVEL, 0.0)));
                assert_eq!(intro.origins(room), other.origins(room));
            } else {
                assert!(intro.landing() < MOVE.1);
                assert_ne!(intro.origins(room), other.origins(room));
            }
'@
$newLandingChecks = @'
            assert_eq!(intro.landing(), MOVE.1, "Every intro style must land with the full Tempo intro sound.");
            if style == IntroStyle::V1 {
                assert_eq!(intro.origins(room), FROM.map(|side| vec2(side * TRAVEL, 0.0)));
                assert_eq!(intro.origins(room), other.origins(room));
            } else {
                assert_ne!(intro.origins(room), other.origins(room));
            }
'@
if ($widgets.Contains($oldLandingChecks)) {
    $widgets = $widgets.Replace($oldLandingChecks, $newLandingChecks)
} elseif (!$widgets.Contains('assert_eq!(intro.landing(), MOVE.1, "Every intro style must land with the full Tempo intro sound.");')) {
    throw "Could not update the stale intro timing test after synchronizing the T sound."
}
$widgets = $widgets.Replace(
    "fn v1_keeps_its_flight_and_remixes_land_earlier_without_rerolling()",
    "fn every_style_lands_with_the_full_intro_sound_without_rerolling()"
)
if (!$widgets.Contains("fn every_style_lands_with_the_full_intro_sound_without_rerolling()")) {
    throw "The updated intro timing test name is missing."
}
Write-Utf8 $widgetsPath $widgets

# Check each registered Linux macro extension independently. Ordering is not part of the file association contract.
$filetypePath = Join-Path $src "filetype.rs"
$filetype = Read-Utf8 $filetypePath
$mimeAssertionPattern = '(?ms)^(?<indent>[ \t]*)assert!\(\s*mime\.contains\(.*?\);\s*

$mimeAssertionRegex = [regex]::new($mimeAssertionPattern)
$mimeAssertionMatches = $mimeAssertionRegex.Matches($filetype)
$mimeAssertions = @'
        assert!(mime.contains("<glob pattern=\"*.tempo\"/>"), "Missing .tempo MIME glob.");
        assert!(mime.contains("<glob pattern=\"*.zyroflow\"/>"), "Missing .zyroflow compatibility MIME glob.");
        assert!(mime.contains("<glob pattern=\"*.lore\"/>"), "Missing .lore compatibility MIME glob.");
        assert!(mime.contains("type=\"application/x-zyroflow\""), "Missing Tempo macro MIME type.");
'@
if ($mimeAssertionMatches.Count -eq 1) {
    $filetype = $mimeAssertionRegex.Replace($filetype, $mimeAssertions.TrimEnd(), 1)
} elseif ($mimeAssertionMatches.Count -ne 0) {
    throw "Found an unexpected number of Linux MIME assertions; refusing to rewrite the wrong test."
} elseif (!$filetype.Contains('mime.contains("<glob pattern=\"*.tempo\"/>")') -or
          !$filetype.Contains('mime.contains("<glob pattern=\"*.zyroflow\"/>")') -or
          !$filetype.Contains('mime.contains("<glob pattern=\"*.lore\"/>")') -or
          !$filetype.Contains('mime.contains("type=\"application/x-zyroflow\"")')) {
    throw "The Linux MIME test is neither in the old nor the already-updated expected form."
}
$filetype = $filetype.Replace(
    'MimeType=application/x-lore;\n',
    'MimeType=application/x-zyroflow;\n'
).Replace(
    'MimeType=application/x-tempo;\n',
    'MimeType=application/x-zyroflow;\n'
)
Write-Utf8 $filetypePath $filetype

Write-Host "Applied Tempo branding, T logo, neutral macro import, and legacy macro-file compatibility."
