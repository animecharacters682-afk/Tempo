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
    if (!(Test-Path -LiteralPath $path)) { throw "Required ZyroFlow source file is missing: $path" }
}

$gui = [IO.File]::ReadAllText($guiPath)

# Your Macros must read the real held-input state, not the empty preview used by the editor.
$libraryStart = $gui.IndexOf("    fn library(&mut self, ui: &mut Ui, paused: bool) {")
if ($libraryStart -lt 0) { throw "Could not locate the Your Macros page." }
$libraryEnd = $gui.IndexOf("    fn take_recording(", $libraryStart)
if ($libraryEnd -lt 0) { throw "Could not locate the end of the Your Macros page." }
$library = $gui.Substring($libraryStart, $libraryEnd - $libraryStart)

$librarySignature = "    fn library(&mut self, ui: &mut Ui, paused: bool) {"
if (!$library.Contains("let live_inputs = self.engine.held_inputs();")) {
    $monitorLines = @(
        $librarySignature
        "        // Keep the keyboard monitor responsive while another app has focus."
        "        ui.ctx().request_repaint_after(Duration::from_millis(16));"
        "        let live_inputs = self.engine.held_inputs();"
    )
    $monitor = $monitorLines -join $nl
    $library = $library.Replace($librarySignature, $monitor)
}

$oldBoardCalls = "detected_mouse_side_buttons, &[], true)"
$newBoardCalls = "detected_mouse_side_buttons, &live_inputs, true)"
$oldCount = [regex]::Matches($library, [regex]::Escape($oldBoardCalls)).Count
$newCount = [regex]::Matches($library, [regex]::Escape($newBoardCalls)).Count
if ($oldCount -eq 2 -and $newCount -eq 0) {
    $library = $library.Replace($oldBoardCalls, $newBoardCalls)
} elseif ($oldCount -ne 0 -or $newCount -ne 2) {
    throw "Your Macros keyboard preview did not match the expected two call sites."
}
if (!$library.Contains("request_repaint_after(Duration::from_millis(16))") -or !$library.Contains("let live_inputs = self.engine.held_inputs();")) {
    throw "Your Macros live-input polling was not applied."
}
$gui = $gui.Substring(0, $libraryStart) + $library + $gui.Substring($libraryEnd)

# Track the entry cue once per page transition so it fires at the actual Z-piece impact,
# rather than at the beginning of the animation or on every repaint.
if (!$gui.Contains("opening_sound_played: bool")) {
    $fieldMarker = "    opening_since: Option<f64>,"
    if (!$gui.Contains($fieldMarker)) { throw "Could not locate the page-opening state fields." }
    $gui = $gui.Replace($fieldMarker, $fieldMarker + $nl + "    opening_sound_played: bool,")
}
if (!$gui.Contains("opening_sound_played: false,")) {
    $initMarker = "            opening_since: (!intro).then_some(0.0),"
    if (!$gui.Contains($initMarker)) { throw "Could not locate the app initialization state." }
    $gui = $gui.Replace($initMarker, $initMarker + $nl + "            opening_sound_played: false,")
}
if (!$gui.Contains("intro_sound_played: bool")) {
    $fieldMarker = "    intro: bool,"
    if (!$gui.Contains($fieldMarker)) { throw "Could not locate the first-launch intro state field." }
    $gui = $gui.Replace($fieldMarker, $fieldMarker + $nl + "    intro_sound_played: bool,")
}
if (!$gui.Contains("intro_sound_played: false,")) {
    $initMarker = "            intro,"
    if (!$gui.Contains($initMarker)) { throw "Could not locate first-launch intro initialization." }
    $gui = $gui.Replace($initMarker, $initMarker + $nl + "            intro_sound_played: false,")
}

$openPattern = '(?s)            if self\.shot\.is_none\(\) \{\r?\n                if self\.ready\(\) && page\.loading_label\(\)\.is_some\(\) && !calm\(\) \{\r?\n                    sound::zyro_entry\(\);\r?\n                \} else \{\r?\n                    sound::navigate\(\);\r?\n                \}\r?\n            \}'
$openCount = [regex]::Matches($gui, $openPattern).Count
if ($openCount -eq 1) {
    $openReplacement = @(
        "            let branded_entry = self.ready() && page.loading_label().is_some() && !calm();"
        "            if self.shot.is_none() && !branded_entry {"
        "                sound::navigate();"
        "            }"
        "            self.opening_sound_played = self.shot.is_some() || !branded_entry;"
    ) -join $nl
    $openRegex = [regex]::new($openPattern)
    $gui = $openRegex.Replace($gui, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $openReplacement }, 1)
} elseif ($openCount -ne 0 -or !$gui.Contains("self.opening_sound_played = self.shot.is_some() || !branded_entry;")) {
    throw "The Z-entry cue in App::open did not match the expected source."
}

$introMarker = "        let into = (now - self.opening_since?).max(0.0) as f32;"
if (!$gui.Contains("self.intro_style.impact_time()")) {
    if (!$gui.Contains($introMarker)) { throw "Could not locate the page-entry animation clock." }
    $impactLines = @(
        $introMarker
        "        if !self.opening_sound_played && self.ready() && !calm() && into >= self.intro_style.impact_time() {"
        "            sound::zyro_impact();"
        "            self.opening_sound_played = true;"
        "        }"
    )
    $gui = $gui.Replace($introMarker, ($impactLines -join $nl))
}
if (!$gui.Contains("sound::zyro_impact();")) { throw "Z-impact sound was not connected to the page animation." }
if (!$gui.Contains("self.intro_sound_played = true;")) {
    $introSignature = "    fn intro(&mut self, ctx: &egui::Context, t: f32) {"
    if (!$gui.Contains($introSignature)) { throw "Could not locate the first-launch logo intro." }
    $introCue = @(
        $introSignature
        "        if !self.intro_sound_played && !calm() && t >= self.intro_style.impact_time() {"
        "            sound::zyro_impact();"
        "            self.intro_sound_played = true;"
        "        }"
    ) -join $nl
    $gui = $gui.Replace($introSignature, $introCue)
}
[IO.File]::WriteAllText($guiPath, $gui, $utf8)

# Expose the precise join moment from the same randomly chosen animation choreography.
$widgets = [IO.File]::ReadAllText($widgetsPath)
if (!$widgets.Contains("pub fn impact_time(self) -> f32")) {
    $flightMarker = "    // Compress only the flight. The crack keyframes and wordmark still play at their original speed."
    if (!$widgets.Contains($flightMarker)) { throw "Could not locate the logo animation timing methods." }
    $timingMethod = @(
        "    /// Time after this intro starts when the four Z pieces meet."
        "    pub fn impact_time(self) -> f32 {"
        "        self.landing()"
        "    }"
        ""
        $flightMarker
    ) -join $nl
    $widgets = $widgets.Replace($flightMarker, $timingMethod)
}
$impactTestPattern = '(?m)^    #\[test\]\r?\n    fn the_intro_picker_can_choose_any_style_except_the_last_one\(\) \{'
if (!$widgets.Contains("the_impact_cue_matches_the_z_pieces_joining")) {
    $impactTestRegex = [regex]::new($impactTestPattern)
    if ($impactTestRegex.Matches($widgets).Count -ne 1) { throw "Could not locate the animation unit-test insertion point." }
    $impactTest = @(
        "    #[test]"
        "    fn the_impact_cue_matches_the_z_pieces_joining() {"
        "        for style in IntroStyle::ALL {"
        "            let intro = LogoIntro { style, seed: 41 };"
        "            assert_eq!(intro.impact_time(), intro.landing());"
        "        }"
        "    }"
        ""
    ) -join $nl
    $widgets = $impactTestRegex.Replace($widgets, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $impactTest + $match.Value }, 1)
}
if (!$widgets.Contains("self.landing()")) { throw "Z-impact animation timing is incomplete." }
[IO.File]::WriteAllText($widgetsPath, $widgets, $utf8)

# Add an original, locally synthesized impact/crack sound. No downloaded sound asset or
# extra runtime dependency is needed, and the user's UI sound setting still controls it.
$sound = [IO.File]::ReadAllText($soundPath)
if (!$sound.Contains("pub fn zyro_impact()")) {
    $soundMarker = "/// A two-note confirmation."
    if (!$sound.Contains($soundMarker)) { throw "Could not locate the sound-effect insertion point." }
    $soundLines = @(
        "/// A short low impact with a bright digital crack, used when the Z pieces meet."
        "pub fn zyro_impact() {"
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
if (!$sound.Contains("rodio::buffer::SamplesBuffer::new(1, RATE, samples)")) {
    throw "The synthesized Z-impact sound was not fully applied."
}
[IO.File]::WriteAllText($soundPath, $sound, $utf8)

Write-Host "Your Macros now lights up with real held keyboard/mouse input."
Write-Host "The Z-impact sound is synchronized to the animation's break keyframe."
