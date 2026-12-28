#!/usr/bin/env python3
"""Apply the reviewed Tempo 1.10 source changes and set release metadata."""
from __future__ import annotations

import json
import os
import re
import sys
import time
from pathlib import Path

VERSION = "1.10.0"
DISPLAY = "1.10"
ROOT = Path(__file__).resolve().parent


def read(path: Path) -> str:
    if not path.is_file():
        raise SystemExit(f"Required Tempo 1.10 file is missing: {path}")
    return path.read_text(encoding="utf-8")


def write(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8", newline="\n")


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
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
        """                Act::Wait(time) => {
                    rest(Instant::now() + time, stop);
                }""",
        """                Act::Wait(time) => {
                    if !rest(Instant::now() + time, stop) {
                        break 'run;
                    }
                }""",
        "stop-aware macro wait",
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
        "let added = m.id.is_some_and(|source| self.saved.macros.iter().any(|mine| mine.source_id == Some(source)));",
    )

    # Guard the add path too, so repeated clicks cannot create duplicate local entries.
    gui = replace_once(
        gui,
        """    fn add(&mut self, ctx: &egui::Context, m: Macro) {
        sound::download();""",
        """    fn add(&mut self, ctx: &egui::Context, m: Macro) {
        let source_id = m.id;
        if source_id.is_some_and(|source| self.saved.macros.iter().any(|mine| mine.source_id == Some(source))) {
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
        "date": "2026-12-28",
        "changes": [
            "Fixed macro playback cancellation so stopping during a wait cannot continue into the next step.",
            "Added stable Discovery import tracking and an Already Imported state.",
            "Kept exact ordered step and timing comparisons for duplicate macro checks.",
            "Removed the Discovery statistics hero while keeping its requested heading and subtitle.",
            "Added rolling local backups and manual restore; API login tokens are excluded.",
            "Kept .tempo and legacy .lore macro imports compatible.",
        ],
    }
    history["versions"] = [release] + previous
    write(changelog_path, json.dumps(history, indent=2, ensure_ascii=False) + "\n")

    checks = {
        "stop-aware wait": "if !rest(Instant::now() + time, stop)",
        "stable Discovery source ID": "pub source_id: Option<u64>",
        "automatic backup": "fn automatic_backup(saved: &Saved)",
        "manual restore": "Restore Backup",
        "Already Imported state": "Already Imported",
    }
    combined = read(project / "src/macros.rs") + read(project / "src/gui.rs") + read(project / "src/engine.rs")
    missing = [label for label, fragment in checks.items() if fragment not in combined]
    if missing:
        raise SystemExit("Tempo 1.10 source verification failed: " + ", ".join(missing))

    print(f"Configured Tempo {DISPLAY} (semantic version {VERSION}) and applied the checked 1.10 source changes.")


if __name__ == "__main__":
    main()
