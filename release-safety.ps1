[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$enginePath = Join-Path $root "src/engine.rs"
$apiPath = Join-Path $root "src/api.rs"
$utf8 = [Text.UTF8Encoding]::new($false)
foreach ($path in @($enginePath, $apiPath)) {
    if (!(Test-Path -LiteralPath $path)) { throw "Required source file is missing: $path" }
}
$engine = [IO.File]::ReadAllText($enginePath)
# Normalize source line endings before matching multi-line Rust snippets.
# Windows ZIP extraction can preserve CRLF while Unix runners use LF.
$engine = $engine.Replace("`r`n", "`n")
$api = [IO.File]::ReadAllText($apiPath)

# Distinguish Tempo-generated input on every desktop platform, not only Windows.
$oldAtomicImport = 'use std::sync::atomic::{AtomicBool, Ordering::Relaxed};'
$newAtomicImport = 'use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::Relaxed};'
if ($engine.Contains($oldAtomicImport)) {
    $engine = $engine.Replace($oldAtomicImport, $newAtomicImport)
} elseif (!$engine.Contains($newAtomicImport)) {
    throw "Could not update the engine atomic imports."
}

if (!$engine.Contains("fn pressed_index(input: Input) -> usize {") -or !$engine.Contains("const PRESSED_INPUTS: usize")) {
    throw "The input-index helpers must be installed before release-safety.ps1."
}
$sendMarker = "fn send(enigo: &mut Enigo, input: Input, direction: Direction) {"
$syntheticCode = @'
const SYNTHETIC_INPUTS: usize = PRESSED_INPUTS;
static SYNTHETIC_DOWN: [AtomicU32; SYNTHETIC_INPUTS] = [const { AtomicU32::new(0) }; SYNTHETIC_INPUTS];

fn synthetic_down(input: Input) -> bool {
    SYNTHETIC_DOWN[pressed_index(input)].load(Relaxed) > 0
}

fn synthetic_change(input: Input, down: bool) {
    let state = &SYNTHETIC_DOWN[pressed_index(input)];
    if down {
        state.fetch_add(1, Relaxed);
    } else {
        let _ = state.fetch_update(Relaxed, Relaxed, |count| Some(count.saturating_sub(1)));
    }
}

'@
if (!$engine.Contains("static SYNTHETIC_DOWN:")) {
    $sendAt = $engine.IndexOf($sendMarker)
    if ($sendAt -lt 0) { throw "Could not locate the input sender for synthetic-input tracking." }
    $engine = $engine.Insert($sendAt, $syntheticCode)
}

# Windows can miss a key-up while the secure lock screen owns input. Reconcile hook state against Windows.
$oldIsDown = @'
        #[cfg(windows)]
        return if self.hooked { hook::DOWN[input.vk() as usize & 0xFF].load(Relaxed) } else { (unsafe { GetAsyncKeyState(input.vk()) }) < 0 };
        #[cfg(not(windows))]
        input.is_down(&self.down.0, &self.down.1)
'@
$newIsDown = @'
        if synthetic_down(input) { return false; }
        #[cfg(windows)]
        {
            if self.hooked {
                let index = input.vk() as usize & 0xFF;
                let hooked_down = hook::DOWN[index].load(Relaxed);
                if hooked_down && unsafe { GetAsyncKeyState(input.vk()) } >= 0 {
                    hook::DOWN[index].store(false, Relaxed);
                    return false;
                }
                return hooked_down;
            }
            return (unsafe { GetAsyncKeyState(input.vk()) }) < 0;
        }
        #[cfg(not(windows))]
        input.is_down(&self.down.0, &self.down.1)
'@
if ($engine.Contains($oldIsDown)) {
    $engine = $engine.Replace($oldIsDown, $newIsDown)
} elseif (!$engine.Contains("let hooked_down = hook::DOWN[index].load(Relaxed);")) {
    throw "Could not patch the physical-key reader to clear stale lock-screen state."
}

$oldIsHeld = @'
        #[cfg(windows)]
        return self.is_down(input) || (unsafe { GetAsyncKeyState(input.vk()) }) < 0;
        #[cfg(not(windows))]
        self.is_down(input)
'@
$newIsHeld = @'
        if synthetic_down(input) { return false; }
        #[cfg(windows)]
        return self.is_down(input) || (unsafe { GetAsyncKeyState(input.vk()) }) < 0;
        #[cfg(not(windows))]
        self.is_down(input)
'@
if ($engine.Contains($oldIsHeld)) {
    $engine = $engine.Replace($oldIsHeld, $newIsHeld)
} elseif (!$engine.Contains("if synthetic_down(input) { return false; }")) {
    throw "Could not filter generated input while recording or binding keys."
}

# Reference-count generated presses so concurrent macros cannot trigger one another on Mac/Linux.
$oldSend = @'
fn send(enigo: &mut Enigo, input: Input, direction: Direction) {
    let _ = match input {
        Input::Key(_) => enigo.raw(input.code(), direction),
        Input::Mouse(i) => enigo.button(BUTTONS[i], direction),
    };
}
'@
$newSend = @'
fn send(enigo: &mut Enigo, input: Input, direction: Direction) {
    let generated_down = matches!(direction, Direction::Press | Direction::Click);
    let generated_up = matches!(direction, Direction::Release | Direction::Click);
    if generated_down { synthetic_change(input, true); }
    let _ = match input {
        Input::Key(_) => enigo.raw(input.code(), direction),
        Input::Mouse(i) => enigo.button(BUTTONS[i], direction),
    };
    if generated_up { synthetic_change(input, false); }
}
'@
if ($engine.Contains($oldSend)) {
    $engine = $engine.Replace($oldSend, $newSend)
} elseif (!$engine.Contains("if generated_down { synthetic_change(input, true); }")) {
    throw "Could not wrap Enigo input sends with generated-input tracking."
}

# Keep one cleanup entry per unmatched key-down.
$oldHeld = '                        Direction::Release => held.retain(|h| *h != input),'
$newHeld = @'
                        Direction::Release => {
                            if let Some(index) = held.iter().position(|held| *held == input) {
                                held.remove(index);
                            }
                        }
'@.TrimEnd()
if ($engine.Contains($oldHeld)) {
    $engine = $engine.Replace($oldHeld, $newHeld)
} elseif (!$engine.Contains("held.iter().position(|held| *held == input)")) {
    throw "Could not make held-input cleanup count each unmatched press."
}

# A stopped image/point click must always send its matching mouse-up before returning.
$oldClick = @'
        send(enigo, Input::Mouse(0), Direction::Press);
        if !rest(Instant::now() + HOLD, stop) { return false; }
        send(enigo, Input::Mouse(0), Direction::Release);
'@
$newClick = @'
        send(enigo, Input::Mouse(0), Direction::Press);
        let click_finished = rest(Instant::now() + HOLD, stop);
        send(enigo, Input::Mouse(0), Direction::Release);
        if !click_finished { return false; }
'@
if ($engine.Contains($oldClick)) {
    $engine = $engine.Replace($oldClick, $newClick)
} elseif (!$engine.Contains("let click_finished = rest(Instant::now() + HOLD, stop);")) {
    throw "Could not guarantee the mouse-up after an interrupted image/point click."
}

# Keep playback worker handles so graceful shutdown can wait for every input release to finish.
$oldSharedQuit = "    quit: AtomicBool,"
$newSharedQuit = "    quit: AtomicBool," + [Environment]::NewLine + "    workers: Mutex<Vec<thread::JoinHandle<()>>>,"
if ($engine.Contains($oldSharedQuit)) {
    $engine = $engine.Replace($oldSharedQuit, $newSharedQuit)
} elseif (!$engine.Contains("workers: Mutex<Vec<thread::JoinHandle<()>>>,") ) {
    throw "Could not add the playback-worker registry."
}

$oldQuitInit = "            quit: AtomicBool::new(false),"
$newQuitInit = $oldQuitInit + [Environment]::NewLine + "            workers: Mutex::new(Vec::new()),"
if ($engine.Contains($oldQuitInit)) {
    $engine = $engine.Replace($oldQuitInit, $newQuitInit)
} elseif (!$engine.Contains("workers: Mutex::new(Vec::new()),")) {
    throw "Could not initialize the playback-worker registry."
}

$oldEngineFields = @'
pub struct Engine {
    macros: mpsc::Sender<Vec<Macro>>,
    shared: Arc<Shared>,
}
'@
$newEngineFields = @'
pub struct Engine {
    macros: mpsc::Sender<Vec<Macro>>,
    shared: Arc<Shared>,
    watcher: Option<thread::JoinHandle<()>>,
}
'@
if ($engine.Contains($oldEngineFields)) {
    $engine = $engine.Replace($oldEngineFields, $newEngineFields)
} elseif (!$engine.Contains("watcher: Option<thread::JoinHandle<()>>,")) {
    throw "Could not add the watcher thread handle to Engine."
}

$oldStartThread = @'
        let theirs = shared.clone();
        thread::spawn(move || watch(incoming, theirs));
        Engine { macros, shared }
'@
$newStartThread = @'
        let theirs = shared.clone();
        let watcher = thread::spawn(move || watch(incoming, theirs));
        Engine { macros, shared, watcher: Some(watcher) }
'@
if ($engine.Contains($oldStartThread)) {
    $engine = $engine.Replace($oldStartThread, $newStartThread)
} elseif (!$engine.Contains("watcher: Some(watcher)")) {
    throw "Could not retain the engine watcher thread handle."
}

$oldDrop = @'
impl Drop for Engine {
    fn drop(&mut self) {
        self.shared.quit.store(true, Relaxed);
        // Long enough for a run to notice and let go of whatever it holds down.
        thread::sleep(TICK * 10);
    }
}
'@
$newDrop = @'
impl Drop for Engine {
    fn drop(&mut self) {
        self.shared.quit.store(true, Relaxed);
        if let Some(watcher) = self.watcher.take() {
            let _ = watcher.join();
        }
    }
}
'@
if ($engine.Contains($oldDrop)) {
    $engine = $engine.Replace($oldDrop, $newDrop)
} elseif (!$engine.Contains("let _ = watcher.join();")) {
    throw "Could not replace the fixed-delay shutdown with a joined watcher."
}

$oldSlotStart = @'
    fn start(&mut self, _shared: &Shared) {
        #[cfg(test)]
        _shared.fired.fetch_add(1, Relaxed);
        self.stop = Arc::new(StopSignal::new());
        self.busy.store(true, Relaxed);
        let (acts, repeat, stop, busy, gap) = (self.acts.clone(), self.mode != Mode::Press, self.stop.clone(), self.busy.clone(), self.gap);
        thread::spawn(move || {
            stop.attach();
            run(&acts, repeat, gap, &stop);
            busy.store(false, Relaxed);
        });
    }
'@
$newSlotStart = @'
    fn start(&mut self, shared: &Shared) {
        #[cfg(test)]
        shared.fired.fetch_add(1, Relaxed);
        self.stop = Arc::new(StopSignal::new());
        self.busy.store(true, Relaxed);
        let (acts, repeat, stop, busy, gap) = (self.acts.clone(), self.mode != Mode::Press, self.stop.clone(), self.busy.clone(), self.gap);
        let worker = thread::spawn(move || {
            stop.attach();
            run(&acts, repeat, gap, &stop);
            busy.store(false, Relaxed);
        });
        shared.workers.lock().unwrap().push(worker);
    }
'@
if ($engine.Contains($oldSlotStart)) {
    $engine = $engine.Replace($oldSlotStart, $newSlotStart)
} elseif (!$engine.Contains("shared.workers.lock().unwrap().push(worker);")) {
    throw "Could not register every macro playback worker."
}

$watchLoop = "    while !shared.quit.load(Relaxed) {"
$reapWorkers = @'
        {
            let mut workers = shared.workers.lock().unwrap();
            let mut index = 0;
            while index < workers.len() {
                if workers[index].is_finished() {
                    let worker = workers.swap_remove(index);
                    let _ = worker.join();
                } else {
                    index += 1;
                }
            }
        }
'@
if (!$engine.Contains("while index < workers.len()")) {
    if (([regex]::Matches($engine, [regex]::Escape($watchLoop))).Count -ne 1) {
        throw "Could not locate the playback watcher loop for worker reaping."
    }
    $engine = $engine.Replace($watchLoop, $watchLoop + [Environment]::NewLine + $reapWorkers.TrimEnd())
}

$oldWatchEnd = "    slots.iter().for_each(|s| s.stop.stop());"
$newWatchEnd = @'
    slots.iter().for_each(|s| s.stop.stop());
    let workers = std::mem::take(&mut *shared.workers.lock().unwrap());
    for worker in workers {
        let _ = worker.join();
    }
'@
if ($engine.Contains($oldWatchEnd)) {
    $engine = $engine.Replace($oldWatchEnd, $newWatchEnd.TrimEnd())
} elseif (!$engine.Contains("for worker in workers")) {
    throw "Could not make the watcher stop and join its remaining playback workers."
}

if (!$engine.Contains("fn generated_input_state_is_reference_counted()")) {
    $testModule = @'

#[cfg(test)]
mod release_safety_tests {
    use super::*;

    #[test]
    fn generated_input_state_is_reference_counted() {
        let input = Input::named("F24").expect("F24 is a bindable key");
        assert!(!synthetic_down(input));
        synthetic_change(input, true);
        synthetic_change(input, true);
        assert!(synthetic_down(input));
        synthetic_change(input, false);
        assert!(synthetic_down(input));
        synthetic_change(input, false);
        assert!(!synthetic_down(input));
    }
}
'@
    $engine = $engine.TrimEnd() + $testModule
}

if (!$engine.Contains("let hooked_down = hook::DOWN[index].load(Relaxed);") -or
    !$engine.Contains("fn synthetic_down(input: Input) -> bool") -or
    !$engine.Contains("let click_finished = rest(Instant::now() + HOLD, stop);") -or
    !$engine.Contains("let _ = watcher.join();") -or
    !$engine.Contains("for worker in workers")) {
    throw "One or more release-safety checks were not applied."
}
[IO.File]::WriteAllText($enginePath, $engine, $utf8)

# Prefer Tempo's current API configuration names, retain old names for existing scripts,
# and make a local source build use the same public service as the release build.
$oldApiBase = @'
    let server = std::env::var("ZYROFLOW_API")
        .ok()
        .or_else(|| option_env!("ZYROFLOW_API_URL").map(str::to_owned))
        .unwrap_or_else(|| "http://127.0.0.1:8080".into());
'@
$newApiBase = @'
    let server = std::env::var("TEMPO_API")
        .ok()
        .or_else(|| std::env::var("ZYROFLOW_API").ok())
        .or_else(|| option_env!("TEMPO_API_URL").map(str::to_owned))
        .or_else(|| option_env!("ZYROFLOW_API_URL").map(str::to_owned))
        .unwrap_or_else(|| "https://zyroflowapi.fadehost.app".into());
'@
if ($api.Contains($oldApiBase)) {
    $api = $api.Replace($oldApiBase, $newApiBase)
} elseif (!$api.Contains('std::env::var("TEMPO_API")') -or !$api.Contains("https://zyroflowapi.fadehost.app")) {
    throw "Could not update the API configuration defaults."
}
[IO.File]::WriteAllText($apiPath, $api, $utf8)

Write-Host "Applied generated-input filtering, stale-key recovery, guaranteed click release, joined macro shutdown, and Tempo API defaults."
