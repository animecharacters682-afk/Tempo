#!/usr/bin/env python3
"""Apply the first-run Rivals settings onboarding flow to the desktop source."""
from __future__ import annotations

import argparse
from pathlib import Path


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count != 1:
        raise SystemExit(f"Expected exactly one {label} anchor, found {count}.")
    return source.replace(old, new, 1)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("project", type=Path)
    args = parser.parse_args()
    gui_path = args.project / "src" / "gui.rs"
    if not gui_path.is_file():
        raise SystemExit(f"Tempo GUI source not found: {gui_path}")
    source = gui_path.read_text(encoding="utf-8")

    start = source.find("    fn settings(&mut self, ui: &mut Ui) {")
    end = source.find("    fn settings_fields(&mut self, ui: &mut Ui, was: bool) {", start)
    if start < 0 or end < 0:
        raise SystemExit("Could not locate the Settings page and fields functions.")

    settings = '''    fn settings(&mut self, ui: &mut Ui) {
        let was = self.ready();
        if !was {
            // First-run setup is deliberately limited to one task: import the player's Rivals controls.
            head(
                ui,
                tr!("Connect your Rivals settings"),
                tr!("Paste the code you copied from Roblox Rivals. Tempo opens Discovery after it is accepted."),
                600.0,
                |_| {},
            );
            egui::ScrollArea::vertical().id_salt("settings fields").auto_shrink(false).show(ui, |ui| self.settings_fields(ui, false));
            return;
        }

        let about = "Manage the controls imported from Rivals, your Discord connection and app preferences.";
        head(ui, "Setup & Settings", about, 600.0, |ui| {
            // A code that has been read is kept out of sight, as it is long and nobody else's to see.
            if button(ui, Some(Icon::Paste), tr!("Paste your code"), Kind::Plain).clicked() {
                ui.memory_mut(|memory| memory.surrender_focus(code_id()));
                ui.ctx().send_viewport_cmd(egui::ViewportCommand::RequestPaste);
            }
            if self.code_open && button(ui, Some(Icon::Edit), tr!("Hide code"), Kind::Quiet).clicked() {
                self.code_open = false;
            } else if !self.code_open && button(ui, Some(Icon::Edit), tr!("Edit code"), Kind::Quiet).clicked() {
                self.code_open = true;
            }
            ui.label(RichText::new(format!("Tempo {}", changelog::DISPLAY)).small().color(MUTED));
        });
        egui::ScrollArea::vertical().id_salt("settings fields").auto_shrink(false).show(ui, |ui| self.settings_fields(ui, true));
    }

'''
    source = source[:start] + settings + source[end:]

    source = replace_once(
        source,
        '                if !was && self.ready() {\n                    self.say(ui.ctx(), tr!("Key binds read. You can add macros now."), false);\n                }',
        '                if !was && self.ready() {\n                    self.open(ui.ctx(), Page::Market);\n                    self.say(ui.ctx(), tr!("Key binds read. Discovery is ready."), false);\n                    return;\n                }',
        "first-run success navigation",
    )
    source = replace_once(
        source,
        '            ui.add(edit.hint_text(tr!("Paste your settings code here")).margin(Margin::same(12)))',
        '            ui.add(edit.hint_text(tr!("Paste your Rivals settings code here")).margin(Margin::same(12)))',
        "Rivals settings-code input hint",
    )
    source = replace_once(
        source,
        '        ui.add_space(8.0);\n        self.preferences(ui);',
        '        if !was {\n            // Keep preferences, hardware controls and the imported keybind list out of the first-run screen.\n            return;\n        }\n        ui.add_space(8.0);\n        self.preferences(ui);',
        "first-run settings-only return",
    )

    source = replace_once(
        source,
        '                self.sync();\n                sound::success();\n                self.say(ctx, if was { tr!("Key binds read again.") } else { tr!("Key binds read. You can add macros now.") }, false);',
        '                self.sync();\n                sound::success();\n                if !was && self.ready() {\n                    self.open(ctx, Page::Market);\n                    self.say(ctx, tr!("Key binds read. Discovery is ready."), false);\n                } else {\n                    self.say(ctx, if was { tr!("Key binds read again.") } else { tr!("Key binds read. You can add macros now.") }, false);\n                }',
        "clipboard-paste success navigation",
    )

    gui_path.write_text(source, encoding="utf-8", newline="\n")
    print("Applied first-run Rivals settings-only setup and automatic Discovery navigation.")


if __name__ == "__main__":
    main()
