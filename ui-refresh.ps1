param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$aboutPath = Join-Path $ProjectPath "src/gui/about.rs"
if (!(Test-Path $guiPath) -or !(Test-Path $aboutPath)) {
    throw "Could not find the expected ZyroFlow GUI source files."
}

$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = [System.IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

$start = $gui.IndexOf("    fn sidebar(")
$end = $gui.IndexOf("    fn account_at(", $start)
if ($start -lt 0 -or $end -lt 0) {
    throw "Could not find the sidebar function boundaries; refusing to patch an unknown source version."
}

$newSidebar = @'
    /// ZyroFlow's workspace navigation: grouped, labelled destinations and a clear playback control.
    fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        let width = ui.available_width();
        let (_, brand_row) = ui.allocate_space(vec2(width, 48.0));
        brand(ui, brand_row, t);
        ui.add_space(18.0);
        ui.label(RichText::new("YOUR WORKSPACE").size(10.0).strong().color(MUTED));
        ui.add_space(7.0);

        let pages = Page::tabs();
        for index in [0usize, 2usize, 1usize] {
            let (page, icon, label) = pages[index];
            let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 40.0), Sense::hover());
            let response = ui.interact(rect, Id::new(("zyroflow-workspace-nav", index)), Sense::click())
                .on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked() {
                self.open(ui.ctx(), page);
            }
            let selected = self.page == page;
            let fill = if selected {
                Color32::from_rgb(17, 61, 101)
            } else if response.hovered() {
                Color32::from_rgb(22, 34, 50)
            } else {
                SIMPLE_SIDEBAR
            };
            ui.painter().rect_filled(rect.shrink(1.0), 9.0, fill);
            if selected {
                ui.painter().rect_filled(
                    Rect::from_min_size(rect.min + vec2(1.0, 8.0), vec2(3.0, rect.height() - 16.0)),
                    2.0,
                    Color32::from_rgb(55, 165, 255),
                );
            }
            let ink = if selected || response.hovered() { INK } else { MUTED };
            paint_icon(ui, rect.left_center() + vec2(22.0, 0.0), icon, ink, 1.0);
            ui.painter().with_clip_rect(rect.shrink(8.0).intersect(ui.clip_rect())).text(
                rect.left_center() + vec2(42.0, 0.0),
                Align2::LEFT_CENTER,
                label,
                FontId::proportional(14.0),
                ink,
            );
            response.widget_info(|| egui::WidgetInfo::selected(egui::WidgetType::SelectableLabel, true, selected, label));
        }

        ui.add_space(18.0);
        ui.label(RichText::new("APP").size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        for index in [3usize, 4usize] {
            let (page, icon, label) = pages[index];
            let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 40.0), Sense::hover());
            let response = ui.interact(rect, Id::new(("zyroflow-app-nav", index)), Sense::click())
                .on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked() {
                self.open(ui.ctx(), page);
            }
            let selected = self.page == page;
            let fill = if selected {
                Color32::from_rgb(17, 61, 101)
            } else if response.hovered() {
                Color32::from_rgb(22, 34, 50)
            } else {
                SIMPLE_SIDEBAR
            };
            ui.painter().rect_filled(rect.shrink(1.0), 9.0, fill);
            if selected {
                ui.painter().rect_filled(
                    Rect::from_min_size(rect.min + vec2(1.0, 8.0), vec2(3.0, rect.height() - 16.0)),
                    2.0,
                    Color32::from_rgb(55, 165, 255),
                );
            }
            let ink = if selected || response.hovered() { INK } else { MUTED };
            paint_icon(ui, rect.left_center() + vec2(22.0, 0.0), icon, ink, 1.0);
            ui.painter().with_clip_rect(rect.shrink(8.0).intersect(ui.clip_rect())).text(
                rect.left_center() + vec2(42.0, 0.0),
                Align2::LEFT_CENTER,
                label,
                FontId::proportional(14.0),
                ink,
            );
            response.widget_info(|| egui::WidgetInfo::selected(egui::WidgetType::SelectableLabel, true, selected, label));
        }

        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {
            let (_, status_row) = ui.allocate_space(vec2(ui.available_width(), 44.0));
            self.master(ui, status_row, paused, false);
            if self.saved.login.is_some() {
                ui.add_space(7.0);
                let (_, account_row) = ui.allocate_space(vec2(ui.available_width(), 40.0));
                self.account_at(ui, account_row, true);
            }
            ui.add_space(10.0);
            ui.label(RichText::new("PLAYBACK").size(10.0).strong().color(MUTED));
        });
    }

'@

$gui = $gui.Substring(0, $start) + $newSidebar + $gui.Substring($end)

$gui = $gui.Replace(
    'let about = tr!("Paste the settings code you copy out of Rivals. ZyroFlow reads your key binds from it, so a macro presses your keys.");',
    'let about = if self.ready() { "Manage the controls imported from Rivals, your Discord connection and app preferences." } else { "START HERE: paste your Roblox Rivals settings code. ZyroFlow reads your keybinds from it. Your settings code stays on this PC." };'
)
$gui = $gui.Replace('head(ui, tr!("Settings"), if was { "" } else { about }, 600.0, |ui| {',
    'head(ui, "Setup & Settings", about, 600.0, |ui| {')

$gui = $gui.Replace('ui.heading("Connect to Zyro Central");', 'ui.heading("Discord account access");')
$gui = $gui.Replace(
    'ui.label(RichText::new("1. Join the server.  2. Complete verification.  3. Open #macro-code and ask EvilZyro for a code.").color(MUTED));',
    'ui.label(RichText::new("Follow these steps to unlock your account:").color(MUTED));'
)

$oldButtonLabels = @'
                    if button(ui, None, "Open in Discord app", Kind::Primary).clicked() { self.open_discord_app(ui.ctx()); }
                    if button(ui, None, "Open in browser", Kind::Plain).clicked() { self.open_discord_browser(ui.ctx()); }
'@
$newButtonLabels = @'
                    if button(ui, None, "1. Join in Discord", Kind::Primary).clicked() { self.open_discord_app(ui.ctx()); }
                    if button(ui, None, "Join in browser", Kind::Plain).clicked() { self.open_discord_browser(ui.ctx()); }
'@
$gui = $gui.Replace($oldButtonLabels, $newButtonLabels)

$gui = $gui.Replace(
    'ui.label("Activation code (valid for 20 minutes)");',
    'ui.label("2. Verify in Zyro Central, then generate a code in #macro-code.");' + $lf +
    '                ui.label("3. Paste the code EvilZyro sent you (expires after 20 minutes).");'
)
$gui = $gui.Replace('hint_text("ZYRO-XXXXX-XXXXX")', 'hint_text("Paste your private code here")')
$gui = $gui.Replace('if self.activating { "Checking…" } else { "Activate ZyroFlow" }', 'if self.activating { "Checking…" } else { "Verify code" }')
$gui = $gui.Replace(
    'ui.label(RichText::new("Your code is single-use and is delivered privately by EvilZyro.").small().color(MUTED));',
    'ui.label(RichText::new("Codes work once and are sent only to your Discord DMs. Never share your code.").small().color(MUTED));'
)
$gui = $gui.Replace(
    'ui.label(RichText::new(format!("Connected as {}", login.name)).strong());',
    'ui.label(RichText::new(format!("Discord account linked: {}", login.name)).strong());'
)
$gui = $gui.Replace(
    'ui.label(RichText::new("• Zyro Central Verified").color(Color32::from_rgb(75, 205, 145)));',
    'ui.label(RichText::new("• Session linked").color(Color32::from_rgb(75, 205, 145)));'
)

$needle = '        self.preferences(ui);' + $lf + '        if self.binds.is_empty() {'
$replacement = @'
        self.preferences(ui);
        ui.add_space(14.0);
        ui.heading("Rivals keybinds");
        ui.label(RichText::new("These are the controls ZyroFlow read from your Rivals settings code. Update the code here if you change your in-game keybinds.").color(MUTED));
        ui.add_space(6.0);
        if self.binds.is_empty() {
'@
if (!$gui.Contains($needle)) { throw "Could not find the Rivals keybind section insertion point." }
$gui = $gui.Replace($needle, $replacement)

[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))

$about = [System.IO.File]::ReadAllText($aboutPath).Replace($crlf, $lf)
$aboutStart = $about.IndexOf("    pub(super) fn about(")
$aboutEnd = $about.IndexOf("    /// Once the notice has cleared", $aboutStart)
if ($aboutStart -lt 0 -or $aboutEnd -lt 0) {
    throw "Could not locate the About method boundaries; refusing to patch an unknown source version."
}
$newAboutMethod = @'
    pub(super) fn about(&mut self, ui: &mut Ui) {
        head(ui, "About ZyroFlow", &format!("ZyroFlow {VERSION} · Macros for Roblox Rivals"), 0.0, |_| {});
        egui::ScrollArea::vertical().id_salt("about").auto_shrink([false, false]).show(ui, |ui| {
            if let Some(update) = &self.available_update {
                card(ui, |ui| {
                    ui.heading(tr!("Version {version} is out", version = update.version));
                    let url = update.url();
                    if url.is_empty() {
                        ui.label("A release is available, but the release URL has not been configured yet.");
                    } else {
                        ui.hyperlink_to(tr!("Update to ZyroFlow {version}", version = update.version), url);
                    }
                    if update.news.is_empty() {
                        ui.label(tr!("See the release page for details."));
                    } else {
                        versions(ui, &update.news);
                    }
                });
                ui.add_space(12.0);
            }

            card(ui, |ui| {
                ui.heading(tr!("What is new"));
                ui.add_space(4.0);
                if self.checking_update {
                    ui.horizontal(|ui| {
                        ui.spinner();
                        ui.label(tr!("Check for updates"));
                    });
                } else if button(ui, Some(Icon::Repeat), tr!("Check for updates"), Kind::Plain).clicked() {
                    self.check_update(ui.ctx(), true);
                }
                ui.add_space(8.0);
                if let Some((current, earlier)) = self.changelog.split_first() {
                    versions(ui, std::slice::from_ref(current));
                    if !earlier.is_empty() {
                        egui::CollapsingHeader::new(tr!("Earlier versions")).show(ui, |ui| versions(ui, earlier));
                    }
                }
            });

            ui.add_space(12.0);
            card(ui, |ui| {
                ui.heading("Credits & software notices");
                ui.label("ZyroFlow includes modified desktop source derived in part from Lore v1.1.0. The original MIT copyright and license notice is kept in the bundled LICENSE file.");
                ui.add_space(6.0);
                ui.label("The source comments also credit animation references by Shohei Ohtaki. See THIRD-PARTY-NOTICES.md for the attribution summary.");
                ui.add_space(6.0);
                ui.label("The source package records an upstream no-sale notice. Do not sell this derivative or include it in a paid bundle without written permission from the upstream author.");
                ui.add_space(10.0);
                if !api::RELEASES.is_empty() {
                    ui.hyperlink_to(tr!("Release page"), api::RELEASES);
                    ui.add_space(6.0);
                }
                egui::CollapsingHeader::new("What this means").show(ui, |ui| {
                    ui.label("Changing the ZyroFlow name, logo or interface does not remove copyright in reused source code. Keep the bundled license and attribution files with the app source.");
                    ui.label("This is a modified project, not a clean-room rewrite or a legal guarantee that every third-party right has been cleared.");
                });
            });
        });
    }

'@
$about = $about.Substring(0, $aboutStart) + $newAboutMethod + $about.Substring($aboutEnd)
[System.IO.File]::WriteAllText($aboutPath, $about, [System.Text.UTF8Encoding]::new($false))

Write-Host "Applied original ZyroFlow navigation and clearer setup copy."
