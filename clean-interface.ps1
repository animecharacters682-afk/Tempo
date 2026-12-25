param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$aboutPath = Join-Path $ProjectPath "src/gui/about.rs"
if (!(Test-Path $guiPath) -or !(Test-Path $aboutPath)) {
    throw "Could not find the ZyroFlow GUI source files."
}

$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = [System.IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

# Replace the left rail with a distinct two-row command header: product identity,
# live playback control, account shortcut and full text navigation.
$navStart = $gui.IndexOf("    fn sidebar(")
$navEnd = $gui.IndexOf("    fn account_at(", $navStart)
if ($navStart -lt 0 -or $navEnd -lt 0) {
    throw "Could not find the existing navigation method boundaries."
}

$newNavigation = @'
    fn top_navigation(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        ui.horizontal(|ui| {
            let (brand_area, _) = ui.allocate_exact_size(vec2(154.0, 42.0), Sense::hover());
            brand(ui, brand_area, t);
            ui.add_space(8.0);
            ui.vertical(|ui| {
                ui.label(RichText::new("RIVALS WORKSPACE").size(10.0).strong().color(MUTED));
                ui.label(RichText::new("Create  ·  Organize  ·  Play").size(12.0).color(MUTED));
            });
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if self.saved.login.is_some() {
                    let (account_area, _) = ui.allocate_exact_size(vec2(150.0, 38.0), Sense::hover());
                    self.account_at(ui, account_area, true);
                    ui.add_space(8.0);
                }
                let (status_area, _) = ui.allocate_exact_size(vec2(178.0, 38.0), Sense::hover());
                self.master(ui, status_area, paused, false);
            });
        });

        ui.add_space(10.0);
        ui.horizontal_wrapped(|ui| {
            for (page, icon, label) in Page::tabs() {
                let active = self.page == page;
                let kind = if active { Kind::Primary } else { Kind::Plain };
                if button(ui, Some(icon), label, kind).clicked() {
                    self.open(ui.ctx(), page);
                }
            }
        });
    }

'@
$gui = $gui.Substring(0, $navStart) + $newNavigation + $gui.Substring($navEnd)

# The header now handles navigation and playback in every appearance mode.
$renderStart = $gui.IndexOf("        if modern {", $gui.IndexOf("let modern = self.saved.appearance"))
$renderEnd = $gui.IndexOf("        let margin =", $renderStart)
if ($renderStart -lt 0 -or $renderEnd -lt 0) {
    throw "Could not find the old masthead/sidebar/dock layout block."
}
$newRender = @'
        egui::TopBottomPanel::top("zyroflow_command_header")
            .exact_height(104.0)
            .frame(Frame::new().fill(CHROME).stroke(Stroke::new(1.0_f32, LINE)).inner_margin(Margin::symmetric(22, 10)))
            .show(ctx, |ui| self.top_navigation(ui, t, status.macros_disabled));
'@
$gui = $gui.Substring(0, $renderStart) + $newRender + $gui.Substring($renderEnd)

# There is no longer a left rail or bottom dock, so dialogs and toasts stay centred.
$offsetStart = $gui.IndexOf("    fn sidebar_offset(")
$offsetEnd = $gui.IndexOf("    fn toast(", $offsetStart)
if ($offsetStart -lt 0 -or $offsetEnd -lt 0) {
    throw "Could not find the old layout offset method."
}
$newOffset = @'
    fn sidebar_offset(&self) -> f32 {
        0.0
    }

'@
$gui = $gui.Substring(0, $offsetStart) + $newOffset + $gui.Substring($offsetEnd)
$gui = $gui.Replace(
    'let dock = if self.saved.appearance == Appearance::Modern { DOCK_HEIGHT } else { 0.0 };',
    'let dock = 0.0;'
)
[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))

# The About page is a product home/update page. Legal files stay bundled with the app,
# but the UI does not need a large upstream-credit panel.
$about = [System.IO.File]::ReadAllText($aboutPath).Replace($crlf, $lf)
$aboutStart = $about.IndexOf("    pub(super) fn about(")
$aboutEnd = $about.IndexOf("    /// Once the notice has cleared", $aboutStart)
if ($aboutStart -lt 0 -or $aboutEnd -lt 0) {
    throw "Could not find the About page method boundaries."
}
$newAbout = @'
    pub(super) fn about(&mut self, ui: &mut Ui) {
        head(ui, "ZyroFlow", "Your Roblox Rivals macro workspace", 0.0, |_| {});
        egui::ScrollArea::vertical().id_salt("about").auto_shrink([false, false]).show(ui, |ui| {
            card(ui, |ui| {
                ui.label(RichText::new("ZYROFLOW DESKTOP").size(10.0).strong().color(MUTED));
                ui.add_space(5.0);
                ui.heading(RichText::new("Make your setup flow.").size(25.0));
                ui.label(RichText::new("Build, organize and manage your own macros from one clean workspace.").color(MUTED));
                ui.add_space(10.0);
                ui.horizontal_wrapped(|ui| {
                    ui.label(RichText::new(format!("Version {VERSION}")).strong());
                    ui.label(RichText::new("Windows desktop").color(MUTED));
                });
            });

            ui.add_space(12.0);
            if let Some(update) = &self.available_update {
                card(ui, |ui| {
                    ui.label(RichText::new("UPDATE AVAILABLE").size(10.0).strong().color(MUTED));
                    ui.add_space(4.0);
                    ui.heading(format!("ZyroFlow {} is ready", update.version));
                    let url = update.url();
                    if !url.is_empty() {
                        ui.hyperlink_to("View update and release notes", url);
                    }
                    if !update.news.is_empty() {
                        ui.add_space(8.0);
                        versions(ui, &update.news);
                    }
                });
                ui.add_space(12.0);
            }

            card(ui, |ui| {
                ui.horizontal(|ui| {
                    ui.vertical(|ui| {
                        ui.heading("Keep ZyroFlow up to date");
                        ui.label(RichText::new("Check for the latest improvements and fixes.").color(MUTED));
                    });
                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        if self.checking_update {
                            ui.spinner();
                        } else if button(ui, Some(Icon::Repeat), "Check now", Kind::Primary).clicked() {
                            self.check_update(ui.ctx(), true);
                        }
                    });
                });
                if let Some((current, earlier)) = self.changelog.split_first() {
                    ui.add_space(12.0);
                    ui.heading("Latest changes");
                    versions(ui, std::slice::from_ref(current));
                    if !earlier.is_empty() {
                        egui::CollapsingHeader::new("Previous updates").show(ui, |ui| versions(ui, earlier));
                    }
                }
            });

            if !api::RELEASES.is_empty() {
                ui.add_space(12.0);
                card(ui, |ui| {
                    ui.heading("Need help or updates?");
                    ui.label(RichText::new("Open the release page for the latest app information.").color(MUTED));
                    ui.hyperlink_to("Open ZyroFlow releases", api::RELEASES);
                });
            }
        });
    }

'@
$about = $about.Substring(0, $aboutStart) + $newAbout + $about.Substring($aboutEnd)
[System.IO.File]::WriteAllText($aboutPath, $about, [System.Text.UTF8Encoding]::new($false))

Write-Host "Applied ZyroFlow command-header navigation and clean About page."
