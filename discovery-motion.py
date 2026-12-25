#!/usr/bin/env python3
"""Polish ZyroFlow Discovery motion, stats visibility, and live count updates."""
from pathlib import Path
import argparse


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


def write(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8", newline="\n")


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 1:
        return source.replace(old, new, 1)
    if count == 0 and new in source:
        return source
    raise SystemExit(f"Expected one patch point for {label}, found {count}; source left unchanged.")


def patch_gui(path: Path) -> None:
    source = read(path)

    source = replace_once(
        source,
        'let tile_size = vec2((width - GAP * (columns - 1) as f32) / columns as f32, 76.0);',
        'let tile_size = vec2((width - GAP * (columns - 1) as f32) / columns as f32, 94.0);',
        "Discovery tile height",
    )

    old_grid = '''                let home = vec2((n % columns) as f32 * (tile_size.x + GAP), (n / columns) as f32 * (tile_size.y + GAP));
                let at = vec2(slide(ui.ctx(), key.with("x"), home.x, home.x), slide(ui.ctx(), key.with("y"), home.y, home.y));
                let added = self.saved.macros.iter().any(|mine| mine.name == m.name && mine.author == m.author);
                let face = self.faces.of(ui.ctx(), &self.reply, &m.author, &m.avatar);
                let (added_now, opened) =
                    with_trail(ui, (at - home) * 0.25, |ui| tile(ui, Rect::from_min_size(area.min + at, tile_size), key, m, added, face));
'''
    new_grid = '''                let home = vec2((n % columns) as f32 * (tile_size.x + GAP), (n / columns) as f32 * (tile_size.y + GAP));
                // New cards ease upward and fade in. Existing cards glide to their new grid position after a search,
                // filter or resize. The reduced-motion setting turns the entrance into a static placement.
                let at = vec2(slide(ui.ctx(), key.with("x"), home.x, home.x), slide(ui.ctx(), key.with("y"), home.y + 16.0, home.y));
                let entered_at = ui.ctx().data_mut(|data| *data.get_temp_mut_or(key.with("market-entered-at"), now));
                let stagger = (n as f64 * 0.035).min(0.35);
                let opacity = if calm() { 1.0 } else { ease_out(((now - entered_at - stagger).max(0.0) / 0.24) as f32) };
                if opacity < 1.0 {
                    ui.ctx().request_repaint();
                }
                let added = self.saved.macros.iter().any(|mine| mine.name == m.name && mine.author == m.author);
                let face = self.faces.of(ui.ctx(), &self.reply, &m.author, &m.avatar);
                let (added_now, opened) = ui.scope(|ui| {
                    ui.multiply_opacity(opacity);
                    with_trail(ui, (at - home) * 0.25, |ui| tile(ui, Rect::from_min_size(area.min + at, tile_size), key, m, added, face))
                }).inner;
'''
    source = replace_once(source, old_grid, new_grid, "Discovery card entrance animation")

    old_published = '''                Reply::Published(Ok(m)) => {
                    self.say(ctx, tr!("Published {name}. It is in Discovery for everyone now.", name = m.name), false);
                }
'''
    new_published = '''                Reply::Published(Ok(m)) => {
                    if let Some(existing) = self.directory.iter_mut().find(|item| item.id == m.id) {
                        *existing = m.clone();
                    } else {
                        self.directory.push(m.clone());
                    }
                    self.say(ctx, tr!("Published {name}. It is in Discovery for everyone now.", name = m.name), false);
                }
'''
    source = replace_once(source, old_published, new_published, "published macro refresh")

    old_download = '''                Reply::Downloaded(id, Ok(count)) => {
                    if let Some(m) = self.directory.iter_mut().find(|m| m.id == Some(id)) {
                        m.downloads = count;
                    }
                }
'''
    new_download = '''                Reply::Downloaded(id, Ok(count)) => {
                    if let Some(m) = self.directory.iter_mut().find(|m| m.id == Some(id)) {
                        m.downloads = count;
                    }
                    if let Some((m, _)) = &mut self.detail {
                        if m.id == Some(id) {
                            m.downloads = count;
                        }
                    }
                }
'''
    source = replace_once(source, old_download, new_download, "download count synchronization")

    write(path, source)


def patch_tiles(path: Path) -> None:
    source = read(path)

    source = replace_once(
        source,
        '    let lift = if calm() { 0.0 } else { 3.0 };',
        '    let lift = if calm() { 0.0 } else { 5.0 };',
        "Discovery hover lift",
    )

    old_glow = '''    if m.verified && hover > 0.0 {
        let glow = egui::epaint::Shadow { offset: [0, 1], blur: 14, spread: 1, color: VIOLET.gamma_multiply(0.75 * hover) };
        ui.painter().add(glow.as_shape(rect, 14.0));
    }
'''
    new_glow = '''    if hover > 0.015 {
        let strength = if m.verified { 0.48 } else { 0.30 };
        let glow = egui::epaint::Shadow {
            offset: [0, 2],
            blur: 18,
            spread: 1,
            color: Color32::from_rgb(48, 142, 255).gamma_multiply(strength * hover),
        };
        ui.painter().add(glow.as_shape(rect, 14.0));
    }
'''
    source = replace_once(source, old_glow, new_glow, "Discovery hover glow")

    old_edge = '''    let edge = if m.verified { LINE.lerp_to_gamma(VIOLET, hover) } else { LINE.lerp_to_gamma(MUTED, 0.6 * hover) };
    let edge = edge.lerp_to_gamma(MUTED, 4.0 * have * (1.0 - have));
'''
    new_edge = '''    let edge = LINE.lerp_to_gamma(Color32::from_rgb(72, 160, 255), 0.82 * hover);
    let edge = edge.lerp_to_gamma(MUTED, 4.0 * have * (1.0 - have));
'''
    source = replace_once(source, old_edge, new_edge, "Discovery hover edge")

    old_stats = '''    // How many players have added it, for one that players published.
    if m.id.is_some() {
        let at = author.right_center() + vec2(if m.verified { 34.0 } else { 16.0 }, 0.0);
        if words.clip_rect().contains(at + vec2(8.0, 0.0)) {
            paint_icon(&ui, at, Icon::Download, MUTED, 1.0);
        }
        words.text(at + vec2(11.0, 0.0), Align2::LEFT_CENTER, short(m.downloads), FontId::proportional(12.5), MUTED);
    }
'''
    new_stats = '''    // Discovery stats stay visible on every published card, not hidden in the detail screen.
    if m.id.is_some() {
        let stats_y = rect.bottom() - 11.0;
        let download_icon = pos2(badge.right() + 8.0, stats_y);
        paint_icon(&ui, download_icon, Icon::Download, MUTED, 1.0);
        let download_text = words.text(
            pos2(download_icon.x + 10.0, stats_y),
            Align2::LEFT_CENTER,
            format!("{} downloads", short(m.downloads)),
            FontId::proportional(11.5),
            MUTED,
        );
        words.text(
            download_text.right_center() + vec2(10.0, 0.0),
            Align2::LEFT_CENTER,
            format!("{} likes", short(m.likes)),
            FontId::proportional(11.5),
            MUTED,
        );
    }
'''
    source = replace_once(source, old_stats, new_stats, "Discovery download and like stats")

    old_accessibility = '    let by = if m.id.is_some() { tr!("{by}, {downloads} downloads", downloads = m.downloads, by) } else { by };\n'
    new_accessibility = '    let by = if m.id.is_some() { tr!("{by}, {downloads} downloads, {likes} likes", downloads = m.downloads, likes = m.likes, by) } else { by };\n'
    source = replace_once(source, old_accessibility, new_accessibility, "Discovery screen-reader stats")

    write(path, source)


def patch_macros(path: Path) -> None:
    source = read(path)
    old_mapping = '''            (m.id, m.downloads, m.updated) = (other.id, other.downloads, other.updated);
'''
    new_mapping = '''            (m.id, m.downloads, m.updated, m.likes, m.liked_by_me, m.discovery_pinned) = (
                other.id, other.downloads, other.updated, other.likes, other.liked_by_me, other.discovery_pinned
            );
'''
    source = replace_once(source, old_mapping, new_mapping, "bundled Discovery metadata")

    old_test = '''        let copy = Macro { id: Some(7), downloads: 3, author: "pirxcy".into(), name: "Renamed".into(), ..bundled().remove(1) };
'''
    new_test = '''        let copy = Macro {
            id: Some(7),
            downloads: 3,
            likes: 11,
            liked_by_me: true,
            discovery_pinned: true,
            author: "pirxcy".into(),
            name: "Renamed".into(),
            ..bundled().remove(1)
        };
'''
    source = replace_once(source, old_test, new_test, "bundled metadata test fixture")

    old_assert = '''        assert_eq!((list[1].id, list[1].downloads, list[1].author.as_str()), (Some(7), 3, "ZyroFlow"));
'''
    new_assert = '''        assert_eq!(
            (list[1].id, list[1].downloads, list[1].likes, list[1].liked_by_me, list[1].discovery_pinned, list[1].author.as_str()),
            (Some(7), 3, 11, true, true, "ZyroFlow")
        );
'''
    source = replace_once(source, old_assert, new_assert, "bundled metadata regression assertion")
    write(path, source)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("project_path", nargs="?", default="workspace/ZyroFlow")
    root = Path(parser.parse_args().project_path)
    gui_path = root / "src/gui.rs"
    macros_path = root / "src/macros.rs"
    if not gui_path.is_file() or not macros_path.is_file():
        raise SystemExit("Could not find ZyroFlow's GUI or macro source; refusing to patch an unknown source pack.")
    patch_gui(gui_path)
    patch_tiles(gui_path)
    patch_macros(macros_path)
    result = read(gui_path)
    macro_source = read(macros_path)
    required = [
        'key.with("market-entered-at")',
        'self.directory.push(m.clone());',
        'm.downloads = count;',
        'format!("{} downloads", short(m.downloads))',
        'format!("{} likes", short(m.likes))',
    ]
    missing = [item for item in required if item not in result]
    macro_required = [
        "other.likes, other.liked_by_me, other.discovery_pinned",
        "list[1].likes",
        "list[1].liked_by_me",
    ]
    missing.extend(item for item in macro_required if item not in macro_source)
    if missing:
        raise SystemExit("Discovery patch verification failed: " + ", ".join(missing))
    print("Applied animated Discovery cards, visible download/like stats, and immediate publish/download count updates.")


if __name__ == "__main__":
    main()
