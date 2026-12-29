#!/usr/bin/env python3
"""Install reviewed Discord Rich Presence, Roblox detection and Windows system-tray behavior."""
from __future__ import annotations

import base64
import gzip
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 0 and source.count(new) == 1:
        return source
    if count != 1:
        raise SystemExit(f"Expected one {label} anchor, found {count}; refusing an unsafe partial edit.")
    return source.replace(old, new, 1)


def replace_expected(source: str, old: str, new: str, expected: int, label: str) -> str:
    count = source.count(old)
    if count == 0 and source.count(new) == expected:
        return source
    if count != expected:
        raise SystemExit(f"Expected {expected} {label} anchors, found {count}; refusing an unsafe partial edit.")
    return source.replace(old, new)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: apply-discord-presence.py <extracted Tempo project directory>")

    project = Path(sys.argv[1]).resolve()
    discord_path = project / "src/discord.rs"
    gui_path = project / "src/gui.rs"
    engine_path = project / "src/engine.rs"
    source_path = ROOT / "discord-presence.rs.gz.b64"
    for required in (project / "Cargo.toml", discord_path, gui_path, engine_path, source_path):
        if not required.is_file():
            raise SystemExit(f"Required Rich Presence source file is missing: {required}")

    try:
        encoded = source_path.read_text(encoding="ascii").strip()
        discord_source = gzip.decompress(base64.b64decode(encoded, validate=True)).decode("utf-8")
    except Exception as exc:
        raise SystemExit(f"The bundled Discord Rich Presence source is corrupt: {exc}")
    required_source = [
        'option_env!("ZYROFLOW_DISCORD_APP_ID")',
        '"details": experience',
        '"state": "Made by ZyroRBX"',
        '"large_image": "tempo_logo"',
        '"buttons": [',
        '"label": "Download Tempo"',
        '"label": "Join Zyro Central"',
        "fn active_place_id_in_log(log: &str)",
        "fn resolve_experience_name(place_id: u64)",
        '"Playing a Roblox game"',
        '"Using Tempo"',
    ]
    missing = [fragment for fragment in required_source if fragment not in discord_source]
    if missing:
        raise SystemExit("Discord Rich Presence source is incomplete: " + ", ".join(missing))
    discord_path.write_text(discord_source, encoding="utf-8", newline="\n")

    gui = gui_path.read_text(encoding="utf-8")
    gui = replace_once(
        gui,
        """        let on = self.saved.macros.iter().filter(|m| m.enabled).count();
        self.discord.show(self.saved.discord.then_some((on, self.saved.macros.len())));""",
        """        self.discord.show(self.saved.discord);""",
        "Discord activity status wiring",
    )
    gui = replace_once(
        gui,
        '''            let rect = line(ui, card, 2, tr!("Discord status"), tr!("Shows Tempo on your Discord profile, with how many macros are on."), 76.0);''',
        '''            let rect = line(ui, card, 2, tr!("Discord status"), tr!("Shows Tempo and your current Roblox experience on your Discord profile."), 76.0);''',
        "Discord status setting description",
    )

    # Enable the existing tray implementation for fresh Windows profiles. Per-account saved settings remain authoritative.
    gui = replace_expected(
        gui,
        "            tray: false,",
        "            tray: cfg!(windows),",
        2,
        "Windows system-tray defaults",
    )
    gui = replace_once(
        gui,
        '''                let rect = line(ui, card, 6, tr!("Close to system tray"), tr!("Keeps your macros on after the window is closed."), 76.0);''',
        '''                let rect = line(ui, card, 6, tr!("Minimize or close to system tray"), tr!("Minimizing or closing hides Tempo from the taskbar; use its tray icon to reopen or quit."), 76.0);''',
        "system-tray setting explanation",
    )
    gui = replace_once(
        gui,
        '''                toggle_at(ui, switch(rect), Id::new("tray"), &mut self.saved.tray, tr!("Close to system tray"));''',
        '''                toggle_at(ui, switch(rect), Id::new("tray"), &mut self.saved.tray, tr!("Minimize or close to system tray"));''',
        "system-tray toggle accessible label",
    )

    # Minimize and Close both leave Tempo running in the notification area, not on the taskbar.
    gui = replace_once(
        gui,
        """        let to_tray = self.saved.tray && self.shot.is_none() && !tray::quitting() && !tray::hidden();
        if to_tray && ctx.input(|i| i.viewport().close_requested()) && tray::hide() {
            ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
            // Nothing is saved while the window is hidden, so it is saved now.
            if let Some(storage) = frame.storage_mut() {
                eframe::App::save(self, storage);
                storage.flush();
            }
        }""",
        """        let close_requested = ctx.input(|i| i.viewport().close_requested());
        let minimized = ctx.input(|i| i.viewport().minimized == Some(true));
        let to_tray = should_hide_to_tray(self.saved.tray, self.shot.is_some(), tray::quitting(), tray::hidden(), close_requested, minimized);
        if to_tray && tray::hide() {
            if close_requested {
                ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
            }
            // Nothing is saved while the window is hidden, so it is saved now.
            if let Some(storage) = frame.storage_mut() {
                eframe::App::save(self, storage);
                storage.flush();
            }
        }""",
        "minimize and close to system tray behavior",
    )

    gui = replace_once(
        gui,
        """impl eframe::App for App {
    fn update(&mut self, ctx: &egui::Context, frame: &mut eframe::Frame) {""",
        """fn should_hide_to_tray(enabled: bool, is_shot: bool, quitting: bool, hidden: bool, close_requested: bool, minimized: bool) -> bool {
    enabled && !is_shot && !quitting && !hidden && (close_requested || minimized)
}

impl eframe::App for App {
    fn update(&mut self, ctx: &egui::Context, frame: &mut eframe::Frame) {""",
        "tray visibility decision helper",
    )
    gui = replace_once(
        gui,
        """#[cfg(test)]
mod tests {
    use super::*;
""",
        """#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn minimizing_or_closing_hides_to_tray_only_when_enabled() {
        assert!(should_hide_to_tray(true, false, false, false, false, true));
        assert!(should_hide_to_tray(true, false, false, false, true, false));
        assert!(!should_hide_to_tray(false, false, false, false, false, true));
        assert!(!should_hide_to_tray(true, true, false, false, false, true));
        assert!(!should_hide_to_tray(true, false, true, false, false, true));
        assert!(!should_hide_to_tray(true, false, false, true, false, true));
        assert!(!should_hide_to_tray(true, false, false, false, false, false));
    }
""",
        "tray behavior regression tests",
    )
    gui_path.write_text(gui, encoding="utf-8", newline="\n")


    # Toggle mode must remember the user's requested state while a global pause stops its worker.
    engine = engine_path.read_text(encoding="utf-8")
    engine = replace_once(
        engine,
        """    on: bool,
    was_down: bool,
    stop: Arc<StopSignal>,""",
        """    on: bool,
    toggled: bool,
    was_down: bool,
    stop: Arc<StopSignal>,""",
        "per-macro Toggle intent state",
    )
    engine = replace_once(
        engine,
        """            on: m.enabled || switch.is_none(),
            was_down: false,""",
        """            on: m.enabled || switch.is_none(),
            toggled: false,
            was_down: false,""",
        "initial Toggle intent",
    )
    engine = replace_once(
        engine,
        """            if !slot.on {
                slot.was_down = slot.trigger.is_some_and(is_down);
                slot.snap = slot.snap.take().map(|snap| Snap::new(snap.keys));
                continue;
            }""",
        """            if !slot.on {
                slot.was_down = slot.trigger.is_some_and(is_down);
                slot.toggled = false;
                slot.snap = slot.snap.take().map(|snap| Snap::new(snap.keys));
                continue;
            }""",
        "reset Toggle intent when disabled",
    )
    engine = replace_once(
        engine,
        """                Mode::Toggle if pressed && busy => slot.stop.stop(),
                Mode::Toggle if pressed => slot.start(&shared),""",
        """                Mode::Toggle if pressed => {
                    slot.toggled = !slot.toggled;
                    if slot.toggled && !busy {
                        slot.start(&shared);
                    } else if !slot.toggled {
                        slot.stop.stop();
                    }
                }
                Mode::Toggle if slot.toggled && !busy => slot.start(&shared),""",
        "Toggle start/stop and resume behavior",
    )
    engine = replace_once(
        engine,
        """        /// Left and right Ctrl are taken as the key that starts a macro, and a macro on each fires: one held, one""",
        """        #[test]
        fn a_toggled_macro_resumes_after_the_master_switch_is_paused() {
            use crate::engine::Engine;
            use crate::macros::{Macro, Mode, Step};
            let _turn = TURN.lock();
            let settle = || std::thread::sleep(std::time::Duration::from_millis(100));
            let side = |message| unsafe {
                pointer(0, message, &Pointer { x: 0, y: 0, data: 1 << 16, flags: 0, time: 0, extra: 0 } as *const Pointer as isize)
            };
            let engine = Engine::start();
            engine.set_macros(vec![Macro {
                name: "Toggle pause-resume regression".into(),
                trigger: "Mouse4".into(),
                mode: Mode::Toggle,
                enabled: true,
                steps: vec![Step::Wait(60_000)],
                ..Macro::default()
            }]);
            engine.set_on(true);
            settle();
            side(0x20B);
            settle();
            let fired = || engine.shared.fired.load(Relaxed);
            let first = fired();
            side(0x20C);
            settle();
            engine.set_on(false);
            settle();
            let paused = fired();
            engine.set_on(true);
            settle();
            let resumed = fired();
            side(0x20B);
            settle();
            let stopped = fired();
            engine.set_on(false);
            side(0x20C);
            assert_eq!(first, 1);
            assert_eq!(paused, first, "pausing must stop the current worker");
            assert!(resumed > paused, "a Toggle macro must resume without a second trigger press");
            assert_eq!(stopped, resumed, "pressing the Toggle trigger again must stop the resumed run");
        }

        #[test]
        fn a_hold_macro_restarts_after_its_trigger_is_released_and_pressed_again() {
            use crate::engine::Engine;
            use crate::macros::{Macro, Mode, Step};
            let _turn = TURN.lock();
            let settle = || std::thread::sleep(std::time::Duration::from_millis(100));
            let side = |message| unsafe {
                pointer(0, message, &Pointer { x: 0, y: 0, data: 1 << 16, flags: 0, time: 0, extra: 0 } as *const Pointer as isize)
            };
            let engine = Engine::start();
            engine.set_macros(vec![Macro {
                name: "Infinite Slides Hold release regression".into(),
                trigger: "Mouse4".into(),
                mode: Mode::Hold,
                enabled: true,
                steps: vec![Step::Wait(60_000)],
                ..Macro::default()
            }]);
            engine.set_on(true);
            settle();
            let fired = || engine.shared.fired.load(Relaxed);
            side(0x20B);
            settle();
            let first = fired();
            side(0x20C);
            settle();
            let after_release = fired();
            side(0x20B);
            settle();
            let after_repress = fired();
            side(0x20C);
            settle();
            engine.set_on(false);
            assert_eq!(first, 1);
            assert_eq!(after_release, first, "releasing the Hold trigger must stop its active run");
            assert!(after_repress > after_release, "pressing the Hold trigger again must start a new run");
        }

        /// Left and right Ctrl are taken as the key that starts a macro, and a macro on each fires: one""",
        "Toggle pause/resume regression test",
    )
    engine_path.write_text(engine, encoding="utf-8", newline="\n")

    
    final_discord = discord_path.read_text(encoding="utf-8")
    final_gui = gui_path.read_text(encoding="utf-8")
    final_engine = engine_path.read_text(encoding="utf-8")
    checks = {
        "experience title": '"details": experience',
        "creator attribution": '"state": "Made by ZyroRBX"',
        "Tempo artwork": '"large_image": "tempo_logo"',
        "Download button": '"label": "Download Tempo"',
        "Zyro Central button": '"label": "Join Zyro Central"',
        "Roblox place detection": "fn active_place_id_in_log(log: &str)",
        "Roblox experience lookup": "fn resolve_experience_name(place_id: u64)",
        "Discord status setting wiring": "self.discord.show(self.saved.discord);",
        "Discord status setting copy": "your current Roblox experience on your Discord profile",
        "Windows tray enabled by default": "tray: cfg!(windows),",
        "tray icon can hide and restore Tempo": "tray::hide()",
        "tray icon can remove itself on exit": "tray::leave()",
        "minimize detection": "i.viewport().minimized == Some(true)",
        "minimize and close routing": "close_requested || minimized",
        "tray behavior regression test": "fn minimizing_or_closing_hides_to_tray_only_when_enabled()",
        "tray setting explains taskbar behavior": "Minimizing or closing hides Tempo from the taskbar",
        "tray toggle label matches its behavior": "tr!(\"Minimize or close to system tray\")",
        "Toggle remembers its requested state": "toggled: bool,",
        "Toggle resumes after a global pause": "Mode::Toggle if slot.toggled && !busy => slot.start(&shared),",
        "Toggle pause/resume regression test": "fn a_toggled_macro_resumes_after_the_master_switch_is_paused()",
        "Infinite Slides Hold release/repress regression test": "fn a_hold_macro_restarts_after_its_trigger_is_released_and_pressed_again()",
    }
    joined = final_discord + final_gui + final_engine
    failed = [label for label, fragment in checks.items() if fragment not in joined]
    if final_gui.count("            tray: cfg!(windows),") != 2:
        failed.append("both tray defaults")
    if failed:
        raise SystemExit("Discord/tray source verification failed: " + ", ".join(failed))
    print("Installed Discord Rich Presence, Roblox detection, Windows tray behavior, Toggle resume fix and Hold release/repress regression tests; all source anchors verified.")


if __name__ == "__main__":
    main()
