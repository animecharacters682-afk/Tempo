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
    source_path = ROOT / "discord-presence.rs.gz.b64"
    for required in (project / "Cargo.toml", discord_path, gui_path, source_path):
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

    final_discord = discord_path.read_text(encoding="utf-8")
    final_gui = gui_path.read_text(encoding="utf-8")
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
    }
    joined = final_discord + final_gui
    failed = [label for label, fragment in checks.items() if fragment not in joined]
    if final_gui.count("            tray: cfg!(windows),") != 2:
        failed.append("both tray defaults")
    if failed:
        raise SystemExit("Discord/tray source verification failed: " + ", ".join(failed))
    print("Installed Discord Rich Presence, Roblox detection and Windows tray minimize/close behavior; all source anchors verified.")


if __name__ == "__main__":
    main()
