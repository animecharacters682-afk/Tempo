[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $ProjectPath).Path
$guiPath = Join-Path $projectRoot "src/gui.rs"
$enginePath = Join-Path $projectRoot "src/engine.rs"
$macrosPath = Join-Path $projectRoot "src/macros.rs"
if (!(Test-Path -LiteralPath $guiPath)) { throw "Could not find ZyroFlow GUI source: $guiPath" }
if (!(Test-Path -LiteralPath $enginePath)) { throw "Could not find ZyroFlow engine source: $enginePath" }
if (!(Test-Path -LiteralPath $macrosPath)) { throw "Could not find ZyroFlow macro source: $macrosPath" }

$utf8 = [Text.UTF8Encoding]::new($false)
$nl = [Environment]::NewLine
$gui = [IO.File]::ReadAllText($guiPath)

# Make the import options and Discovery download action unambiguous.
$oldMacroImportButton = 'import_macro = button(ui, None, "Import Macro", Kind::Quiet).clicked();'
$newMacroImportButton = 'import_macro = button(ui, None, "Import Macro", Kind::Quiet).clicked();'
if ($gui.Contains($oldMacroImportButton)) { $gui = $gui.Replace($oldMacroImportButton, $newMacroImportButton) }
elseif (!$gui.Contains($newMacroImportButton)) { throw "Could not rename the macro import button." }

$tileStart = $gui.IndexOf("fn tile(ui: &mut Ui,")
$tileEnd = $gui.IndexOf("/// A name in the overlay's list of facts.", $tileStart)
if ($tileStart -lt 0 -or $tileEnd -le $tileStart) { throw "Could not isolate the Discovery macro card." }
$tile = $gui.Substring($tileStart, $tileEnd - $tileStart)

# Widen the post-overlay card action to fit the full Download label and icon.
$oldActionWidth = 'let action_width = inner.width().min(76.0).max(56.0);'
$newActionWidth = 'let action_width = inner.width().min(112.0).max(0.0);'
if ($tile.Contains($oldActionWidth)) { $tile = $tile.Replace($oldActionWidth, $newActionWidth) }
elseif (!$tile.Contains($newActionWidth)) { throw "Could not widen the Discovery Download action." }

$oldDownloadThreshold = 'if stats_width >= 46.0 {'
$newDownloadThreshold = 'if stats_width >= 56.0 {'
if ($tile.Contains($oldDownloadThreshold)) { $tile = $tile.Replace($oldDownloadThreshold, $newDownloadThreshold) }
elseif (!$tile.Contains($newDownloadThreshold)) { throw "Could not reserve space for the Discovery download counter." }

$oldLikeThreshold = 'if stats_width >= 101.0 {'
$newLikeThreshold = 'if stats_width >= 109.0 {'
if ($tile.Contains($oldLikeThreshold)) { $tile = $tile.Replace($oldLikeThreshold, $newLikeThreshold) }
elseif (!$tile.Contains($newLikeThreshold)) { throw "Could not reserve space for the Discovery like counter." }

$oldAddButton = 'tr!("Add"), Kind::Primary'
$newAddButton = '"Download", Kind::Primary'
if ($tile.Contains($oldAddButton)) { $tile = $tile.Replace($oldAddButton, $newAddButton) }
elseif (!$tile.Contains($newAddButton)) { throw "Could not rename the Discovery card action to Download." }

$addedLabels = ([regex]::Matches($tile, [regex]::Escape('tr!("Added")'))).Count
if ($addedLabels -gt 0) {
    $tile = $tile.Replace('tr!("Added")', '"Downloaded"')
} elseif (!$tile.Contains('"Downloaded"')) {
    throw "Could not label a saved Discovery macro as Downloaded."
}
$gui = $gui.Substring(0, $tileStart) + $tile + $gui.Substring($tileEnd)
if (!$tile.Contains($newActionWidth) -or !$tile.Contains($newDownloadThreshold) -or !$tile.Contains($newLikeThreshold)) {
    throw "Discovery card action sizing or counter spacing was not applied."
}

# Keep the detail-panel action concise; the longer label is clipped on narrow cards.
$newDetailLine = 'add = button(ui, Some(Icon::Download), "Download", Kind::Primary).clicked();'
$overlayStart = $gui.IndexOf("    fn overlay(")
$overlayEnd = $gui.IndexOf("    fn ", $overlayStart + 10)
if ($overlayStart -lt 0) { throw "Could not locate the Discovery detail overlay." }
if ($overlayEnd -lt 0) { $overlayEnd = $gui.Length }
$overlay = $gui.Substring($overlayStart, $overlayEnd - $overlayStart)

# Normalize the detail action's label only within the Discovery overlay, leaving Macro Studio labels untouched.
$overlay = $overlay.Replace('tr!("Add to my macros")', '"Download"')
$overlay = $overlay.Replace('"Download to Your Macros"', '"Download"')
$detailButtonPattern = '(?m)^[ \t]*add\s*=\s*button\(ui,\s*Some\(Icon::[A-Za-z0-9_]+\),\s*"Download",\s*Kind::Primary\)\.clicked\(\);'
$detailButtonMatches = [regex]::Matches($overlay, $detailButtonPattern)
if ($detailButtonMatches.Count -eq 1) {
    $overlay = [regex]::Replace(
        $overlay,
        $detailButtonPattern,
        '                    add = button(ui, Some(Icon::Download), "Download", Kind::Primary).clicked();',
        1
    )
} elseif ($detailButtonMatches.Count -ne 0 -or !$overlay.Contains($newDetailLine)) {
    throw "Could not safely shorten the Discovery detail Download action."
}
$gui = $gui.Substring(0, $overlayStart) + $overlay + $gui.Substring($overlayEnd)

$oldLikeLabel = '                    let like_label = if m.liked_by_me { format!("♥ Unlike ({})", short(m.likes)) } else { format!("♡ Like ({})", short(m.likes)) };'
$newLikeLabel = '                    let like_label = if m.liked_by_me { "♥ Liked" } else { "♡ Like" };'
if ($gui.Contains($oldLikeLabel)) { $gui = $gui.Replace($oldLikeLabel, $newLikeLabel) }
elseif (!$gui.Contains($newLikeLabel)) { throw "Could not shorten the Discovery like action." }

$likeCountPattern = '(?m)^[ \t]*if m\.id\.is_some\(\) \{\r?\n[ \t]*fact\(ui, tr!\("Downloads"\)\);\r?\n[ \t]*ui\.label\(m\.downloads\.to_string\(\)\);\r?\n[ \t]*ui\.end_row\(\);\r?\n[ \t]*\}'
$likeCountMatches = [regex]::Matches($gui, $likeCountPattern)
$likeCountReplacement = @(
    '                if m.id.is_some() {'
    '                    fact(ui, tr!("Downloads"));'
    '                    ui.label(m.downloads.to_string());'
    '                    ui.end_row();'
    '                    fact(ui, tr!("Likes"));'
    '                    ui.label(m.likes.to_string());'
    '                    ui.end_row();'
    '                }'
) -join $nl
if ($likeCountMatches.Count -eq 1) {
    $gui = [regex]::Replace(
        $gui,
        $likeCountPattern,
        [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $likeCountReplacement },
        1
    )
} elseif ($likeCountMatches.Count -ne 0 -or !$gui.Contains('fact(ui, tr!("Likes"));')) {
    throw "Could not safely separate the Discovery like count from its button label."
}

$detailRepaintPattern = '(?m)^[ \t]*paint_steps\(ui, well\.shrink2\(vec2\(18\.0, 16\.0\)\), &steps, \(!calm\(\)\)\.then_some\(\(now - since\) as f32\), 1\.0, m\.mode != Mode::Press\);\r?\n[ \t]*ui\.ctx\(\)\.request_repaint\(\);\r?\n[ \t]*ui\.add_space\(16\.0\);'
$detailRepaintMatches = [regex]::Matches($gui, $detailRepaintPattern)
$detailRepaintReplacement = @(
    '            paint_steps(ui, well.shrink2(vec2(18.0, 16.0)), &steps, (!calm()).then_some((now - since) as f32), 1.0, m.mode != Mode::Press);'
    '            if !calm() {'
    '                ui.ctx().request_repaint();'
    '            }'
    '            ui.add_space(16.0);'
) -join $nl
if ($detailRepaintMatches.Count -eq 1) {
    $gui = [regex]::Replace(
        $gui,
        $detailRepaintPattern,
        [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $detailRepaintReplacement },
        1
    )
} elseif ($detailRepaintMatches.Count -ne 0 -or !$gui.Contains('if !calm() {')) {
    throw "Could not safely avoid unnecessary repainting for a static macro preview."
}

# The Smart Macros explanation must span the whole detail panel, not the narrow
# first column of the two-column facts grid. Keep the key rows in a separate grid.
$overlayStart = $gui.IndexOf("    fn overlay(")
$overlayEnd = $gui.IndexOf("    fn ", $overlayStart + 10)
if ($overlayStart -lt 0) { throw "Could not locate the Discovery detail overlay for the full-width note fix." }
if ($overlayEnd -lt 0) { $overlayEnd = $gui.Length }
$detailOverlay = $gui.Substring($overlayStart, $overlayEnd - $overlayStart)

$factsGridStart = $detailOverlay.IndexOf('            egui::Grid::new("detail facts")')
$actionsBuildStart = $detailOverlay.IndexOf("                // Each key bind it uses, and the key it is on for this player.")
$keyRowsStart = $detailOverlay.IndexOf("                for (n, action) in actions.iter().enumerate() {", $actionsBuildStart)
$gridCloseText = "            });"
$factsGridClose = $detailOverlay.IndexOf($gridCloseText, $keyRowsStart)
if ($factsGridStart -lt 0 -or $actionsBuildStart -lt 0 -or $keyRowsStart -lt 0 -or $factsGridClose -lt 0 -or
    $actionsBuildStart -le $factsGridStart -or $keyRowsStart -le $actionsBuildStart) {
    throw "Could not safely split the Discovery facts and key rows into full-width layout sections."
}
$actionsBuild = @(
    '            // Each key bind it uses, and the key it is on for this player.'
    '            let mut actions: Vec<&str> = Vec::new();'
    '            for step in &m.steps {'
    '                if let Step::Tap(k) | Step::Down(k) | Step::Up(k) = step'
    "                    && let Some(action) = k.strip_prefix('@')"
    '                    && !actions.contains(&action)'
    '                {'
    '                    actions.push(action);'
    '                }'
    '            }'
) -join $nl
$factsGrid = $detailOverlay.Substring($factsGridStart, $actionsBuildStart - $factsGridStart).TrimEnd()
$keyRows = $detailOverlay.Substring($keyRowsStart, $factsGridClose - $keyRowsStart).TrimEnd()
$keyRows = ($keyRows -split "`r?`n" | ForEach-Object { "    " + $_ }) -join $nl
$factsGridSuffix = $detailOverlay.Substring($factsGridClose + $gridCloseText.Length)
$rebuiltDetail = @(
    $actionsBuild
    $factsGrid
    $gridCloseText
    ''
    '            if !actions.is_empty() && real.is_ok() {'
    '                note(ui, Icon::Check, "Smart Macros matched this macro''s action tags to your imported Rivals keybinds.", Color32::from_rgb(93, 204, 154));'
    '                ui.add_space(6.0);'
    '            }'
    ''
    '            if !actions.is_empty() {'
    '                egui::Grid::new("detail keys").num_columns(2).spacing([22.0, 10.0]).show(ui, |ui| {'
    $keyRows
    '                });'
    '            }'
) -join $nl
$detailOverlay = $detailOverlay.Substring(0, $factsGridStart) + $rebuiltDetail + $factsGridSuffix
$gui = $gui.Substring(0, $overlayStart) + $detailOverlay + $gui.Substring($overlayEnd)

# Guard the regression: the wrapped explanation must sit after the facts grid
# and before the separate key grid, never inside a constrained Grid cell.
$overlayStart = $gui.IndexOf("    fn overlay(")
$overlayEnd = $gui.IndexOf("    fn ", $overlayStart + 10)
if ($overlayEnd -lt 0) { $overlayEnd = $gui.Length }
$detailOverlay = $gui.Substring($overlayStart, $overlayEnd - $overlayStart)
$factsGridStart = $detailOverlay.IndexOf('egui::Grid::new("detail facts")')
$factsGridClose = $detailOverlay.IndexOf($gridCloseText, $factsGridStart)
$smartNote = $detailOverlay.IndexOf('note(ui, Icon::Check, "Smart Macros matched this macro''s action tags')
$keyGrid = $detailOverlay.IndexOf('egui::Grid::new("detail keys")')
if ($factsGridStart -lt 0 -or $factsGridClose -lt 0 -or $smartNote -le ($factsGridClose + $gridCloseText.Length) -or
    $keyGrid -le $smartNote -or !$detailOverlay.Contains("for (n, action) in actions.iter().enumerate()")) {
    throw "The Smart Macros explanation is not in a verified full-width position outside the facts grid."
}

# The add handler already writes the downloaded macro into the local library with sync().
# Keep that save behavior and the server download counter; only make the actions clearer.
if (!$gui.Contains($newMacroImportButton) -or
    !$gui.Contains($newAddButton) -or
    !$gui.Contains($newDetailLine) -or
    !$gui.Contains($newLikeLabel) -or
    !$gui.Contains('fact(ui, tr!("Likes"));') -or
    !$gui.Contains('"Downloaded"') -or
    !$gui.Contains("self.saved.macros.push(Macro { enabled: snap, trigger: String::new(), avatar, ..m.unlisted() });") -or
    !$gui.Contains("self.sync();")) {
    throw "Discovery downloading or the local-save behavior is missing."
}

# Stop repainting the entire app solely to keep the decorative background logo drifting.
# Active intros/transitions and widgets still request frames while their animations are running.
$oldDrift = '(?m)^[ \t]*let dt = if calm\(\) \{ 0\.0 \} else \{ ctx\.input\(\|i\| i\.unstable_dt\) \};\r?\n[ \t]*background\.add\(monogram\(ctx, ctx\.screen_rect\(\), self\.drift\.advance\(dt\)\)\);'
$newDrift = '            background.add(monogram(ctx, ctx.screen_rect(), self.drift.advance(0.0)));'
$driftCount = [regex]::Matches($gui, $oldDrift).Count
if ($driftCount -eq 1) {
    $gui = [regex]::Replace($gui, $oldDrift, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $newDrift }, 1)
} elseif ($driftCount -ne 0 -or !$gui.Contains($newDrift)) {
    throw "Could not safely freeze the idle background drift."
}

# Replace the old constant 33 ms/100 ms full-window repaint with event-driven idle rendering.
$oldSchedule = '(?s)        if self\.intro \|\| self\.shot\.is_some\(\) \{\r?\n            ctx\.request_repaint\(\);\r?\n        \} else if !ctx\.input\(\|i\| i\.viewport\(\)\.minimized\.unwrap_or\(false\)\) \{\r?\n            // The mark''s gradient keeps drifting for as long as the mark can be seen\..*?ctx\.request_repaint_after\(Duration::from_millis\(if ctx\.input\(\|i\| i\.focused\) \{ 33 \} else \{ 100 \}\)\);\r?\n        \}'
$newSchedule = @'
        if self.intro || self.shot.is_some() {
            ctx.request_repaint();
        } else if self.page == Page::Market
            && self.saved.login.is_some()
            && !self.fetching
            && !ctx.input(|i| i.viewport().minimized.unwrap_or(false))
        {
            let until_refresh = Duration::from_secs(20).saturating_sub(self.last_market_refresh.elapsed());
            ctx.request_repaint_after(until_refresh.max(Duration::from_millis(100)));
        }
'@
$matches = [regex]::Matches($gui, $oldSchedule)
if ($matches.Count -eq 1) {
    $gui = [regex]::Replace($gui, $oldSchedule, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $newSchedule }, 1)
} elseif ($matches.Count -ne 0 -or !$gui.Contains("let until_refresh = Duration::from_secs(20).saturating_sub(self.last_market_refresh.elapsed());")) {
    throw "Could not safely replace ZyroFlow's continuous idle redraw timer."
}

if ($gui.Contains("request_repaint_after(Duration::from_millis(if ctx.input(|i| i.focused) { 33 } else { 100 }))")) {
    throw "The continuous 30 FPS/10 FPS idle redraw is still present."
}
if (!$gui.Contains("self.drift.advance(0.0)") -or !$gui.Contains("until_refresh.max(Duration::from_millis(100))")) {
    throw "The low-CPU idle drawing changes were not fully applied."
}

$engine = [IO.File]::ReadAllText($enginePath)
$visualizerTick = "const VISUALIZER_TICK: Duration = Duration::from_millis(33);"
$idleTick = "const IDLE_TICK: Duration = Duration::from_millis(16);"
$tickLine = "const TICK: Duration = Duration::from_millis(2);"

if (!$engine.Contains($visualizerTick)) {
    if (([regex]::Matches($engine, [regex]::Escape($tickLine))).Count -ne 1) {
        throw "Could not locate the original 2 ms macro tick."
    }
    $engine = $engine.Replace($tickLine, $tickLine + $nl + $visualizerTick)
}
if (!$engine.Contains($idleTick)) {
    if (!$engine.Contains($visualizerTick)) { throw "Could not safely add the idle tick." }
    $engine = $engine.Replace($visualizerTick, $visualizerTick + $nl + $idleTick)
}

# Install the visualizer clock before using it to schedule the idle engine loop.
$watchLoop = "    while !shared.quit.load(Relaxed) {"
$visualizerClock = "    let mut last_visualizer = Instant::now() - VISUALIZER_TICK;"
if (!$engine.Contains($visualizerClock)) {
    if (([regex]::Matches($engine, [regex]::Escape($watchLoop))).Count -ne 1) {
        throw "Could not locate the engine watch loop for visualizer throttling."
    }
    $engine = $engine.Replace($watchLoop, $visualizerClock + $nl + $watchLoop)
}

# The live keyboard board only needs 30 Hz. Keep the independent macro trigger loop at 2 ms when active.
$oldSnapshot = '(?m)^[ \t]*// Keep the visualizer current even while no macro is recording or running\. The reader excludes\r?\n^[ \t]*// ZyroFlow-generated key events on Windows, so only physical user input lights the studio\.\r?\n^[ \t]*reader\.refresh\(\);\r?\n^[ \t]*let held: Vec<Input> = Input::every\(\)\.filter\(\|input\| reader\.is_down\(\*input\)\)\.collect\(\);\r?\n^[ \t]*\*shared\.held_inputs\.lock\(\)\.unwrap\(\) = held;'
$newSnapshot = @(
    "        // The live keyboard board needs 30 Hz; macro trigger checks keep their original 2 ms cadence."
    "        if last_visualizer.elapsed() >= VISUALIZER_TICK {"
    "            reader.refresh();"
    "            let held: Vec<Input> = Input::every().filter(|input| reader.is_down(*input)).collect();"
    "            *shared.held_inputs.lock().unwrap() = held;"
    "            last_visualizer = Instant::now();"
    "        }"
) -join $nl
$snapshotMatches = [regex]::Matches($engine, $oldSnapshot).Count
if ($snapshotMatches -eq 1) {
    $engine = [regex]::Replace($engine, $oldSnapshot, [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $newSnapshot }, 1)
} elseif ($snapshotMatches -ne 0 -or !$engine.Contains("if last_visualizer.elapsed() >= VISUALIZER_TICK")) {
    throw "Could not safely throttle the 2 ms visualizer input scan."
}

# The watch loop still needs 2 ms while triggers can fire or while recording/capturing.
# When no macro can run, it can sleep 16 ms instead of waking 500 times a second.
$watchStart = $engine.IndexOf("fn watch(")
$watchEnd = $engine.IndexOf("fn send(", $watchStart)
if ($watchStart -lt 0 -or $watchEnd -le $watchStart) { throw "Could not isolate the macro watch loop." }
$watch = $engine.Substring($watchStart, $watchEnd - $watchStart)

$idleFlag = "    let mut idle = true;"
if (!$watch.Contains($idleFlag)) {
    if (!$watch.Contains($visualizerClock)) { throw "The engine visualizer clock is missing from the watch loop." }
    $watch = $watch.Replace($visualizerClock, $visualizerClock + $nl + $idleFlag)
}

$oldSleep = "        thread::sleep(TICK);"
$newSleep = "        thread::sleep(if idle { IDLE_TICK } else { TICK });"
$sleepCount = [regex]::Matches($watch, [regex]::Escape($oldSleep)).Count
if ($sleepCount -eq 1) {
    $watch = $watch.Replace($oldSleep, $newSleep)
} elseif ($sleepCount -ne 0 -or !$watch.Contains($newSleep)) {
    throw "Could not safely replace the watch-loop sleep cadence."
}

$canPlayLine = "        let can_play = playing && !chatting && shared.can_play();"
$canPlayReplacement = $canPlayLine + $nl + "        idle = slots.is_empty() || !can_play;"
if ($watch.Contains($canPlayLine) -and !$watch.Contains("idle = slots.is_empty() || !can_play;")) {
    $watch = $watch.Replace($canPlayLine, $canPlayReplacement)
} elseif (!$watch.Contains("idle = slots.is_empty() || !can_play;")) {
    throw "Could not locate the macro availability check for idle scheduling."
}

$recordStart = "        if recording && !capturing {"
if ($watch.Contains($recordStart) -and !$watch.Contains($recordStart + $nl + "            idle = false;")) {
    $watch = $watch.Replace($recordStart, $recordStart + $nl + "            idle = false;")
}
$captureStart = "        if capturing {"
if ($watch.Contains($captureStart) -and !$watch.Contains($captureStart + $nl + "            idle = false;")) {
    $watch = $watch.Replace($captureStart, $captureStart + $nl + "            idle = false;")
}

if (!$watch.Contains($newSleep) -or
    !$watch.Contains("idle = slots.is_empty() || !can_play;") -or
    !$watch.Contains($recordStart + $nl + "            idle = false;") -or
    !$watch.Contains($captureStart + $nl + "            idle = false;")) {
    throw "Idle sleep scheduling did not preserve the fast recording and capture paths."
}
$engine = $engine.Substring(0, $watchStart) + $watch + $engine.Substring($watchEnd)

if (!$engine.Contains($visualizerTick) -or
    !$engine.Contains($idleTick) -or
    !$engine.Contains($visualizerClock) -or
    !$engine.Contains("if last_visualizer.elapsed() >= VISUALIZER_TICK") -or
    !$engine.Contains($newSleep) -or
    !$engine.Contains("idle = slots.is_empty() || !can_play;") -or
    !$engine.Contains("thread::sleep(left.min(TICK));")) {
    throw "The visualizer throttle or dynamic idle cadence is incomplete; active macro timing must remain at 2 ms."
}

# Keep trigger detection fast, but let timed playback steps sleep until their deadline.
# Cancellation unparks the worker immediately, so Hold/Toggle/capture/remote-pause remains responsive.
$stopCode = @'
struct StopSignal {
    stopped: AtomicBool,
    waiter: Mutex<Option<thread::Thread>>,
}

impl StopSignal {
    fn new() -> Self {
        Self { stopped: AtomicBool::new(false), waiter: Mutex::new(None) }
    }

    fn attach(&self) {
        let current = thread::current();
        *self.waiter.lock().unwrap() = Some(current.clone());
        if self.stopped.load(Relaxed) {
            current.unpark();
        }
    }

    fn stop(&self) {
        self.stopped.store(true, Relaxed);
        if let Some(waiter) = self.waiter.lock().unwrap().as_ref() {
            waiter.unpark();
        }
    }

    fn is_stopped(&self) -> bool {
        self.stopped.load(Relaxed)
    }
}

'@
if (!$engine.Contains("struct StopSignal {")) {
    $stopAt = $engine.IndexOf("struct Slot {")
    if ($stopAt -lt 0) { throw "Could not locate the Slot declaration for the interruptible stop signal." }
    $engine = $engine.Insert($stopAt, $stopCode)
} elseif (!$engine.Contains("fn attach(&self)") -or !$engine.Contains("fn stop(&self)")) {
    throw "An incomplete StopSignal implementation already exists."
}

$old = "stop: Arc<AtomicBool>,"
$new = "stop: Arc<StopSignal>,"
if ($engine.Contains($old)) {
    if (([regex]::Matches($engine, [regex]::Escape($old))).Count -ne 1) { throw "Unexpected Slot stop field count." }
    $engine = $engine.Replace($old, $new)
} elseif (!$engine.Contains($new)) { throw "Could not update the Slot stop field type." }

$old = "stop: Arc::default(),"
$new = "stop: Arc::new(StopSignal::new()),"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not initialize the Slot stop signal." }

$old = "self.stop = Arc::default();"
$new = "self.stop = Arc::new(StopSignal::new());"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not reset the Slot stop signal before playback." }

$old = "stop: &AtomicBool"
$new = "stop: &StopSignal"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (([regex]::Matches($engine, [regex]::Escape($new))).Count -lt 3) { throw "Could not update all playback cancellation parameters." }

$old = "stop.load(Relaxed)"
$new = "stop.is_stopped()"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not update playback cancellation checks." }

$old = "thread::sleep(left.min(TICK));"
$new = "thread::park_timeout(left);"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not replace the 2 ms timed-wait polling." }

$old = "thread::sleep(HOLD);"
$new = "if !rest(Instant::now() + HOLD, stop) { return false; }"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not make click holds interruptible." }

# Add the wake-up before run() starts. A simple exact line replacement avoids newline-format assumptions.
$old = "            run(&acts, repeat, gap, &stop);"
$new = "            stop.attach();" + $nl + $old
$runCount = ([regex]::Matches($engine, [regex]::Escape($old))).Count
if ($runCount -eq 1) {
    $engine = $engine.Replace($old, $new)
} elseif ($runCount -ne 0 -or !$engine.Contains("stop.attach();")) {
    throw "Could not attach the playback thread to its interruptible stop signal."
}

$engine = $engine.Replace("slot.stop.store(true, Relaxed)", "slot.stop.stop()")
$engine = $engine.Replace("s.stop.store(true, Relaxed)", "s.stop.stop()")
if ($engine.Contains("slot.stop.store(true, Relaxed)") -or $engine.Contains("s.stop.store(true, Relaxed)")) {
    throw "Some macro cancellation paths still use the old polling-only stop signal."
}

# Use a fixed-size input bitset instead of repeatedly searching the active-step list.
$indexCode = @'
const MOUSE_INPUT_OFFSET: usize = 256;
const PRESSED_INPUTS: usize = MOUSE_INPUT_OFFSET + 5;

fn pressed_index(input: Input) -> usize {
    match input {
        Input::Key(index) => index,
        Input::Mouse(index) => MOUSE_INPUT_OFFSET + index,
    }
}

'@
if (!$engine.Contains("fn pressed_index(input: Input) -> usize {")) {
    $watchAt = $engine.IndexOf("fn watch(")
    if ($watchAt -lt 0) { throw "Could not locate the watch loop for input bitset optimization." }
    $engine = $engine.Insert($watchAt, $indexCode)
}

$old = "let mut pressed: Vec<Input> = Vec::new();"
$new = "let mut pressed: [bool; PRESSED_INPUTS] = [false; PRESSED_INPUTS];"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not replace the allocated pressed-input list." }

$oldBuildPressed = @'
            pressed = slots.iter().flat_map(|s| s.acts.iter()).filter_map(presses).collect();
'@
$newBuildPressed = @'
            pressed.fill(false);
            for input in slots.iter().flat_map(|s| s.acts.iter()).filter_map(presses) {
                pressed[pressed_index(input)] = true;
            }
'@
if ($engine.Contains($oldBuildPressed)) { $engine = $engine.Replace($oldBuildPressed, $newBuildPressed) }
elseif (!$engine.Contains("pressed[pressed_index(input)] = true;")) { throw "Could not replace the linear pressed-input list rebuild." }

$old = "if pressed.contains(&input) { reader.is_down(input) }"
$new = "if pressed[pressed_index(input)] { reader.is_down(input) }"
if ($engine.Contains($old)) { $engine = $engine.Replace($old, $new) }
elseif (!$engine.Contains($new)) { throw "Could not replace the linear pressed-input lookup." }

# Put the cancellation test in an engine-level test module, not the nested Windows-front test module.
# This gives it access to StopSignal/rest and keeps it portable across all three desktop platforms.
$innerTest = @'
    #[test]
    fn stopping_unparks_a_timed_wait_without_polling() {
        let stop = Arc::new(StopSignal::new());
        let worker_stop = stop.clone();
        let (done, finished) = mpsc::channel();
        thread::spawn(move || {
            worker_stop.attach();
            done.send(rest(Instant::now() + Duration::from_secs(30), &worker_stop)).unwrap();
        });
        thread::sleep(Duration::from_millis(20));
        stop.stop();
        assert!(!finished.recv_timeout(Duration::from_millis(500)).expect("a stopped macro wait should wake promptly"));
    }

'@
if ($engine.Contains($innerTest)) {
    $engine = $engine.Replace($innerTest, "")
}

$testCode = @'
#[cfg(test)]
mod optimization_tests {
    use super::*;

    #[test]
    fn stopping_unparks_a_timed_wait_without_polling() {
        let stop = Arc::new(StopSignal::new());
        let worker_stop = stop.clone();
        let (done, finished) = mpsc::channel();
        thread::spawn(move || {
            worker_stop.attach();
            done.send(rest(Instant::now() + Duration::from_secs(30), &worker_stop)).unwrap();
        });
        thread::sleep(Duration::from_millis(20));
        stop.stop();
        assert!(!finished.recv_timeout(Duration::from_millis(500)).expect("a stopped macro wait should wake promptly"));
    }
}
'@
if (!$engine.Contains("mod optimization_tests {")) {
    $engine = $engine.TrimEnd() + $nl + $nl + $testCode + $nl
}
if (!$engine.Contains("mod optimization_tests {") -or
    !$engine.Contains("fn stopping_unparks_a_timed_wait_without_polling()")) {
    throw "The cancellation wake-up test was not placed in its own engine test module."
}

if (!$engine.Contains("thread::park_timeout(left);") -or
    !$engine.Contains("stop.attach();") -or
    !$engine.Contains("fn stopping_unparks_a_timed_wait_without_polling()") -or
    !$engine.Contains("pressed.fill(false);") -or
    !$engine.Contains("pressed[pressed_index(input)] = true;") -or
    !$engine.Contains($new) -or
    $engine.Contains("thread::sleep(left.min(TICK));") -or
    $engine.Contains("pressed.contains(&input)") -or
    $engine.Contains("thread::sleep(HOLD);")) {
    throw "The macro runtime optimization is incomplete or an old polling path remains."
}

# Make the duplicate rule explicit and regression-tested:
# a duplicate must match action type, action order, key and every wait in milliseconds.
$macros = [IO.File]::ReadAllText($macrosPath)
$oldDoc = "/// Whether the two press the same keys in the same order with the same waits, however they are named. Key"
$newDoc = "/// Whether both have the same action types in the same order and the same waits, however keys are named. Key"
if ($macros.Contains($oldDoc)) {
    $macros = $macros.Replace($oldDoc, $newDoc)
} elseif (!$macros.Contains($newDoc)) {
    throw "Could not document the action-type-aware duplicate rule."
}
$duplicateTest = @'
    #[test]
    fn duplicates_require_matching_action_types_and_wait_times() {
        let held = Macro {
            mode: Mode::Press,
            steps: vec![Step::Down("C".into()), Step::Wait(120), Step::Up("C".into())],
            ..Macro::default()
        };
        let same_hold = Macro {
            steps: vec![Step::Down("c".into()), Step::Wait(120), Step::Up("c".into())],
            ..held.clone()
        };
        let clicked = Macro {
            steps: vec![Step::Tap("C".into()), Step::Wait(120), Step::Up("C".into())],
            ..held.clone()
        };
        let different_wait = Macro {
            steps: vec![Step::Down("C".into()), Step::Wait(121), Step::Up("C".into())],
            ..held.clone()
        };
        assert!(held.plays_like(&same_hold));
        assert!(!held.plays_like(&clicked));
        assert!(!held.plays_like(&different_wait));
    }

'@
if (!$macros.Contains("fn duplicates_require_matching_action_types_and_wait_times()")) {
    $macroMarker = "    fn a_shared_macro_reads_back_without_its_switch_or_its_tick() {"
    $markerAt = $macros.IndexOf($macroMarker)
    if ($markerAt -lt 0) { throw "Could not locate the macro unit-test insertion point." }
    $testAt = $macros.LastIndexOf("    #[test]", $markerAt)
    if ($testAt -lt 0) { throw "Could not locate the macro test attribute insertion point." }
    $macros = $macros.Insert($testAt, $duplicateTest + $nl)
}
if (!$macros.Contains($newDoc) -or !$macros.Contains("fn duplicates_require_matching_action_types_and_wait_times()")) {
    throw "The action-type-aware duplicate rule or its regression test is missing."
}

[IO.File]::WriteAllText($enginePath, $engine, $utf8)
[IO.File]::WriteAllText($macrosPath, $macros, $utf8)
[IO.File]::WriteAllText($guiPath, $gui, $utf8)
Write-Host "Idle UI is event-driven; visualizer is 30 Hz; engine sleeps at 16 ms when idle and keeps 2 ms during active triggers, capture, and recording."
