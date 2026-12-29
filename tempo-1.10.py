#!/usr/bin/env python3
"""Apply the reviewed Tempo 1.10 source changes and set release metadata."""
from __future__ import annotations

import json
import os
import re
import sys
import time
from pathlib import Path

VERSION = "1.10.2"
DISPLAY = "1.10.2"
ROOT = Path(__file__).resolve().parent


def read(path: Path) -> str:
    if not path.is_file():
        raise SystemExit(f"Required Tempo 1.10 file is missing: {path}")
    return path.read_text(encoding="utf-8")


def write(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8", newline="\n")


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 0 and source.count(new) == 1:
        # A previous build-pack step may already have installed this exact
        # change. Treat that as complete rather than failing or duplicating it.
        return source
    if count != 1:
        raise SystemExit(f"Expected one {label} anchor, found {count}; refusing an unsafe partial edit.")
    return source.replace(old, new, 1)


def backup_directory() -> Path | None:
    if sys.platform == "win32":
        base = os.environ.get("APPDATA")
        return Path(base) / "Tempo" / "backups" if base else None
    if sys.platform == "darwin":
        home = os.environ.get("HOME")
        return Path(home) / "Library" / "Application Support" / "Tempo" / "backups" if home else None
    base = os.environ.get("XDG_DATA_HOME")
    if base:
        return Path(base) / "tempo" / "backups"
    home = os.environ.get("HOME")
    return Path(home) / ".local" / "share" / "tempo" / "backups" if home else None


def automatic_backup(saved: object) -> Path:
    directory = backup_directory()
    if directory is None:
        raise RuntimeError("The operating system's app-data directory could not be found.")
    directory.mkdir(parents=True, exist_ok=True)

    # Never copy a live API token into a backup.
    value = json.loads(json.dumps(saved, default=lambda item: item.__dict__))
    if isinstance(value, dict):
        value["login"] = None
    payload = json.dumps(value, indent=2, ensure_ascii=False).encode("utf-8")

    entries = [
        path for path in directory.glob("tempo-*.json")
        if path.is_file()
    ]
    entries.sort(key=lambda path: path.stat().st_mtime)
    if entries and entries[-1].read_bytes() == payload:
        return entries[-1]

    stamp = int(time.time())
    target = directory / f"tempo-{stamp}.json"
    suffix = 1
    while target.exists():
        target = directory / f"tempo-{stamp}-{suffix}.json"
        suffix += 1
    target.write_bytes(payload)

    entries.append(target)
    entries.sort(key=lambda path: path.stat().st_mtime)
    for stale in entries[:-10]:
        stale.unlink(missing_ok=True)
    return target


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: tempo-1.10.py <extracted Tempo project directory>")
    project = Path(sys.argv[1]).resolve()
    if not (project / "Cargo.toml").is_file() or not (project / "src/gui.rs").is_file():
        raise SystemExit(f"Not a Tempo source project: {project}")

    # Stopping during a Wait must stop the run, not continue to the next step or next repeat.
    engine_path = project / "src/engine.rs"
    engine = read(engine_path)
    engine = replace_once(
        engine,
        """                &Act::Wait(time) => {
                    rest(Instant::now() + time, stop);
                }""",
        """                Act::Wait(time) => {
                    if !rest(Instant::now() + *time, stop) {
                        break 'run;
                    }
                }""",
        "stop-aware macro wait",
    )
    engine = replace_once(
        engine,
        """    pub fn held_inputs(&self) -> Vec<Input> {
        self.shared.held_inputs.lock().unwrap().clone()
    }""",
        """    pub fn held_inputs(&self) -> Vec<Input> {
        self.shared.held_inputs.lock().unwrap().clone()
    }

    /// Installs Windows-only input remaps. Other platforms retain the saved settings without applying them.
    pub fn set_input_mappings(&self, mappings: &[(Input, Input)]) {
        #[cfg(windows)]
        hook::set_mappings(mappings);
        #[cfg(not(windows))]
        let _ = mappings;
    }""",
        "engine Input Mapper setter",
    )

    # The build-pack scripts may already have added one or more of these imports.
    # Inspect the hook's actual import block and add only what is missing.
    hook_start = engine.find("mod hook {")
    if hook_start < 0:
        raise SystemExit("Could not find the Windows input hook module.")
    # Imports are declared at the top of the module; do not depend on its closing-brace formatting.
    hook_prefix = engine[hook_start:].splitlines()[1:16]
    import_lines = [line for line in hook_prefix if line.lstrip().startswith("use ")]
    imports = "\n".join(import_lines)
    additions = []
    if not re.search(r"\bInput\b", imports):
        additions.append("    use super::Input;")
    if not re.search(r"\bAtomicU32\b", imports):
        additions.append("    use std::sync::atomic::AtomicU32;")
    if not re.search(r"\bMutex\b", imports):
        sync_line = next((line for line in import_lines if "use std::sync::{" in line), None)
        if sync_line:
            updated_sync = sync_line.replace("{", "{Mutex, ", 1)
            engine = engine.replace(sync_line, updated_sync, 1)
        else:
            additions.append("    use std::sync::Mutex;")
    if additions:
        engine = engine[:hook_start] + engine[hook_start:].replace(
            "mod hook {", "mod hook {\n" + "\n".join(additions), 1
        )
    engine = replace_once(
        engine,
        """        fn CallNextHookEx(hook: isize, code: i32, w: usize, l: isize) -> isize;""",
        """        fn CallNextHookEx(hook: isize, code: i32, w: usize, l: isize) -> isize;
        fn SendInput(count: u32, inputs: *const NativeInput, size: i32) -> u32;""",
        "SendInput declaration",
    )
    engine = replace_once(
        engine,
        """    type Proc = unsafe extern "system" fn(i32, usize, isize) -> isize;""",
        """    #[repr(C)]
    #[derive(Clone, Copy)]
    struct KeyboardInput {
        vk: u16,
        scan: u16,
        flags: u32,
        time: u32,
        extra: usize,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    struct MouseInput {
        dx: i32,
        dy: i32,
        data: u32,
        flags: u32,
        time: u32,
        extra: usize,
    }

    #[repr(C)]
    #[derive(Clone, Copy)]
    union InputData {
        keyboard: KeyboardInput,
        mouse: MouseInput,
    }

    #[repr(C)]
    struct NativeInput {
        kind: u32,
        data: InputData,
    }

    type Proc = unsafe extern "system" fn(i32, usize, isize) -> isize;""",
        "native remap input structures",
    )
    engine = replace_once(
        engine,
        """    static HEARD: AtomicBool = AtomicBool::new(false);
""",
        """    static HEARD: AtomicBool = AtomicBool::new(false);
    /// Encoded replacement input by physical Windows virtual-key code; zero means pass through.
    static MAPPINGS: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    /// Active replacement for a physical key/button. This guarantees key-up even after focus changes.
    static ACTIVE: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    static ROBLOX_FRONT: OnceLock<Mutex<super::front::Front>> = OnceLock::new();

    fn roblox_is_front() -> bool {
        let front = ROBLOX_FRONT.get_or_init(|| Mutex::new(super::front::Front::default()));
        front.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).roblox()
    }

    fn mapping(vk: usize) -> Option<u32> {
        let encoded = MAPPINGS[vk & 0xFF].load(Relaxed);
        (encoded != 0).then_some(encoded)
    }

    /// The original input is swallowed while its replacement is sent, so GetAsyncKeyState cannot be trusted.
    pub fn remapped_down(vk: usize) -> bool {
        ACTIVE[vk & 0xFF].load(Relaxed) != 0
    }

    /// Replaces the active map atomically from the hook's point of view.
    pub fn set_mappings(mappings: &[(Input, Input)]) {
        // Release any synthetic input before replacing the mapping table.
        for active in &ACTIVE {
            let target = active.swap(0, Relaxed);
            if target != 0 {
                send_mapped(target, false);
            }
        }
        for entry in &MAPPINGS {
            entry.store(0, Relaxed);
        }
        for (from, to) in mappings {
            let source = from.vk() as usize & 0xFF;
            let target = match to {
                Input::Key(_) => to.vk() as u32 + 1,
                Input::Mouse(index) => 0x101 + *index as u32,
            };
            if source != 0 && target != 0 {
                MAPPINGS[source].store(target, Relaxed);
            }
        }
    }

    /// Sends the replacement press/release with Tempo's marker, preventing recursive remapping.
    fn send_mapped(encoded: u32, down: bool) {
        let input = if encoded >= 0x101 {
            let index = (encoded - 0x101) as usize;
            let (data, down_flag, up_flag) = match index {
                0 => (0, 0x0002, 0x0004),
                1 => (0, 0x0008, 0x0010),
                2 => (0, 0x0020, 0x0040),
                3 => (1, 0x0080, 0x0100),
                4 => (2, 0x0080, 0x0100),
                _ => return,
            };
            NativeInput {
                kind: 0,
                data: InputData {
                    mouse: MouseInput {
                        dx: 0,
                        dy: 0,
                        data,
                        flags: if down { down_flag } else { up_flag },
                        time: 0,
                        extra: OURS,
                    },
                },
            }
        } else {
            let vk = (encoded - 1) as u16;
            let extended = matches!(vk, 0xA3 | 0xA5 | 0x5B | 0x5C | 0x21..=0x28 | 0x2D..=0x2E);
            NativeInput {
                kind: 1,
                data: InputData {
                    keyboard: KeyboardInput {
                        vk,
                        scan: 0,
                        flags: (if down { 0 } else { 0x0002 }) | if extended { 0x0001 } else { 0 },
                        time: 0,
                        extra: OURS,
                    },
                },
            }
        };
        unsafe { SendInput(1, &input, size_of::<NativeInput>() as i32); }
    }
""",
        "Input Mapper atomic table and sender",
    )
    engine = replace_once(
        engine,
        """                let hooked_down = hook::DOWN[index].load(Relaxed);""",
        """                let hooked_down = hook::DOWN[index].load(Relaxed);
                if hooked_down && hook::remapped_down(index) {
                    return true;
                }""",
        "preserve remapped physical input state",
    )
    engine = replace_once(
        engine,
        """        if let Some(event) = event.filter(|e| e.extra != OURS) {
            // Bit 7 of the flags is set when the key is going up.
            DOWN[event.vk as usize & 0xFF].store(event.flags & 0x80 == 0, Relaxed);
        }
        unsafe { CallNextHookEx(0, code, w, l) }""",
        """        if let Some(event) = event.filter(|e| e.extra != OURS) {
            // Keep the physical trigger state, even when its original event is remapped for Roblox.
            let source = event.vk as usize & 0xFF;
            let down = event.flags & 0x80 == 0;
            DOWN[source].store(down, Relaxed);
            if down {
                if roblox_is_front() && let Some(replacement) = mapping(source) {
                    ACTIVE[source].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[source].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }""",
        "keyboard remap interception",
    )
    engine = replace_once(
        engine,
        """    unsafe extern "system" fn pointer(code: i32, w: usize, l: isize) -> isize {""",
        """    fn mouse_button(message: usize, data: u32) -> Option<(usize, bool)> {
        match message {
            0x201 => Some((0x01, true)),
            0x202 => Some((0x01, false)),
            0x204 => Some((0x02, true)),
            0x205 => Some((0x02, false)),
            0x207 => Some((0x04, true)),
            0x208 => Some((0x04, false)),
            0x20B => match (data >> 16) & 0xFFFF {
                1 => Some((0x05, true)),
                2 => Some((0x06, true)),
                _ => None,
            },
            0x20C => match (data >> 16) & 0xFFFF {
                1 => Some((0x05, false)),
                2 => Some((0x06, false)),
                _ => None,
            },
            _ => None,
        }
    }

    unsafe extern "system" fn pointer(code: i32, w: usize, l: isize) -> isize {""",
        "explicit XBUTTON decoder",
    )
    engine = replace_once(
        engine,
        """        let side = if event.data >> 16 == 2 { 0x06 } else { 0x05 };
        let button =
            [(0x201, 0x202, 0x01), (0x204, 0x205, 0x02), (0x207, 0x208, 0x04), (0x20B, 0x20C, side)].into_iter().find(|b| w == b.0 || w == b.1);
""",
        "",
        "remove ambiguous side-button branch",
    )
    engine = replace_once(
        engine,
        """        if let Some((down, _, vk)) = button
            && event.extra != OURS
        {
            DOWN[vk].store(w == down, Relaxed);
        }
        unsafe { CallNextHookEx(0, code, w, l) }""",
        """        if event.extra != OURS && let Some((vk, pressed)) = mouse_button(w, event.data) {
            DOWN[vk].store(pressed, Relaxed);
            if pressed {
                if roblox_is_front() && let Some(replacement) = mapping(vk) {
                    ACTIVE[vk].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[vk].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }""",
        "mouse remap interception",
    )
    engine = replace_once(
        engine,
        """        /// The tests here share the table of what is held, so they take turns.
        static TURN: std::sync::Mutex<()> = std::sync::Mutex::new(());""",
        """        /// The tests here share the table of what is held, so they take turns.
        static TURN: std::sync::Mutex<()> = std::sync::Mutex::new(());

        #[test]
        fn both_xbuttons_are_decoded_on_press_and_release() {
            assert_eq!(mouse_button(0x20B, 1 << 16), Some((0x05, true)));
            assert_eq!(mouse_button(0x20C, 1 << 16), Some((0x05, false)));
            assert_eq!(mouse_button(0x20B, 2 << 16), Some((0x06, true)));
            assert_eq!(mouse_button(0x20C, 2 << 16), Some((0x06, false)));
            assert_eq!(mouse_button(0x20B, 0), None);
        }

        #[test]
        fn remapped_physical_press_remains_held_until_release() {
            let _turn = TURN.lock().unwrap();
            ACTIVE[0x05].store(0x42, Relaxed);
            assert!(remapped_down(0x05));
            ACTIVE[0x05].store(0, Relaxed);
            assert!(!remapped_down(0x05));
        }""",
        "XBUTTON regression tests",
    )
    write(engine_path, engine)

    # Discovery imports keep the provider's stable ID in local state; shared exports still omit it.
    macros_path = project / "src/macros.rs"
    macros = read(macros_path)
    macros = replace_once(
        macros,
        """    pub id: Option<u64>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub author_id: String,""",
        """    pub id: Option<u64>,
    /// Stable Discovery source ID retained only in the local library.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source_id: Option<u64>,
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub author_id: String,""",
        "Discovery source ID field",
    )
    macros = replace_once(
        macros,
        "Macro { verified: false, avatar: String::new(), id: None, author_id: String::new(),",
        "Macro { verified: false, avatar: String::new(), id: None, source_id: None, author_id: String::new(),",
        "local-only source ID clearing",
    )
    write(macros_path, macros)

    gui_path = project / "src/gui.rs"
    gui = read(gui_path)

    gui = replace_once(
        gui,
        """#[derive(Serialize, Deserialize)]
#[serde(default)]
struct Saved {""",
        """#[derive(Clone, Serialize, Deserialize)]
#[serde(default)]
struct InputMapping {
    from: String,
    to: String,
    enabled: bool,
}

impl Default for InputMapping {
    fn default() -> Self {
        Self { from: "A".into(), to: "D".into(), enabled: false }
    }
}

#[derive(Serialize, Deserialize)]
#[serde(default)]
struct Saved {""",
        "Input Mapper settings type",
    )
    gui = replace_once(
        gui,
        """    #[serde(default)]
    recording_hotkeys: RecordingHotkeys,
}""",
        """    #[serde(default)]
    recording_hotkeys: RecordingHotkeys,
    /// Optional Windows-only physical input remaps, applied only while Roblox is foregrounded.
    #[serde(default)]
    input_mappings: Vec<InputMapping>,
}""",
        "Saved Input Mapper field",
    )
    gui = replace_once(
        gui,
        """            recording_hotkeys: RecordingHotkeys::default(),
        }""",
        """            recording_hotkeys: RecordingHotkeys::default(),
            input_mappings: Vec::new(),
        }""",
        "default Input Mapper settings",
    )
    gui = replace_once(
        gui,
        """        self.engine.set_on(self.saved.on);
        self.engine.set_chat(self.saved.chat);""",
        """        self.engine.set_on(self.saved.on);
        self.engine.set_chat(self.saved.chat);
        let input_mappings: Vec<(Input, Input)> = self.saved.input_mappings.iter()
            .filter(|mapping| mapping.enabled)
            .filter_map(|mapping| Some((Input::named(&mapping.from)?, Input::named(&mapping.to)?)))
            .filter(|pair| pair.0 != pair.1)
            .collect();
        self.engine.set_input_mappings(&input_mappings);""",
        "Input Mapper engine synchronization",
    )

    # Replace the metrics-heavy hero with the same requested heading and subtitle only.
    start = gui.find("    fn market(&mut self, ui: &mut Ui) {")
    end = gui.find("    fn market_content(&mut self, ui: &mut Ui) {", start)
    if start < 0 or end < 0:
        raise SystemExit("Could not find the Discovery hero boundaries.")
    market = """    fn market(&mut self, ui: &mut Ui) {
        let progress = if calm() { 1.0 } else { glide(ui.ctx(), Id::new("tempo-market-hero-progress"), 0.0, 1.0) };
        let (hero, _) = ui.allocate_exact_size(vec2(ui.available_width(), 112.0), Sense::hover());
        let painter = ui.painter();
        painter.rect_filled(hero.translate(vec2(0.0, 4.0)), 18.0, Color32::BLACK.gamma_multiply(0.18 * progress));
        painter.rect_filled(hero, 18.0, Color32::from_rgb(38, 25, 45).gamma_multiply(progress));
        painter.rect_stroke(hero, 18.0, Stroke::new(1.0_f32, Color32::from_rgb(90, 47, 111).gamma_multiply(progress)), StrokeKind::Inside);
        painter.text(hero.left_top() + vec2(24.0, 22.0), Align2::LEFT_TOP, tr!("TEMPO / DISCOVERY"), FontId::proportional(10.5), VIOLET.gamma_multiply(progress));
        painter.text(hero.left_top() + vec2(24.0, 48.0), Align2::LEFT_TOP, tr!("Find your next macro."), FontId::proportional(25.0), INK.gamma_multiply(progress));
        painter.text(hero.left_top() + vec2(24.0, 84.0), Align2::LEFT_TOP, tr!("Macros made by the Rivals community."), FontId::proportional(13.0), MUTED.gamma_multiply(progress));
        ui.add_space(13.0);
        self.market_content(ui);
    }

"""
    gui = gui[:start] + market + gui[end:]

    added_anchor = "let added = self.saved.macros.iter().any(|mine| mine.name == m.name && mine.author == m.author);"
    if gui.count(added_anchor) != 2:
        raise SystemExit(f"Expected two Discovery imported-state checks, found {gui.count(added_anchor)}.")
    gui = gui.replace(
        added_anchor,
        "let added = self.saved.macros.iter().any(|mine| mine.plays_like(m));",
    )

    # Guard the add path too, so repeated clicks cannot create duplicate local entries.
    gui = replace_once(
        gui,
        """    fn add(&mut self, ctx: &egui::Context, m: Macro) {
        sound::download();""",
        """    fn add(&mut self, ctx: &egui::Context, m: Macro) {
        let source_id = m.id;
        if self.saved.macros.iter().any(|mine| mine.plays_like(&m)) {
            return self.say(ctx, "Already Imported", false);
        }
        sound::download();""",
        "Discovery duplicate-import guard",
    )
    gui = replace_once(
        gui,
        """        let avatar = m.avatar.clone();
        // Snap tap has no key to ask for, so it is on from the start.
        let snap = m.mode == Mode::Snap;
        self.saved.macros.push(Macro { enabled: snap, trigger: String::new(), avatar, ..m.unlisted() });""",
        """        let avatar = m.avatar.clone();
        // Snap tap has no key to ask for, so it is on from the start.
        let snap = m.mode == Mode::Snap;
        self.saved.macros.push(Macro { enabled: snap, trigger: String::new(), avatar, source_id, ..m.unlisted() });""",
        "Discovery source ID retention",
    )

    # The tile label must describe an import, not a generic download.
    tile_start = gui.find("fn tile(ui: &mut Ui, rect: Rect, key: Id, m: &Macro, added: bool")
    tile_end = gui.find("\n\n/// A name in the overlay's list of facts.", tile_start)
    if tile_start < 0 or tile_end < 0:
        raise SystemExit("Could not find the Discovery tile boundaries.")
    tile = gui[tile_start:tile_end].replace('"Downloaded"', '"Already Imported"').replace('"Download"', '"Add"')
    gui = gui[:tile_start] + tile + gui[tile_end:]

    # Automatic local backups, plus an explicit restore picker. Saved login tokens are never backed up.
    gui = replace_once(
        gui,
        """        self.preferences(ui);
        self.hardware_panel(ui);""",
        """        self.preferences(ui);
        ui.add_space(12.0);
        ui.heading("Automatic Backup");
        ui.label(RichText::new("Tempo keeps up to 10 local backups of your macros and app preferences. Login tokens are excluded.").color(MUTED));
        let mut make_backup = false;
        let mut restore_backup = false;
        ui.horizontal(|ui| {
            make_backup = button(ui, None, "Create Backup", Kind::Quiet).clicked();
            restore_backup = button(ui, None, "Restore Backup", Kind::Quiet).clicked();
        });
        if make_backup {
            match automatic_backup(&self.saved) {
                Ok(path) => self.say(ui.ctx(), format!("Backup saved: {}", path.display()), false),
                Err(why) => self.say(ui.ctx(), format!("Could not create backup: {why}"), true),
            }
        }
        if restore_backup {
            if let Some(file) = rfd::FileDialog::new().set_title("Restore Tempo Backup").add_filter("Tempo backup", &["json"]).pick_file() {
                let restored = std::fs::read(&file)
                    .map_err(|why| why.to_string())
                    .and_then(|bytes| serde_json::from_slice::<Saved>(&bytes).map_err(|why| why.to_string()));
                match restored {
                    Ok(mut restored) => {
                        restored.login = self.saved.login.clone();
                        self.saved = restored;
                        self.read_settings();
                        self.sync();
                        self.say(ui.ctx(), "Backup restored. Your current Tempo login was kept.", false);
                    }
                    Err(why) => self.say(ui.ctx(), format!("Could not restore backup: {why}"), true),
                }
            }
        }
        ui.add_space(14.0);
        ui.heading("Input Mapper");
        ui.label(RichText::new("Remap a keyboard key or mouse button. The original is suppressed and the replacement mirrors press and release only while Roblox is the foreground app.").color(MUTED));
        if cfg!(windows) {
            let mut mapping_changed = false;
            let mut remove_mapping = None;
            for (index, mapping) in self.saved.input_mappings.iter_mut().enumerate() {
                ui.horizontal(|ui| {
                    mapping_changed |= ui.checkbox(&mut mapping.enabled, "On").changed();
                    let old_from = mapping.from.clone();
                    egui::ComboBox::from_id_salt(("tempo-input-map-from", index))
                        .width(120.0)
                        .selected_text(&mapping.from)
                        .show_ui(ui, |ui| {
                            for input in Input::every() {
                                ui.selectable_value(&mut mapping.from, input.name().to_owned(), input.name());
                            }
                        });
                    mapping_changed |= old_from != mapping.from;
                    ui.label("→");
                    let old_to = mapping.to.clone();
                    egui::ComboBox::from_id_salt(("tempo-input-map-to", index))
                        .width(120.0)
                        .selected_text(&mapping.to)
                        .show_ui(ui, |ui| {
                            for input in Input::every() {
                                ui.selectable_value(&mut mapping.to, input.name().to_owned(), input.name());
                            }
                        });
                    mapping_changed |= old_to != mapping.to;
                    if button(ui, None, "Remove", Kind::Quiet).clicked() {
                        remove_mapping = Some(index);
                    }
                });
            }
            if let Some(index) = remove_mapping {
                self.saved.input_mappings.remove(index);
                mapping_changed = true;
            }
            if button(ui, None, "Add Mapping", Kind::Quiet).clicked() {
                self.saved.input_mappings.push(InputMapping::default());
                mapping_changed = true;
            }
            if mapping_changed {
                self.sync();
            }
        } else {
            ui.label(RichText::new("Input Mapper is Windows-only. Your saved mappings are kept on this device and are not applied on macOS or Linux.").color(MUTED));
        }
        self.hardware_panel(ui);""",
        "backup controls",
    )

    # Save a rolling local backup alongside eframe's normal persistence.
    gui = replace_once(
        gui,
        """        if self.shot.is_none() {
            self.save_active_account_preferences();
            eframe::set_value(storage, eframe::APP_KEY, &self.saved);""",
        """        if self.shot.is_none() {
            self.save_active_account_preferences();
            let _ = automatic_backup(&self.saved);
            eframe::set_value(storage, eframe::APP_KEY, &self.saved);""",
        "automatic backup on save",
    )

    # Put the backup helper beside the App implementation.
    helper_anchor = "/// A name for each macro that stays the same while the list around it changes:"
    helpers = """/// Local rolling backups live beside Tempo's normal per-user application data.
fn backup_directory() -> Option<PathBuf> {
    #[cfg(windows)]
    {
        return std::env::var_os("APPDATA").map(|base| PathBuf::from(base).join("Tempo").join("backups"));
    }
    #[cfg(target_os = "macos")]
    {
        return std::env::var_os("HOME").map(|home| PathBuf::from(home).join("Library").join("Application Support").join("Tempo").join("backups"));
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        if let Some(base) = std::env::var_os("XDG_DATA_HOME") {
            return Some(PathBuf::from(base).join("tempo").join("backups"));
        }
        return std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".local").join("share").join("tempo").join("backups"));
    }
    #[allow(unreachable_code)]
    None
}

/// Writes only changed snapshots, keeps the newest ten, and never stores the API login token.
fn automatic_backup(saved: &Saved) -> Result<PathBuf, String> {
    let directory = backup_directory().ok_or_else(|| "The operating system's app-data directory could not be found.".to_owned())?;
    std::fs::create_dir_all(&directory).map_err(|why| why.to_string())?;
    let mut value = serde_json::to_value(saved).map_err(|why| why.to_string())?;
    if let Some(object) = value.as_object_mut() {
        object.insert("login".into(), serde_json::Value::Null);
    }
    let payload = serde_json::to_vec_pretty(&value).map_err(|why| why.to_string())?;
    let mut entries: Vec<PathBuf> = std::fs::read_dir(&directory)
        .map_err(|why| why.to_string())?
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|path| path.extension().is_some_and(|extension| extension == "json"))
        .collect();
    entries.sort_by_key(|path| std::fs::metadata(path).and_then(|meta| meta.modified()).unwrap_or(std::time::UNIX_EPOCH));
    if let Some(latest) = entries.last()
        && std::fs::read(latest).ok().as_deref() == Some(payload.as_slice())
    {
        return Ok(latest.clone());
    }
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let mut target = directory.join(format!("tempo-{stamp}.json"));
    let mut suffix = 1;
    while target.exists() {
        target = directory.join(format!("tempo-{stamp}-{suffix}.json"));
        suffix += 1;
    }
    std::fs::write(&target, payload).map_err(|why| why.to_string())?;
    entries.push(target.clone());
    entries.sort_by_key(|path| std::fs::metadata(path).and_then(|meta| meta.modified()).unwrap_or(std::time::UNIX_EPOCH));
    let excess = entries.len().saturating_sub(10);
    for stale in entries.into_iter().take(excess) {
        let _ = std::fs::remove_file(stale);
    }
    Ok(target)
}

"""
    gui = replace_once(gui, helper_anchor, helpers + helper_anchor, "backup helper insertion")

    # Put Input Mapper and detected-device controls on a dedicated Controls destination.
    gui = replace_once(
        gui,
        """enum Page {
    Settings,
    Account,
    Library,
    Favorites,
    Maker,
    Market,""",
        """enum Page {
    Settings,
    Account,
    Library,
    Favorites,
    Maker,
    Controls,
    Market,""",
        "Controls page enum",
    )
    gui = replace_once(gui, "    const COUNT: usize = 9;", "    const COUNT: usize = 10;", "Controls page count")
    gui = replace_once(
        gui,
        """            (Self::Maker, Icon::Plus, tr!("Make a macro")),
            (Self::Market, Icon::Grid, tr!("Discovery")),""",
        """            (Self::Maker, Icon::Plus, tr!("Make a macro")),
            (Self::Controls, Icon::Keys, "Controls"),
            (Self::Market, Icon::Grid, tr!("Discovery")),""",
        "Controls page tab",
    )
    gui = replace_once(
        gui,
        """            Self::Maker => Some(tr!("Entering Macro Studio")),
            Self::Market => Some(tr!("Entering Discovery")),""",
        """            Self::Maker => Some(tr!("Entering Macro Studio")),
            Self::Controls => Some("Entering Controls"),
            Self::Market => Some(tr!("Entering Discovery")),""",
        "Controls page loading label",
    )
    gui = replace_once(
        gui,
        """            Some("maker" | "edit") => Page::Maker,
            Some("about" | "news") => Page::About,""",
        """            Some("maker" | "edit") => Page::Maker,
            Some("controls") => Page::Controls,
            Some("about" | "news") => Page::About,""",
        "Controls page deep link",
    )
    gui = replace_once(
        gui,
        """                    self.workspace_rail_item(ui, Page::Maker, Icon::Plus, tr!("Make a macro"), "maker");
                    self.workspace_rail_item(ui, Page::Favorites, Icon::Pin, "Favorites", "favorites");""",
        """                    self.workspace_rail_item(ui, Page::Maker, Icon::Plus, tr!("Make a macro"), "maker");
                    self.workspace_rail_item(ui, Page::Controls, Icon::Keys, "Controls", "controls");
                    self.workspace_rail_item(ui, Page::Favorites, Icon::Pin, "Favorites", "favorites");""",
        "Controls workspace navigation",
    )
    gui = replace_once(
        gui,
        """        for page in [Page::Library, Page::Favorites, Page::Maker, Page::Market, Page::Creator] {""",
        """        for page in [Page::Library, Page::Favorites, Page::Maker, Page::Controls, Page::Market, Page::Creator] {""",
        "Controls alternate navigation",
    )
    gui = replace_once(
        gui,
        """                        Page::Maker if !self.ready() => self.gate(ui, tr!("Make a macro")),
                        Page::Maker => self.maker(ui),""",
        """                        Page::Maker if !self.ready() => self.gate(ui, tr!("Make a macro")),
                        Page::Maker => self.maker(ui),
                        Page::Controls if !self.ready() => self.gate(ui, "Controls"),
                        Page::Controls => self.controls(ui),""",
        "Controls page route",
    )

    # Reuse the existing global capture listener for the Input Mapper source and replacement fields.
    gui = replace_once(
        gui,
        """    RecordStart,
    RecordPause,
    RecordStop,
}""",
        """    RecordStart,
    RecordPause,
    RecordStop,
    InputMapFrom(usize),
    InputMapTo(usize),
}""",
        "Input Mapper capture targets",
    )
    gui = replace_once(
        gui,
        """                    Target::RecordStart | Target::RecordPause | Target::RecordStop => {
                        let index = match target { Target::RecordStart => 0, Target::RecordPause => 1, _ => 2 };
                        let current = self.saved.recording_hotkeys.inputs();
                        if current.iter().enumerate().any(|(at, key)| at != index && *key == Some(input)) {
                            self.say(ctx, tr!("Each recording hotkey must be different."), true);
                        } else {
                            let name = input.name().to_owned();
                            match target {
                                Target::RecordStart => self.saved.recording_hotkeys.start = name,
                                Target::RecordPause => self.saved.recording_hotkeys.pause = name,
                                Target::RecordStop => self.saved.recording_hotkeys.stop = name,
                                _ => unreachable!(),
                            }
                            self.engine.set_record_hotkeys(self.saved.recording_hotkeys.inputs());
                            self.say(ctx, tr!("Recording hotkey saved."), false);
                        }
                    }
                }""",
        """                    Target::RecordStart | Target::RecordPause | Target::RecordStop => {
                        let index = match target { Target::RecordStart => 0, Target::RecordPause => 1, _ => 2 };
                        let current = self.saved.recording_hotkeys.inputs();
                        if current.iter().enumerate().any(|(at, key)| at != index && *key == Some(input)) {
                            self.say(ctx, tr!("Each recording hotkey must be different."), true);
                        } else {
                            let name = input.name().to_owned();
                            match target {
                                Target::RecordStart => self.saved.recording_hotkeys.start = name,
                                Target::RecordPause => self.saved.recording_hotkeys.pause = name,
                                Target::RecordStop => self.saved.recording_hotkeys.stop = name,
                                _ => unreachable!(),
                            }
                            self.engine.set_record_hotkeys(self.saved.recording_hotkeys.inputs());
                            self.say(ctx, tr!("Recording hotkey saved."), false);
                        }
                    }
                    Target::InputMapFrom(index) | Target::InputMapTo(index) => {
                        let name = input.name().to_owned();
                        let mut valid = false;
                        if let Some(mapping) = self.saved.input_mappings.get_mut(index) {
                            match target {
                                Target::InputMapFrom(_) => mapping.from = name,
                                Target::InputMapTo(_) => mapping.to = name,
                                _ => unreachable!(),
                            }
                            valid = mapping.from != mapping.to;
                            if !valid { mapping.enabled = false; }
                        }
                        self.sync();
                        if valid {
                            self.say(ctx, "Input mapping saved.", false);
                        } else {
                            self.say(ctx, "Source and replacement must be different. Mapping turned off.", true);
                        }
                    }
                }""",
        "Input Mapper capture result routing",
    )

    # Add visible capture prompts for the new Input Mapper targets.
    gui = replace_once(
        gui,
        """            Some(Target::RecordStop) => Some(tr!("Press the key or mouse button to stop recording.").to_owned()),
            None => None,""",
        """            Some(Target::RecordStop) => Some(tr!("Press the key or mouse button to stop recording.").to_owned()),
            Some(Target::InputMapFrom(_)) => Some("Press the physical source key or mouse button.".to_owned()),
            Some(Target::InputMapTo(_)) => Some("Press the replacement key or mouse button.".to_owned()),
            None => None,""",
        "Input Mapper capture prompts",
    )

    # Treat Input Mapper capture like every other pending binding when the user navigates away.
    cancel_capture = "Target::Draft | Target::Switch | Target::RecordStart | Target::RecordPause | Target::RecordStop"
    cancel_capture_with_mapper = cancel_capture + " | Target::InputMapFrom(_) | Target::InputMapTo(_)"
    if gui.count(cancel_capture) != 3:
        raise SystemExit(f"Expected three pending-capture cancellation guards, found {gui.count(cancel_capture)}.")
    gui = gui.replace(cancel_capture, cancel_capture_with_mapper)

    # Move the mapper and detected devices out of Settings; leave Automatic Backup in Settings.
    input_start = gui.find('        ui.add_space(14.0);\n        ui.heading("Input Mapper");')
    input_end_marker = "        self.hardware_panel(ui);"
    input_end = gui.find(input_end_marker, input_start)
    if input_start < 0 or input_end < 0:
        raise SystemExit("Could not find the Settings Input Mapper block to move.")
    input_end += len(input_end_marker)
    gui = gui[:input_start] + gui[input_end:]

    controls_method = """    fn controls(&mut self, ui: &mut Ui) {
        head(
            ui,
            "Controls",
            "Click a field, then press the physical key or mouse button you want to use.",
            600.0,
            |_| {},
        );
        egui::ScrollArea::vertical().id_salt("tempo-controls-scroll").auto_shrink(false).show(ui, |ui| {
            card(ui, |ui| {
                ui.heading("Input Mapper");
                ui.label(RichText::new("Remap a keyboard key or mouse button. The original input is blocked and the replacement follows its press and release while Roblox is focused.").color(MUTED));
                ui.add_space(10.0);
                if cfg!(windows) {
                    let binding = self.binding;
                    let capture_pending = binding.is_some_and(|target| matches!(target, Target::InputMapFrom(_) | Target::InputMapTo(_)));
                    let mut capture_request = None;
                    let mut remove_mapping = None;
                    let mut mapping_changed = false;
                    for (index, mapping) in self.saved.input_mappings.iter_mut().enumerate() {
                        ui.horizontal(|ui| {
                            mapping_changed |= ui.checkbox(&mut mapping.enabled, "On").changed();
                            let from_label = if binding == Some(Target::InputMapFrom(index)) { "Press a key or mouse button…" } else { mapping.from.as_str() };
                            if button(ui, Some(Icon::Keys), from_label, if binding == Some(Target::InputMapFrom(index)) { Kind::Primary } else { Kind::Plain }).clicked() {
                                capture_request = Some(Target::InputMapFrom(index));
                            }
                            ui.label("→");
                            let to_label = if binding == Some(Target::InputMapTo(index)) { "Press replacement…" } else { mapping.to.as_str() };
                            if button(ui, Some(Icon::Keys), to_label, if binding == Some(Target::InputMapTo(index)) { Kind::Primary } else { Kind::Plain }).clicked() {
                                capture_request = Some(Target::InputMapTo(index));
                            }
                            if !capture_pending && button(ui, None, "Remove", Kind::Quiet).clicked() {
                                remove_mapping = Some(index);
                            }
                        });
                    }
                    if let Some(index) = remove_mapping {
                        self.saved.input_mappings.remove(index);
                        mapping_changed = true;
                    }
                    if !capture_pending && button(ui, None, "Add Mapping", Kind::Primary).clicked() {
                        self.saved.input_mappings.push(InputMapping::default());
                        mapping_changed = true;
                    }
                    if mapping_changed { self.sync(); }
                    if let Some(target) = capture_request {
                        self.binding = Some(target);
                        self.engine.capture();
                    }
                    if capture_pending {
                        note(ui, Icon::Info, "Press the key or mouse button now. Press Escape to cancel.", MUTED);
                    }
                } else {
                    note(ui, Icon::Info, "Input Mapper is Windows-only. Your mappings are saved but are not applied on macOS or Linux.", MUTED);
                }
            });
            ui.add_space(14.0);
            self.hardware_panel(ui);
        });
    }

"""
    gui = replace_once(
        gui,
        """    fn settings_fields(&mut self, ui: &mut Ui, was: bool) {""",
        controls_method + """    fn settings_fields(&mut self, ui: &mut Ui, was: bool) {""",
        "Controls page implementation",
    )
    write(gui_path, gui)

    manifest_path = project / "Cargo.toml"
    manifest = read(manifest_path)
    updated = re.sub(r'(?m)^version\s*=\s*"[^"]+"\s*$', f'version = "{VERSION}"', manifest, count=1)
    if updated == manifest:
        raise SystemExit("Could not set the Tempo package version in Cargo.toml")
    write(manifest_path, updated)

    lock_path = project / "Cargo.lock"
    if lock_path.exists():
        lock = read(lock_path)
        updated = re.sub(
            r'(?ms)(\[\[package\]\]\nname = "zyroflow"\nversion = )"[^"]+"',
            rf'\g<1>"{VERSION}"',
            lock,
            count=1,
        )
        if updated == lock:
            raise SystemExit("Could not update the Tempo package entry in Cargo.lock")
        write(lock_path, updated)

    changelog_source_path = project / "src/changelog.rs"
    changelog_source = read(changelog_source_path)
    updated = re.sub(r'(?m)^pub const DISPLAY: &str = "[^"]+";$', f'pub const DISPLAY: &str = "{DISPLAY}";', changelog_source, count=1)
    if updated == changelog_source:
        raise SystemExit("Could not set the Tempo display version")
    write(changelog_source_path, updated)

    changelog_path = project / "changelog.json"
    history = json.loads(read(changelog_path))
    previous = [item for item in history.get("versions", []) if item.get("version") != VERSION]
    release = {
        "version": VERSION,
        "date": "2026-12-29",
        "changes": [
            "Shows an app-wide download prompt with a Download the new version of Tempo link when a newer release is available; older versions are never closed or force-updated.",
            "Fixed Mouse4/Mouse5 remapping and preserved swallowed physical button state until release.",
            "Moved Input Mapper to a dedicated Controls page with click-to-capture key and mouse fields.",
            "Fixed macro playback cancellation so stopping during a wait cannot continue into the next step.",
            "Added stable Discovery import tracking and an Already Imported state.",
            "Kept exact ordered step and timing comparisons for duplicate macro checks.",
            "Removed the Discovery statistics hero while keeping its requested heading and subtitle.",
            "Added rolling local backups and manual restore; API login tokens are excluded.",
            "Added Windows Input Mapper remaps that suppress original input and mirror press/release only while Roblox is focused.",
            "Kept .tempo and legacy .lore macro imports compatible.",
        ],
    }
    history["versions"] = [release] + previous
    write(changelog_path, json.dumps(history, indent=2, ensure_ascii=False) + "\n")

    checks = {
        "stop-aware wait": "if !rest(Instant::now() + *time, stop)",
        "stable Discovery source ID": "pub source_id: Option<u64>",
        "automatic backup": "fn automatic_backup(saved: &Saved)",
        "manual restore": "Restore Backup",
        "Input Mapper": "input_mappings: Vec<InputMapping>",
        "Controls page": "Page::Controls => self.controls(ui)",
        "click-to-capture fields": "Press a key or mouse button…",
        "explicit XBUTTON decoder": "fn mouse_button(message: usize, data: u32)",
        "remapped input state": "hook::remapped_down(index)",
        "Input Mapper capture prompts": "Press the physical source key or mouse button.",
        "Input Mapper replacement prompts": "Press the replacement key or mouse button.",
        "Input Mapper cancellation": "Target::InputMapFrom(_) | Target::InputMapTo(_)",
        "Already Imported state": "Already Imported",
    }
    combined = read(project / "src/macros.rs") + read(project / "src/gui.rs") + read(project / "src/engine.rs")
    missing = [label for label, fragment in checks.items() if fragment not in combined]
    if missing:
        raise SystemExit("Tempo 1.10 source verification failed: " + ", ".join(missing))

    print(f"Configured Tempo {DISPLAY} (semantic version {VERSION}) and applied the checked 1.10 source changes.")


if __name__ == "__main__":
    main()
