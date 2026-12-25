[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$guiPath = Join-Path $root "src/gui.rs"
$soundPath = Join-Path $root "src/sound.rs"
$widgetsPath = Join-Path $root "src/widgets.rs"
$utf8 = [Text.UTF8Encoding]::new($false)
$nl = [Environment]::NewLine

foreach ($path in @($guiPath, $soundPath, $widgetsPath)) {
    if (!(Test-Path -LiteralPath $path)) { throw "Required source file is missing: $path" }
}

$gui = [IO.File]::ReadAllText($guiPath)
$sound = [IO.File]::ReadAllText($soundPath)

# Remove only the new five-note page-entry melody. Keep the existing navigation sound
# and restore the requested short punch/impact cue at the logo's actual landing frame.
$entryCallPattern = '(?s)if self\.shot\.is_none\(\)\s*\{\s*if self\.ready\(\)\s*&&\s*page\.loading_label\(\)\.is_some\(\)\s*&&\s*!calm\(\)\s*\{\s*sound::zyro_entry\(\);\s*\}\s*else\s*\{\s*sound::navigate\(\);\s*\}\s*\}'
$entryCallCount = [regex]::Matches($gui, $entryCallPattern).Count
if ($entryCallCount -eq 1) {
    $replacement = @(
        "            let branded_entry = self.ready() && page.loading_label().is_some() && !calm();"
        "            if self.shot.is_none() && !branded_entry {"
        "                sound::navigate();"
        "            }"
        "            self.opening_sound_played = self.shot.is_some() || !branded_entry;"
    ) -join $nl
    $gui = [regex]::Replace($gui, $entryCallPattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $replacement }, 1)
} elseif ($entryCallCount -ne 0 -or !$gui.Contains("self.opening_sound_played = self.shot.is_some() || !branded_entry;")) {
    throw "Could not safely restore the original page-open behavior."
}

# Remove only the newly-added five-note entry function; the impact/punch function is kept below.
$entryFunctionPattern = '(?ms)^///[^\r\n]*signature Z-entry cue[^\r\n]*\r?\n^pub fn zyro_entry\(\) \{\r?\n.*?^\}\r?\n?'
$entryFunctionCount = [regex]::Matches($sound, $entryFunctionPattern).Count
if ($entryFunctionCount -eq 1) {
    $sound = [regex]::Replace($sound, $entryFunctionPattern, '', 1)
} elseif ($entryFunctionCount -gt 1) {
    throw "Found multiple new entry-sound functions; refusing to edit ambiguous audio code."
} elseif ($sound.Contains("pub fn zyro_entry()")) {
    throw "Found an unexpected entry-sound function shape."
}

# Add one-shot state so the punch cue fires once, exactly when the logo pieces land.
if (!$gui.Contains("opening_sound_played: bool")) {
    $field = "    opening_since: Option<f64>,"
    if (!$gui.Contains($field)) { throw "Could not locate page-opening state." }
    $gui = $gui.Replace($field, $field + $nl + "    opening_sound_played: bool,")
}
if (!$gui.Contains("opening_sound_played: false,")) {
    $init = "            opening_since: (!intro).then_some(0.0),"
    if (!$gui.Contains($init)) { throw "Could not locate page-opening initialization." }
    $gui = $gui.Replace($init, $init + $nl + "            opening_sound_played: false,")
}
if (!$gui.Contains("intro_sound_played: bool")) {
    $field = "    intro: bool,"
    if (!$gui.Contains($field)) { throw "Could not locate first-launch intro state." }
    $gui = $gui.Replace($field, $field + $nl + "    intro_sound_played: bool,")
}
if (!$gui.Contains("intro_sound_played: false,")) {
    $init = "            intro,"
    if (!$gui.Contains($init)) { throw "Could not locate first-launch intro initialization." }
    $gui = $gui.Replace($init, $init + $nl + "            intro_sound_played: false,")
}

$introMarker = "        let into = (now - self.opening_since?).max(0.0) as f32;"
if (!$gui.Contains("self.intro_style.impact_time()")) {
    if (!$gui.Contains($introMarker)) { throw "Could not locate the logo animation clock." }
    $impactLines = @(
        $introMarker
        "        if !self.opening_sound_played && self.ready() && !calm() && into >= self.intro_style.impact_time() {"
        "            sound::tempo_impact();"
        "            self.opening_sound_played = true;"
        "        }"
    )
    $gui = $gui.Replace($introMarker, ($impactLines -join $nl))
}
if (!$gui.Contains("sound::tempo_impact();")) { throw "The page-entry punch cue was not connected." }

$introSignature = "    fn intro(&mut self, ctx: &egui::Context, t: f32) {"
if (!$gui.Contains("self.intro_sound_played = true;")) {
    if (!$gui.Contains($introSignature)) { throw "Could not locate first-launch logo animation." }
    $introCue = @(
        $introSignature
        "        if !self.intro_sound_played && !calm() && t >= self.intro_style.impact_time() {"
        "            sound::tempo_impact();"
        "            self.intro_sound_played = true;"
        "        }"
    ) -join $nl
    $gui = $gui.Replace($introSignature, $introCue)
}

# Preserve the selected animation's real landing time; do not stretch it for the rejected entry tune.
$widgets = [IO.File]::ReadAllText($widgetsPath)
if (!$widgets.Contains("pub fn impact_time(self) -> f32")) {
    $flightMarker = "    // Compress only the flight. The crack keyframes and wordmark still play at their original speed."
    if (!$widgets.Contains($flightMarker)) { throw "Could not locate the logo animation timing methods." }
    $method = @(
        "    /// Exact time when the four logo pieces meet."
        "    pub fn impact_time(self) -> f32 {"
        "        self.landing()"
        "    }"
        ""
        $flightMarker
    ) -join $nl
    $widgets = $widgets.Replace($flightMarker, $method)
}
if (!$widgets.Contains("self.landing()")) { throw "The punch cue is not synchronized with the logo landing." }

# Keep the requested short punch SFX; do not add any new page-entry melody.
if (!$sound.Contains("pub fn tempo_impact()")) {
    $soundMarker = "/// A two-note confirmation."
    if (!$sound.Contains($soundMarker)) { throw "Could not locate the impact-sound insertion point." }
    $soundLines = @(
        "/// Short low punch with a bright crack, synchronized to the logo landing."
        "pub fn tempo_impact() {"
        "    if !ENABLED.load(Ordering::Relaxed) { return; }"
        "    let master = f32::from_bits(MASTER.load(Ordering::Relaxed));"
        "    let ui = f32::from_bits(UI.load(Ordering::Relaxed));"
        "    let gain = (master * ui * 0.55).clamp(0.0, 0.40);"
        "    if gain <= 0.001 { return; }"
        "    std::thread::spawn(move || {"
        "        let Ok((_stream, handle)) = OutputStream::try_default() else { return };"
        "        let Ok(sink) = Sink::try_new(&handle) else { return };"
        "        const RATE: u32 = 44_100;"
        "        let frames = (RATE as f32 * 0.24) as usize;"
        "        let samples = (0..frames).map(|index| {"
        "            let t = index as f32 / RATE as f32;"
        "            let body = (-t * 17.0).exp();"
        "            let snap = (-t * 62.0).exp();"
        "            let low = (std::f32::consts::TAU * (104.0 * t - 19.0 * t * t)).sin() * 0.62 * body;"
        "            let crack = (std::f32::consts::TAU * 1_620.0 * t).sin() * 0.24 * snap"
        "                + (std::f32::consts::TAU * 2_380.0 * t).sin() * 0.13 * snap;"
        "            let tail = (std::f32::consts::TAU * (540.0 * t + 95.0 * t * t)).sin() * 0.12 * (-t * 9.0).exp();"
        "            let mut bits = (index as u32).wrapping_mul(747_796_405).wrapping_add(2_891_336_453);"
        "            bits = ((bits >> ((bits >> 28) + 4)) ^ bits).wrapping_mul(277_803_737);"
        "            bits = (bits >> 22) ^ bits;"
        "            let noise = (bits as f32 / u32::MAX as f32 * 2.0 - 1.0) * 0.10 * snap;"
        "            ((low + crack + tail + noise) * gain).clamp(-0.95, 0.95)"
        "        }).collect::<Vec<f32>>();"
        "        sink.append(rodio::buffer::SamplesBuffer::new(1, RATE, samples));"
        "        sink.sleep_until_end();"
        "    });"
        "}"
        ""
        $soundMarker
    )
    $sound = $sound.Replace($soundMarker, ($soundLines -join $nl))
}

if ($gui.Contains("sound::zyro_entry()") -or $sound.Contains("pub fn zyro_entry()") -or
    !$gui.Contains("sound::tempo_impact();") -or !$sound.Contains("pub fn tempo_impact()")) {
    throw "Sound restoration check failed: the punch must remain and the new entry melody must be absent."
}

[IO.File]::WriteAllText($guiPath, $gui, $utf8)
[IO.File]::WriteAllText($soundPath, $sound, $utf8)
[IO.File]::WriteAllText($widgetsPath, $widgets, $utf8)
Write-Host "Preserved the original page navigation and restored the punch SFX; the new entry melody is removed."
