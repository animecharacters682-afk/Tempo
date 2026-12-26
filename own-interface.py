#!/usr/bin/env python3
"""Give ZyroFlow a distinct workspace shell, Discovery page and visible motion."""
from pathlib import Path
import argparse
import json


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


def replace_any_once(source: str, olds: tuple[str, ...], new: str, label: str) -> str:
    if new in source:
        return source
    matches = [old for old in olds if source.count(old) == 1]
    if len(matches) != 1:
        raise SystemExit(f"Expected one supported source variant for {label}, found {len(matches)}; source left unchanged.")
    return source.replace(matches[0], new, 1)


def replace_region(source: str, start: str, end: str, replacement: str, label: str) -> str:
    a = source.find(start)
    b = source.find(end, a + len(start)) if a >= 0 else -1
    if a < 0 or b < 0:
        if replacement in source:
            return source
        raise SystemExit(f"Could not find the {label} section; source left unchanged.")
    return source[:a] + replacement + source[b:]


def sync_locales(root: Path) -> None:
    additions = {
        "RIVALS MACRO STUDIO": "RIVALS MACRO STUDIO",
        "Your macros, made simple.": "Your macros, made simple.",
        "ZYROFLOW / DISCOVERY": "ZYROFLOW / DISCOVERY",
        "Find your next macro.": "Find your next macro.",
        "Macros made by the Rivals community.": "Macros made by the Rivals community.",
        "MACROS": "MACROS",
        "DOWNLOADS": "DOWNLOADS",
        "LIKES": "LIKES",
        "Motion effects": "Motion effects",
        "Controls page transitions and interface animations.": "Controls page transitions and interface animations.",
        "Follow system": "Follow system",
        "Always on": "Always on",
        "Reduced": "Reduced",
        "WORKSPACE": "WORKSPACE",
        "PREFERENCES": "PREFERENCES",
        "YOUR APP": "YOUR APP",
        "Explore macros": "Explore macros",
        "Browse community macros from Rivals players.": "Browse community macros from Rivals players.",
        "Downloads: {count}": "Downloads: {count}",
        "Likes: {count}": "Likes: {count}",
    }
    directory = root / "assets/lang"
    if not directory.is_dir():
        raise SystemExit("Missing assets/lang; refusing to build a partly translated interface.")
    for path in directory.glob("*.json"):
        data = json.loads(read(path))
        if not isinstance(data, dict):
            raise SystemExit(f"Locale file is not a JSON object: {path.name}")
        changed = False
        for key, fallback in additions.items():
            if key not in data:
                data[key] = fallback
                changed = True
        if changed:
            write(path, json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def patch_sidebar(source: str) -> str:
    sidebar = r'''    /// A compact command strip that makes every workspace page read as part of ZyroFlow.
    fn workspace_header(&self, ui: &mut Ui) {
        let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 42.0), Sense::hover());
        ui.painter().text(rect.left_center(), Align2::LEFT_CENTER, "ZYROFLOW", FontId::proportional(11.0), VIOLET);
        ui.painter().circle_filled(rect.left_center() + vec2(74.0, 0.0), 2.0, LINE);
        let current = Page::tabs().iter().find(|(page, _, _)| *page == self.page).map_or("Workspace", |(_, _, label)| *label);
        ui.painter().text(rect.left_center() + vec2(87.0, 0.0), Align2::LEFT_CENTER, current, FontId::proportional(12.5), MUTED);
        let linked = self.saved.login.is_some();
        let pill = Rect::from_min_size(pos2(rect.right() - 144.0, rect.center().y - 13.0), vec2(88.0, 26.0));
        ui.painter().rect_filled(pill, 13.0, if linked { DOCK_ACTIVE } else { CARD });
        ui.painter().circle_filled(pill.left_center() + vec2(12.0, 0.0), 3.0, if linked { VIOLET } else { MUTED });
        ui.painter().text(pill.left_center() + vec2(22.0, 0.0), Align2::LEFT_CENTER, if linked { "CONNECTED" } else { "LOCAL MODE" }, FontId::proportional(8.5), INK);
        let version = Rect::from_min_size(pos2(rect.right() - 46.0, rect.center().y - 13.0), vec2(42.0, 26.0));
        ui.painter().rect_filled(version, 8.0, RAISED);
        ui.painter().text(version.center(), Align2::CENTER_CENTER, changelog::DISPLAY, FontId::proportional(9.0), MUTED);
        ui.painter().line_segment([rect.left_bottom() + vec2(0.0, -1.0), rect.right_bottom() + vec2(0.0, -1.0)], Stroke::new(1.0_f32, LINE));
        ui.add_space(8.0);
    }

    /// The ZyroFlow workspace rail: an identity panel, grouped navigation and a live playback card.
    fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        let width = ui.available_width();
        let (identity, _) = ui.allocate_exact_size(vec2(width, 76.0), Sense::hover());
        ui.painter().rect_filled(identity, 14.0, CARD);
        ui.painter().rect_stroke(identity, 14.0, Stroke::new(1.0_f32, LINE), StrokeKind::Inside);
        let mark = Rect::from_center_size(identity.left_center() + vec2(28.0, 0.0), Vec2::splat(42.0));
        paint_mark(ui.painter(), mark, t, 1.0, None);
        ui.painter().text(identity.left_center() + vec2(57.0, -8.0), Align2::LEFT_CENTER, "ZYROFLOW", FontId::proportional(16.0), INK);
        ui.painter().text(identity.left_center() + vec2(57.0, 13.0), Align2::LEFT_CENTER, tr!("RIVALS MACRO STUDIO"), FontId::proportional(9.5), MUTED);

        ui.add_space(20.0);
        ui.label(RichText::new(tr!("WORKSPACE")).size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        let pages = Page::tabs();
        for index in [0usize, 1usize, 2usize] {
            let (page, icon, label) = pages[index];
            let (rect, _) = ui.allocate_exact_size(vec2(width, 43.0), Sense::hover());
            let id = Id::new(("zyroflow-own-rail", index));
            let response = ui.interact(rect, id, Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked() { self.open(ui.ctx(), page); }
            let selected = self.page == page;
            let active = if calm() { f32::from(selected) } else { glide(ui.ctx(), id.with("active"), f32::from(selected), f32::from(selected)) };
            let hover = if calm() { f32::from(response.hovered()) } else { glide(ui.ctx(), id.with("hover"), 0.0, f32::from(response.hovered())) };
            let fill = CHROME.lerp_to_gamma(Color32::from_rgb(17, 57, 94), (active * 0.95 + hover * 0.22).min(1.0));
            ui.painter().rect_filled(rect, 10.0, fill);
            if active > 0.01 {
                ui.painter().rect_filled(Rect::from_min_size(rect.min + vec2(1.0, 8.0), vec2(3.0, rect.height() - 16.0)), 2.0, VIOLET.gamma_multiply(active));
                ui.painter().circle_filled(rect.right_center() - vec2(13.0, 0.0), 3.0, VIOLET.gamma_multiply(active));
            }
            let ink = MUTED.lerp_to_gamma(INK, (active + hover * 0.65).min(1.0));
            paint_icon(ui, rect.left_center() + vec2(23.0, 0.0), icon, ink, 1.0);
            ui.painter().text(rect.left_center() + vec2(45.0, 0.0), Align2::LEFT_CENTER, label, FontId::proportional(14.0), ink);
            response.widget_info(|| egui::WidgetInfo::selected(egui::WidgetType::SelectableLabel, true, selected, label));
        }

        ui.add_space(18.0);
        ui.label(RichText::new(tr!("PREFERENCES")).size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        for index in [3usize, 4usize] {
            let (page, icon, label) = pages[index];
            let (rect, _) = ui.allocate_exact_size(vec2(width, 41.0), Sense::hover());
            let id = Id::new(("zyroflow-own-rail", index));
            let response = ui.interact(rect, id, Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked() { self.open(ui.ctx(), page); }
            let selected = self.page == page;
            let hover = if calm() { f32::from(response.hovered()) } else { glide(ui.ctx(), id.with("hover"), 0.0, f32::from(response.hovered())) };
            ui.painter().rect_filled(rect, 10.0, RAISED.gamma_multiply(hover * 0.65));
            let ink = MUTED.lerp_to_gamma(INK, (f32::from(selected) + hover * 0.65).min(1.0));
            paint_icon(ui, rect.left_center() + vec2(23.0, 0.0), icon, ink, 1.0);
            ui.painter().text(rect.left_center() + vec2(45.0, 0.0), Align2::LEFT_CENTER, label, FontId::proportional(14.0), ink);
            response.widget_info(|| egui::WidgetInfo::selected(egui::WidgetType::SelectableLabel, true, selected, label));
        }

        if self.owner_access() {
            ui.add_space(18.0);
            ui.label(RichText::new("OWNER").size(10.0).strong().color(MUTED));
            ui.add_space(7.0);
            let (page, icon, label) = pages[5];
            let (rect, _) = ui.allocate_exact_size(vec2(width, 41.0), Sense::hover());
            let id = Id::new("zyroflow-own-owner-rail");
            let response = ui.interact(rect, id, Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked() { self.open(ui.ctx(), page); }
            let selected = self.page == page;
            let hover = if calm() { f32::from(response.hovered()) } else { glide(ui.ctx(), id.with("hover"), 0.0, f32::from(response.hovered())) };
            ui.painter().rect_filled(rect, 10.0, RAISED.gamma_multiply(hover * 0.65));
            let ink = MUTED.lerp_to_gamma(INK, (f32::from(selected) + hover * 0.65).min(1.0));
            paint_icon(ui, rect.left_center() + vec2(23.0, 0.0), icon, ink, 1.0);
            ui.painter().text(rect.left_center() + vec2(45.0, 0.0), Align2::LEFT_CENTER, label, FontId::proportional(14.0), ink);
            response.widget_info(|| egui::WidgetInfo::selected(egui::WidgetType::SelectableLabel, true, selected, label));
        }

        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {
            ui.add_space(8.0);
            ui.label(RichText::new(format!("ZYROFLOW {}", changelog::DISPLAY)).size(9.5).color(MUTED));
            if self.saved.login.is_some() {
                ui.add_space(8.0);
                let (account, _) = ui.allocate_exact_size(vec2(width, 44.0), Sense::hover());
                self.account_at(ui, account, true);
            }
            ui.add_space(8.0);
            let (playback, _) = ui.allocate_exact_size(vec2(width, 58.0), Sense::hover());
            ui.painter().rect_filled(playback, 12.0, CARD);
            ui.painter().rect_stroke(playback, 12.0, Stroke::new(1.0_f32, LINE), StrokeKind::Inside);
            self.master(ui, playback.shrink2(vec2(8.0, 5.0)), paused, true);
            ui.add_space(12.0);
            ui.label(RichText::new(tr!("YOUR APP")).size(10.0).strong().color(MUTED));
        });
    }

'''
    source = replace_region(
        source,
        "    /// Persistent navigation rail with grouped workspace and app destinations.\n    fn sidebar(",
        "    fn account_at(",
        sidebar,
        "workspace sidebar",
    )
    if "self.workspace_header(ui);" not in source:
        source = replace_once(
            source,
            "                    self.client_banner(ui, &status);",
            "                    self.workspace_header(ui);\n                    self.client_banner(ui, &status);",
            "workspace command header call",
        )
    return source


def patch_discovery(source: str) -> str:
    if '    /// A distinct ZyroFlow Discovery landing panel.' not in source:
        source = replace_once(
            source,
            '    fn market(&mut self, ui: &mut Ui) {\n',
            '    fn market_content(&mut self, ui: &mut Ui) {\n',
            "Discovery content method rename",
        )
    wrapper = r'''    /// A distinct ZyroFlow Discovery landing panel. The hero and metrics are drawn independently from the catalog.
    fn market(&mut self, ui: &mut Ui) {
        let progress = if calm() { 1.0 } else { glide(ui.ctx(), Id::new("zyroflow-market-hero-progress"), 0.0, 1.0) };
        let (slot, _) = ui.allocate_exact_size(vec2(ui.available_width(), 142.0), Sense::hover());
        let hero = slot.translate(vec2(0.0, (1.0 - progress) * 30.0));
        let painter = ui.painter();
        painter.rect_filled(hero.translate(vec2(0.0, 5.0)), 18.0, Color32::BLACK.gamma_multiply(0.22 * progress));
        painter.rect_filled(hero, 18.0, Color32::from_rgb(9, 30, 53).gamma_multiply(progress));
        painter.rect_stroke(hero, 18.0, Stroke::new(1.0_f32, Color32::from_rgb(34, 83, 124).gamma_multiply(progress)), StrokeKind::Inside);
        let accent = Rect::from_min_size(hero.min, vec2(hero.width() * progress, 3.0));
        painter.rect_filled(accent, 2.0, VIOLET.gamma_multiply(progress));

        let total_macros = self.directory.iter().filter(|m| m.id.is_some()).count();
        let total_downloads: u64 = self.directory.iter().filter(|m| m.id.is_some()).map(|m| m.downloads).sum();
        let total_likes: u64 = self.directory.iter().filter(|m| m.id.is_some()).map(|m| m.likes).sum();
        let ink = INK.gamma_multiply(progress);
        let muted = MUTED.gamma_multiply(progress);
        painter.text(hero.left_top() + vec2(24.0, 21.0), Align2::LEFT_TOP, tr!("ZYROFLOW / DISCOVERY"), FontId::proportional(10.5), VIOLET.gamma_multiply(progress));
        painter.text(hero.left_top() + vec2(24.0, 48.0), Align2::LEFT_TOP, tr!("Find your next macro."), FontId::proportional(25.0), ink);
        painter.text(hero.left_top() + vec2(24.0, 88.0), Align2::LEFT_TOP, tr!("Macros made by the Rivals community."), FontId::proportional(13.0), muted);

        let stats = Rect::from_min_size(pos2(hero.right() - 220.0, hero.top() + 18.0), vec2(202.0, 106.0));
        painter.rect_filled(stats, 13.0, Color32::from_rgb(14, 43, 70).gamma_multiply(progress));
        painter.rect_stroke(stats, 13.0, Stroke::new(1.0_f32, Color32::from_rgb(49, 97, 139).gamma_multiply(progress)), StrokeKind::Inside);
        let metrics = [
            (total_macros.to_string(), tr!("MACROS")),
            (short(total_downloads), tr!("DOWNLOADS")),
            (short(total_likes), tr!("LIKES")),
        ];
        for (index, (value, label)) in metrics.into_iter().enumerate() {
            let x = stats.left() + 13.0 + index as f32 * 65.0;
            painter.text(pos2(x, stats.top() + 31.0), Align2::LEFT_CENTER, value, FontId::proportional(18.0), ink);
            painter.text(pos2(x, stats.top() + 64.0), Align2::LEFT_CENTER, label, FontId::proportional(8.5), muted);
        }
        // Three orbiting dots give the hero a small signature motion without a looping animation.
        let orbit = stats.right_center() + vec2(-8.0, -39.0);
        painter.circle_filled(orbit, 3.0 + 2.0 * progress, VIOLET.gamma_multiply(0.65 * progress));
        painter.circle_stroke(orbit, 12.0 + 8.0 * progress, Stroke::new(1.0_f32, VIOLET.gamma_multiply(0.36 * progress)));

        ui.add_space(13.0);
        self.market_content(ui);
    }

'''
    marker = "    fn market_content(&mut self, ui: &mut Ui) {\n"
    if '    /// A distinct ZyroFlow Discovery landing panel.' not in source:
        source = replace_once(source, marker, wrapper + marker, "Discovery hero insertion")

    source = replace_once(
        source,
        '        head(ui, tr!("Discovery"), "", 600.0, |ui| {',
        '        head(ui, tr!("Explore macros"), tr!("Browse community macros from Rivals players."), 600.0, |ui| {',
        "Discovery catalog heading",
    )
    source = replace_once(source, 'let tile_size = vec2((width - GAP * (columns - 1) as f32) / columns as f32, 94.0);', 'let tile_size = vec2((width - GAP * (columns - 1) as f32) / columns as f32, 122.0);', "Discovery card height")
    source = replace_once(source, 'home.y + 16.0, home.y)', 'home.y + 28.0, home.y)', "Discovery card entrance distance")
    source = replace_once(source, 'let stagger = (n as f64 * 0.035).min(0.35);', 'let stagger = (n as f64 * 0.060).min(0.54);', "Discovery card stagger")
    source = replace_once(source, '/ 0.24) as f32) };', '/ 0.42) as f32) };', "Discovery card entrance duration")

    return source


def patch_tile(source: str) -> str:
    tile = r'''fn tile(ui: &mut Ui, rect: Rect, key: Id, m: &Macro, added: bool, face: Option<egui::TextureId>) -> (bool, bool) {
    let ui = ui.new_child(UiBuilder::new().max_rect(rect));
    let response = ui.interact(rect, key, Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
    let by = if m.verified { tr!("{author}, a verified author", author = m.author) } else { m.author.clone() };
    let by = if m.id.is_some() { tr!("{by}, {downloads} downloads, {likes} likes", downloads = m.downloads, likes = m.likes, by) } else { by };
    response.widget_info(|| egui::WidgetInfo::labeled(egui::WidgetType::Button, true, tr!("Open {name}, by {by}", name = m.name, by)));

    let pointed = ui.rect_contains_pointer(rect);
    let hover = if calm() { f32::from(pointed) } else { glide(ui.ctx(), key.with("hover"), 0.0, f32::from(pointed)) };
    let lift = 9.0 * hover;
    let rect = rect.translate(vec2(0.0, -lift));
    if hover > 0.01 {
        let glow = egui::epaint::Shadow {
            offset: [0, 4],
            blur: 22,
            spread: 1,
            color: VIOLET.gamma_multiply(0.28 * hover),
        };
        ui.painter().add(glow.as_shape(rect, 16.0));
    }
    let fill = CARD.lerp_to_gamma(Color32::from_rgb(22, 43, 66), 0.72 * hover);
    let edge = LINE.lerp_to_gamma(VIOLET, 0.86 * hover);
    ui.painter().rect_filled(rect, 15.0, fill);
    ui.painter().rect_stroke(rect, 15.0, Stroke::new(1.0_f32 + hover, edge), StrokeKind::Inside);
    ui.painter().rect_filled(Rect::from_min_size(rect.min + vec2(15.0, 0.0), vec2(rect.width() - 30.0, 3.0 + 1.5 * hover)), 2.0, VIOLET.gamma_multiply(0.45 + 0.55 * hover));

    let inner = rect.shrink2(vec2(15.0, 0.0));
    let badge = Rect::from_min_size(pos2(inner.left(), rect.top() + 18.0), vec2(48.0, 48.0));
    ui.painter().rect_filled(badge, 13.0, RAISED.lerp_to_gamma(Color32::from_rgb(24, 69, 107), hover));
    paint_icon(&ui, badge.center(), mode_icon(m.mode), INK, 1.0);

    let text_left = badge.right() + 13.0;
    let text_right = rect.right() - 14.0;
    let words = ui.painter().with_clip_rect(Rect::from_min_max(pos2(text_left, rect.top()), pos2(text_right, rect.bottom() - 42.0)).intersect(ui.clip_rect()));
    words.text(pos2(text_left, rect.top() + 34.0), Align2::LEFT_CENTER, &m.name, FontId::proportional(16.5), INK);
    paint_face(&ui, pos2(text_left + 8.0, rect.top() + 57.0), 16.0, face);
    let author = words.text(pos2(text_left + 20.0, rect.top() + 57.0), Align2::LEFT_CENTER, &m.author, FontId::proportional(12.0), MUTED);
    if m.verified {
        paint_tick(&ui, author.right_center() + vec2(9.0, 0.0));
    }
    if m.discovery_pinned {
        let pinned = Rect::from_min_size(pos2(rect.right() - 66.0, rect.top() + 12.0), vec2(52.0, 20.0));
        ui.painter().rect_filled(pinned, 7.0, DOCK_ACTIVE);
        ui.painter().text(pinned.center(), Align2::CENTER_CENTER, "FEATURED", FontId::proportional(8.0), INK);
    } else if m.verified {
        let verified = Rect::from_min_size(pos2(rect.right() - 66.0, rect.top() + 12.0), vec2(52.0, 20.0));
        ui.painter().rect_filled(verified, 7.0, DOCK_ACTIVE);
        ui.painter().text(verified.center(), Align2::CENTER_CENTER, "VERIFIED", FontId::proportional(8.0), INK);
    }

    // Reserve the Add action first; counters take only the remaining space.
    // This prevents the fixed-width stats from colliding with the action on narrow cards.
    let action_width = inner.width().min(112.0).max(0.0);
    let corner = Rect::from_min_size(pos2(inner.right() - action_width, rect.bottom() - 37.0), vec2(action_width, 27.0));
    if m.id.is_some() {
        let stats_y = corner.center().y;
        let stats_width = (corner.left() - inner.left() - 8.0).max(0.0);
        if stats_width >= 56.0 {
            let download_area = Rect::from_min_size(pos2(inner.left(), rect.bottom() - 37.0), vec2(48.0, 27.0));
            let download_response = ui.interact(download_area, key.with("download-stats"), Sense::hover())
                .on_hover_text(tr!("Downloads: {count}", count = m.downloads));
            download_response.widget_info(|| egui::WidgetInfo::labeled(egui::WidgetType::Label, true, tr!("Downloads: {count}", count = m.downloads)));
            paint_icon(&ui, pos2(download_area.left() + 5.0, stats_y), Icon::Download, MUTED, 1.0);
            ui.painter().text(pos2(download_area.left() + 18.0, stats_y), Align2::LEFT_CENTER, short(m.downloads), FontId::proportional(10.0), MUTED);
        }
        if stats_width >= 109.0 {
            let like_area = Rect::from_min_size(pos2(inner.left() + 53.0, rect.bottom() - 37.0), vec2(48.0, 27.0));
            let like_response = ui.interact(like_area, key.with("like-stats"), Sense::hover())
                .on_hover_text(tr!("Likes: {count}", count = m.likes));
            like_response.widget_info(|| egui::WidgetInfo::labeled(egui::WidgetType::Label, true, tr!("Likes: {count}", count = m.likes)));
            ui.painter().text(pos2(like_area.left() + 3.0, stats_y), Align2::LEFT_CENTER, "♥", FontId::proportional(12.0), if m.liked_by_me { VIOLET } else { MUTED });
            ui.painter().text(pos2(like_area.left() + 17.0, stats_y), Align2::LEFT_CENTER, short(m.likes), FontId::proportional(10.0), MUTED);
        }
    }
    let mut add = false;
    if added {
        ui.interact(corner, key.with("added"), Sense::hover()).widget_info(|| egui::WidgetInfo::labeled(egui::WidgetType::Label, true, tr!("Added")));
        ui.painter().rect_filled(corner, 9.0, DOCK_ACTIVE.gamma_multiply(0.65));
        paint_icon(&ui, corner.left_center() + vec2(17.0, 0.0), Icon::Check, INK, 1.0);
        ui.painter().text(corner.right_center() - vec2(10.0, 0.0), Align2::RIGHT_CENTER, tr!("Added"), FontId::proportional(11.5), INK);
    } else {
        add = button_at(&ui, corner, key.with("add"), Some(Icon::Plus), tr!("Add"), Kind::Primary).clicked();
    }
    (add, response.clicked() && !add)
}
'''
    source = replace_region(source, "fn tile(ui: &mut Ui, rect: Rect, key: Id, m: &Macro, added: bool, face: Option<egui::TextureId>) -> (bool, bool) {", "\n/// A name in the overlay's list of facts.", tile + "\n", "Discovery card renderer")
    source = replace_once(
        source,
        '                if m.id.is_some() {\n                    fact(ui, tr!("Downloads"));\n                    ui.label(m.downloads.to_string());\n                    ui.end_row();\n                }',
        '                if m.id.is_some() {\n                    fact(ui, tr!("Downloads"));\n                    ui.label(m.downloads.to_string());\n                    ui.end_row();\n                    fact(ui, tr!("Likes"));\n                    ui.label(m.likes.to_string());\n                    ui.end_row();\n                }',
        "Discovery detail like count",
    )
    source = replace_once(
        source,
        '                    let like_label = if m.liked_by_me { format!("♥ Unlike ({})", short(m.likes)) } else { format!("♡ Like ({})", short(m.likes)) };\n                    toggle_like = button(ui, None, &like_label, Kind::Plain).clicked();',
        '                    let like_label = if m.liked_by_me { "♥ Liked" } else { "♡ Like" };\n                    toggle_like = button(ui, None, like_label, Kind::Plain).clicked();',
        "compact Discovery like action",
    )
    source = replace_once(
        source,
        '            paint_steps(ui, well.shrink2(vec2(18.0, 16.0)), &steps, (!calm()).then_some((now - since) as f32), 1.0, m.mode != Mode::Press);\n            ui.ctx().request_repaint();\n            ui.add_space(16.0);',
        '            paint_steps(ui, well.shrink2(vec2(18.0, 16.0)), &steps, (!calm()).then_some((now - since) as f32), 1.0, m.mode != Mode::Press);\n            if !calm() {\n                ui.ctx().request_repaint();\n            }\n            ui.add_space(16.0);',
        "reduced-motion detail repaint",
    )
    return source

def patch_motion(source: str, widgets: str) -> tuple[str, str]:
    source = replace_any_once(
        source,
        ('let progress = |age| ease_out(age / 0.25);', 'let progress = |age| ease_out(age / 0.48);'),
        'let progress = |age| ease_out(age / 0.72);',
        "page transition duration",
    )
    source = replace_any_once(
        source,
        ('let distance = self.axis * size * 0.16;', 'let distance = self.axis * size * 0.22;'),
        'let distance = self.axis * size * 0.36;',
        "page transition travel",
    )
    source = replace_once(
        source,
        '            let loader = self.page_intro(ctx, now);\n            let (offset, trail, shown) =',
        '            let loader = self.page_intro(ctx, now);\n            // restart transition after loading intros; keep it paused until the real page becomes visible.\n            if loader.is_some() {\n                if let Some(slide) = &mut self.page_slide { slide.since = now; }\n            }\n            let (offset, trail, shown) =',
        "restart transition after loading intro",
    )
    source = replace_any_once(
        source,
        ('slide.sample(5.3, size)', 'slide.sample(5.6, size)'),
        'slide.sample(5.8, size)',
        "page transition test timing",
    )

    # A saved override lets players opt into motion even when the OS has reduced it.
    source = replace_once(
        source,
        '#[derive(Serialize, Deserialize)]\n#[serde(default)]\nstruct Saved {',
        'fn motion_always_on() -> Option<bool> { Some(true) }\n\n#[derive(Serialize, Deserialize)]\n#[serde(default)]\nstruct Saved {',
        "default motion preference for existing saves",
    )
    source = replace_once(
        source,
        '    appearance: Appearance,\n    hardware_keyboard_layout: Option<String>,',
        '    appearance: Appearance,\n    /// None follows the operating system; Some(true/false) overrides its motion preference.\n    #[serde(default = "motion_always_on")]\n    motion: Option<bool>,\n    hardware_keyboard_layout: Option<String>,',
        "saved motion preference",
    )
    source = replace_once(
        source,
        '            appearance: Appearance::default(),\n            hardware_keyboard_layout: None,',
        '            appearance: Appearance::default(),\n            motion: Some(true),\n            hardware_keyboard_layout: None,',
        "default motion preference",
    )
    source = replace_once(
        source,
        '        style(&cc.egui_ctx);\n',
        '        style(&cc.egui_ctx);\n        set_motion(saved.motion);\n',
        "restore motion preference",
    )
    source = replace_once(
        source,
        '        let (mut log_out, mut language) = (false, None);',
        '        let (mut log_out, mut language, mut motion) = (false, None, self.saved.motion);',
        "motion selector state",
    )
    source = replace_once(
        source,
        '            let rows = 5 + usize::from(tray::AVAILABLE);',
        '            let rows = 6 + usize::from(tray::AVAILABLE);',
        "motion settings row",
    )
    oldPreferences = '            let rect = line(ui, card, 3, tr!("Roblox Chat detection"), tr!("Pauses every macro while you type in chat."), 76.0);\n            if toggle_at(ui, switch(rect), Id::new("chat"), &mut self.saved.chat, tr!("Roblox Chat detection")).changed() {\n                self.sync();\n            }\n            if tray::AVAILABLE {\n                let rect = line(ui, card, 4, tr!("Close to system tray"), tr!("Keeps your macros on after the window is closed."), 76.0);\n';
    newPreferences = '            let rect = line(ui, card, 3, tr!("Roblox Chat detection"), tr!("Pauses every macro while you type in chat."), 76.0);\n            if toggle_at(ui, switch(rect), Id::new("chat"), &mut self.saved.chat, tr!("Roblox Chat detection")).changed() {\n                self.sync();\n            }\n            let rect = line(ui, card, 4, tr!("Motion effects"), tr!("Controls page transitions and interface animations."), 198.0);\n            let spot = Rect::from_min_max(pos2(rect.right() - 190.0, rect.top()), pos2(rect.right() - 18.0, rect.bottom()));\n            ui.scope_builder(UiBuilder::new().max_rect(spot).layout(Layout::right_to_left(Align::Center)), |ui| {\n                let selected = match motion { None => tr!("Follow system"), Some(true) => tr!("Always on"), Some(false) => tr!("Reduced") };\n                egui::ComboBox::from_id_salt("zyroflow-motion-mode")\n                    .width(158.0)\n                    .selected_text(selected)\n                    .show_ui(ui, |ui| {\n                        ui.selectable_value(&mut motion, None, tr!("Follow system"));\n                        ui.selectable_value(&mut motion, Some(true), tr!("Always on"));\n                        ui.selectable_value(&mut motion, Some(false), tr!("Reduced"));\n                    });\n            });\n            if tray::AVAILABLE {\n                let rect = line(ui, card, 5, tr!("Close to system tray"), tr!("Keeps your macros on after the window is closed."), 76.0);\n';
    source = replace_once(source,oldPreferences,newPreferences,"insert motion selector");
    source = replace_once(
        source,
        '        });\n        if let Some(picked) = language {',
        '        });\n        if motion != self.saved.motion {\n            self.saved.motion = motion;\n            set_motion(motion);\n            ui.ctx().request_repaint();\n        }\n        if let Some(picked) = language {',
        "apply motion selector changes",
    );

    # Add a moving blue-white sweep so navigation motion is visible, not merely implied by fading.
    oldEnd = '                        Page::About => self.about(ui),\n                    }\n                });\n            });';
    newEnd = '                        Page::About => self.about(ui),\n                    }\n                });\n                if shown < 1.0 && !calm() {\n                    if let Some(slide) = self.page_slide {\n                        let beam = if slide.axis.x.abs() >= slide.axis.y.abs() {\n                            let x = if slide.axis.x >= 0.0 { rect.left() + rect.width() * shown } else { rect.right() - rect.width() * shown };\n                            Rect::from_min_max(pos2(x - 2.0, rect.top()), pos2(x + 2.0, rect.bottom()))\n                        } else {\n                            let y = if slide.axis.y >= 0.0 { rect.top() + rect.height() * shown } else { rect.bottom() - rect.height() * shown };\n                            Rect::from_min_max(pos2(rect.left(), y - 2.0), pos2(rect.right(), y + 2.0))\n                        };\n                        let strength = 1.0 - shown;\n                        ui.painter().rect_filled(beam.expand(8.0), 5.0, VIOLET.gamma_multiply(0.22 * strength));\n                        ui.painter().rect_filled(beam, 2.0, INK.gamma_multiply(0.72 * strength));\n                    }\n                }\n            });';
    source = replace_once(source,oldEnd,newEnd,"visible transition sweep");

    widgets = replace_once(
        widgets,
        'pub fn calm() -> bool {\n    CALM.load(Relaxed)\n}\n',
        'pub fn calm() -> bool {\n    CALM.load(Relaxed)\n}\n\n/// Apply a saved animation preference; None follows the operating system.\npub fn set_motion(preference: Option<bool>) {\n    CALM.store(preference.map_or_else(reduced_motion, |enabled| !enabled), Relaxed);\n}\n',
        "motion preference setter",
    );
    required_source = (
        'let progress = |age| ease_out(age / 0.72);',
        'Motion effects',
        '#[serde(default = "motion_always_on")]',
        'fn motion_always_on() -> Option<bool>',
        'rect_filled(beam, 2.0',
    )
    if any(fragment not in source for fragment in required_source) or 'pub fn set_motion(preference: Option<bool>)' not in widgets:
        raise SystemExit("Motion patch verification failed.")
    return source, widgets


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("project_path", nargs="?", default="workspace/ZyroFlow")
    root = Path(parser.parse_args().project_path)
    gui_path = root / "src/gui.rs"
    widgets_path = root / "src/widgets.rs"
    if not gui_path.is_file() or not widgets_path.is_file():
        raise SystemExit("Could not find ZyroFlow GUI source; refusing to patch an unknown source pack.")
    sync_locales(root)
    source = read(gui_path)
    widgets = read(widgets_path)
    source = patch_sidebar(source)
    source = patch_discovery(source)
    source = patch_tile(source)
    source, widgets = patch_motion(source, widgets)
    if 'fn market(&mut self, ui: &mut Ui)' not in source or 'fn market_content(&mut self, ui: &mut Ui)' not in source:
        raise SystemExit("Discovery landing-page verification failed.")
    for expected in ['Find your next macro.', 'RIVALS MACRO STUDIO', 'let progress = |age| ease_out(age / 0.72);', 'Motion effects', 'set_motion(saved.motion);', 'restart transition', 'Reserve the Add action first', 'let action_width = inner.width().min(112.0).max(0.0);', 'let like_label = if m.liked_by_me { "♥ Liked" } else { "♡ Like" };', 'fact(ui, tr!("Likes"));', 'if !calm() {', 'let admin = m.id.is_some() && self.saved.login.as_ref().is_some_and(|login| login.admin);', 'if admin && m.id.is_some() {']:
        if expected not in source:
            raise SystemExit(f"Interface verification failed: {expected}")
    if any(__import__("re").search(r"\b\d{18,21}\b", line) for line in source.splitlines()):
        raise SystemExit("Discovery UI must not embed a Discord account ID; use the API admin permission.")
    write(gui_path, source)
    write(widgets_path, widgets)
    print("Applied ZyroFlow's distinct workspace rail, visible page transitions, motion preference, animated Discovery hero, and redesigned macro cards.")


if __name__ == "__main__":
    main()
