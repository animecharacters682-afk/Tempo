[CmdletBinding()]
param([string]$ProjectPath = "workspace/ZyroFlow")
$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $ProjectPath).Path
$src = Join-Path $projectRoot "src"
$guiPath = Join-Path $src "gui.rs"
$widgetsPath = Join-Path $src "widgets.rs"
$aboutPath = Join-Path $src "gui/about.rs"
$utf8 = [System.Text.UTF8Encoding]::new($false)
function Read-Utf8([string]$Path) {
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8).Replace([string][char]13 + [string][char]10, [string][char]10)
}
function Write-Utf8([string]$Path, [string]$Value) {
    [System.IO.File]::WriteAllText($Path, $Value, $utf8)
}
function Replace-Once([string]$Source, [string]$Old, [string]$New, [string]$Label) {
    $count = [regex]::Matches($Source, [regex]::Escape($Old)).Count
    if ($count -eq 1) { return $Source.Replace($Old, $New) }
    if ($count -eq 0 -and $Source.Contains($New)) { return $Source }
    throw "Expected one patch point for $Label; found $count. Source left unchanged."
}
foreach ($path in @($guiPath, $widgetsPath, $aboutPath)) {
    if (!(Test-Path -LiteralPath $path)) { throw "Missing required Tempo UI source file: $path" }
}

# Bundle the unmodified Inter variable font and its OFL license.
$fontSource = Join-Path $PSScriptRoot "assets/fonts/Inter.ttf"
$fontLicenseSource = Join-Path $PSScriptRoot "assets/fonts/OFL.txt"
if (!(Test-Path -LiteralPath $fontSource) -or !(Test-Path -LiteralPath $fontLicenseSource)) {
    throw "The licensed Inter font and OFL file must both be present in the repository."
}
$fontDirectory = Join-Path $projectRoot "assets/fonts"
New-Item -ItemType Directory -Force -Path $fontDirectory | Out-Null
Copy-Item -LiteralPath $fontSource -Destination (Join-Path $fontDirectory "Inter.ttf") -Force
Copy-Item -LiteralPath $fontLicenseSource -Destination (Join-Path $fontDirectory "OFL.txt") -Force

# Register Inter as the proportional UI font; preserve platform monospace and CJK fallback.
$widgets = Read-Utf8 $widgetsPath
$fontAnchor = "    let mut fonts = egui::FontDefinitions::default();"
$fontRegistration = @'
    let mut fonts = egui::FontDefinitions::default();
    fonts.font_data.insert(
        "tempo-inter".into(),
        Arc::new(egui::FontData::from_static(include_bytes!("../assets/fonts/Inter.ttf"))),
    );
    fonts.families.entry(FontFamily::Proportional).or_default().insert(0, "tempo-inter".into());
'@
$widgets = Replace-Once $widgets $fontAnchor $fontRegistration "Inter font registration"

# Replace the navy palette with charcoal, plum and soft orchid.
$theme = [ordered]@{
    'pub const GROUND: Color32 = Color32::from_rgb(7, 11, 18);' = 'pub const GROUND: Color32 = Color32::from_rgb(17, 15, 22);'
    'pub const CHROME: Color32 = Color32::from_rgb(12, 19, 31);' = 'pub const CHROME: Color32 = Color32::from_rgb(24, 21, 31);'
    'pub const CARD: Color32 = Color32::from_rgb(16, 26, 42);' = 'pub const CARD: Color32 = Color32::from_rgb(33, 27, 40);'
    'pub const DOCK_ACTIVE: Color32 = Color32::from_rgb(20, 57, 99);' = 'pub const DOCK_ACTIVE: Color32 = Color32::from_rgb(74, 39, 91);'
    'pub const DOCK_EDGE: Color32 = Color32::from_rgb(45, 145, 255);' = 'pub const DOCK_EDGE: Color32 = Color32::from_rgb(232, 121, 206);'
    'pub const WELL: Color32 = Color32::from_gray(0x0a);' = 'pub const WELL: Color32 = Color32::from_rgb(16, 13, 20);'
    'pub const RAISED: Color32 = Color32::from_gray(0x1f);' = 'pub const RAISED: Color32 = Color32::from_rgb(44, 37, 51);'
    'const RAISED_LIT: Color32 = Color32::from_gray(0x2e);' = 'const RAISED_LIT: Color32 = Color32::from_rgb(58, 48, 66);'
    'pub const LINE: Color32 = Color32::from_rgb(35, 58, 83);' = 'pub const LINE: Color32 = Color32::from_rgb(69, 54, 76);'
    'pub const INK: Color32 = Color32::from_gray(0xf2);' = 'pub const INK: Color32 = Color32::from_rgb(246, 240, 249);'
    'pub const MUTED: Color32 = Color32::from_gray(0xa3);' = 'pub const MUTED: Color32 = Color32::from_rgb(181, 169, 190);'
    'const BLUE: Color32 = Color32::from_rgb(0x36, 0xa8, 0xff);' = 'const BLUE: Color32 = Color32::from_rgb(232, 121, 249);'
    'pub const VIOLET: Color32 = Color32::from_rgb(0x2b, 0x91, 0xff);' = 'pub const VIOLET: Color32 = Color32::from_rgb(180, 90, 219);'
}
foreach ($old in $theme.Keys) { $widgets = Replace-Once $widgets $old $theme[$old] "shared theme palette" }
Write-Utf8 $widgetsPath $widgets

# Replace common blue accents introduced by the earlier UI patches while retaining semantic status colours.
$blueMap = [ordered]@{
    'Color32::from_rgb(17, 57, 94)' = 'Color32::from_rgb(61, 33, 76)'
    'Color32::from_rgb(17,57,94)' = 'Color32::from_rgb(61,33,76)'
    'Color32::from_rgb(28, 72, 112)' = 'Color32::from_rgb(74, 39, 91)'
    'Color32::from_rgb(73, 143, 204)' = 'Color32::from_rgb(180, 90, 219)'
    'Color32::from_rgb(91, 174, 255)' = 'Color32::from_rgb(202, 139, 235)'
    'Color32::from_rgb(91,174,255)' = 'Color32::from_rgb(202,139,235)'
    'Color32::from_rgb(21,54,83)' = 'Color32::from_rgb(48,32,56)'
    'Color32::from_rgb(136,199,255)' = 'Color32::from_rgb(231,188,246)'
    'Color32::from_rgb(42, 116, 190)' = 'Color32::from_rgb(137, 65, 163)'
    'Color32::from_rgb(95, 165, 230)' = 'Color32::from_rgb(202, 139, 235)'
    'Color32::from_rgb(9, 30, 53)' = 'Color32::from_rgb(38, 25, 45)'
    'Color32::from_rgb(34, 83, 124)' = 'Color32::from_rgb(90, 47, 111)'
    'Color32::from_rgb(14, 43, 70)' = 'Color32::from_rgb(47, 31, 56)'
    'Color32::from_rgb(49, 97, 139)' = 'Color32::from_rgb(103, 67, 115)'
    'Color32::from_rgb(22, 43, 66)' = 'Color32::from_rgb(56, 39, 65)'
    'Color32::from_rgb(24, 69, 107)' = 'Color32::from_rgb(74, 39, 89)'
    'Color32::from_rgb(48, 142, 255)' = 'Color32::from_rgb(192, 132, 252)'
    'Color32::from_rgb(72, 160, 255)' = 'Color32::from_rgb(232, 121, 249)'
}
Get-ChildItem -LiteralPath $src -Filter "*.rs" -Recurse -File | ForEach-Object {
    $content = Read-Utf8 $_.FullName
    $before = $content
    foreach ($old in $blueMap.Keys) { $content = $content.Replace($old, $blueMap[$old]) }
    if ($content -ne $before) { Write-Utf8 $_.FullName $content }
}

# The previous sidebar used numeric indexes, which hid About and put Discovery under OWNER.
# Use explicit Page variants so the correct pages remain visible after reordering.
$gui = Read-Utf8 $guiPath
$sidebarStart = $gui.IndexOf("    fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool) {")
$sidebarEnd = $gui.IndexOf("    fn account_at(", $sidebarStart)
if ($sidebarStart -lt 0 -or $sidebarEnd -lt 0) { throw "Could not find the sidebar method boundaries." }
$newSidebar = @'
    fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        let width = ui.available_width();
        let (identity, _) = ui.allocate_exact_size(vec2(width, 76.0), Sense::hover());
        ui.painter().rect_filled(identity, 14.0, CARD);
        ui.painter().rect_stroke(identity, 14.0, Stroke::new(1.0_f32, LINE), StrokeKind::Inside);
        let mark = Rect::from_center_size(identity.left_center() + vec2(28.0, 0.0), Vec2::splat(42.0));
        paint_mark(ui.painter(), mark, t, 1.0, None);
        ui.painter().text(identity.left_center() + vec2(57.0, -8.0), Align2::LEFT_CENTER, "TEMPO", FontId::proportional(16.0), INK);
        ui.painter().text(identity.left_center() + vec2(57.0, 13.0), Align2::LEFT_CENTER, tr!("RIVALS MACRO STUDIO"), FontId::proportional(9.5), MUTED);

        let pages = Page::tabs();
        ui.add_space(20.0);
        ui.label(RichText::new(tr!("WORKSPACE")).size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        for page in [Page::Library, Page::Favorites, Page::Maker, Page::Market, Page::Creator] {
            if let Some((_, icon, label)) = pages.iter().find(|entry| entry.0 == page).copied() {
                self.sidebar_item(ui, width, page, icon, label, Id::new(("tempo-workspace-page", page.index())));
            }
        }

        ui.add_space(18.0);
        ui.label(RichText::new(tr!("PREFERENCES")).size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        for page in [Page::Settings, Page::Account] {
            if let Some((_, icon, label)) = pages.iter().find(|entry| entry.0 == page).copied() {
                self.sidebar_item(ui, width, page, icon, label, Id::new(("tempo-preference-page", page.index())));
            }
        }

        ui.add_space(18.0);
        ui.label(RichText::new(tr!("YOUR APP")).size(10.0).strong().color(MUTED));
        ui.add_space(7.0);
        if let Some((_, icon, label)) = pages.iter().find(|entry| entry.0 == Page::About).copied() {
            self.sidebar_item(ui, width, Page::About, icon, label, Id::new("tempo-about-page"));
        }

        if self.owner_access() {
            ui.add_space(18.0);
            ui.label(RichText::new("OWNER").size(10.0).strong().color(MUTED));
            ui.add_space(7.0);
            if let Some((_, icon, label)) = pages.iter().find(|entry| entry.0 == Page::Owner).copied() {
                self.sidebar_item(ui, width, Page::Owner, icon, label, Id::new("tempo-owner-page"));
            }
        }

        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {
            ui.add_space(8.0);
            ui.label(RichText::new(format!("TEMPO {}", changelog::DISPLAY)).size(9.5).color(MUTED));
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
        });
    }

    fn sidebar_item(&mut self, ui: &mut Ui, width: f32, page: Page, icon: Icon, label: &'static str, id: Id) {
        let (rect, _) = ui.allocate_exact_size(vec2(width, 42.0), Sense::hover());
        let response = ui.interact(rect, id, Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
        if response.clicked() {
            self.open(ui.ctx(), page);
        }
        let selected = self.page == page;
        let hover = if calm() { f32::from(response.hovered()) } else { glide(ui.ctx(), id.with("hover"), 0.0, f32::from(response.hovered())) };
        let active = if calm() { f32::from(selected) } else { glide(ui.ctx(), id.with("active"), 0.0, f32::from(selected)) };
        let fill = CHROME.lerp_to_gamma(DOCK_ACTIVE, (active * 0.92 + hover * 0.22).min(1.0));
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

'@
$gui = $gui.Substring(0, $sidebarStart) + $newSidebar + $gui.Substring($sidebarEnd)
Write-Utf8 $guiPath $gui

# Patch the LIVE left taskbar. The older fn sidebar above is not rendered by App::update;
# App::update renders fn workspace_rail, so About and its scroll area belong here.
$gui = Read-Utf8 $guiPath
$railStart = $gui.IndexOf("    fn workspace_rail(&mut self, ui: &mut Ui, t: f32, paused: bool) {")
$railEnd = $gui.IndexOf("    fn top_navigation(", $railStart)
if ($railStart -lt 0 -or $railEnd -lt 0) {
    throw "Could not find the live workspace_rail method boundaries."
}
$newWorkspaceRail = @'
    fn workspace_rail(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        let width = ui.available_width();

        // Keep the Tempo identity fixed while only the navigation list scrolls.
        let (brand_row, _) = ui.allocate_exact_size(vec2(width, 64.0), Sense::hover());
        ui.painter().rect_filled(brand_row, 14.0, CARD);
        ui.painter().rect_stroke(brand_row, 14.0, Stroke::new(1.0_f32, LINE), StrokeKind::Inside);
        paint_mark(ui.painter(), Rect::from_center_size(brand_row.left_center() + vec2(27.0, 0.0), Vec2::splat(40.0)), t, 1.0, None);
        ui.painter().text(brand_row.left_center() + vec2(54.0, -7.0), Align2::LEFT_CENTER, "TEMPO", FontId::proportional(15.0), INK);
        ui.painter().text(brand_row.left_center() + vec2(54.0, 12.0), Align2::LEFT_CENTER, "RIVALS WORKSPACE", FontId::proportional(9.0), MUTED);

        ui.add_space(12.0);
        let footer_height = if self.saved.login.is_some() { 144.0 } else { 94.0 };
        let nav_height = (ui.available_height() - footer_height - 8.0).max(96.0);

        egui::ScrollArea::vertical()
            .id_salt("tempo-left-taskbar-scroll")
            .max_height(nav_height)
            .auto_shrink([false, false])
            .scroll_bar_visibility(egui::scroll_area::ScrollBarVisibility::AlwaysVisible)
            .show(ui, |ui| {
                ui.set_min_width(width);

                if self.ready() {
                    ui.label(RichText::new(tr!("WORKSPACE")).size(10.0).strong().color(MUTED));
                    ui.add_space(7.0);
                    self.workspace_rail_item(ui, Page::Library, Icon::Rows, tr!("Your macros"), "library");
                    self.workspace_rail_item(ui, Page::Maker, Icon::Plus, tr!("Make a macro"), "maker");
                    self.workspace_rail_item(ui, Page::Favorites, Icon::Pin, "Favorites", "favorites");
                    self.workspace_rail_item(ui, Page::Market, Icon::Grid, tr!("Discovery"), "discovery");
                }

                ui.add_space(18.0);
                ui.label(RichText::new("ACCOUNT").size(10.0).strong().color(MUTED));
                ui.add_space(7.0);
                self.workspace_rail_item(ui, Page::Account, Icon::Info, "Account", "account");
                self.workspace_rail_item(ui, Page::Settings, Icon::Sliders, tr!("Settings"), "settings");

                // About is a normal, always-visible app destination, never hidden in OWNER.
                ui.add_space(18.0);
                ui.label(RichText::new(tr!("YOUR APP")).size(10.0).strong().color(MUTED));
                ui.add_space(7.0);
                self.workspace_rail_item(ui, Page::About, Icon::Info, tr!("About"), "about");

                if self.page == Page::Creator {
                    ui.add_space(18.0);
                    ui.label(RichText::new("PROFILE").size(10.0).strong().color(MUTED));
                    ui.add_space(7.0);
                    self.workspace_rail_item(ui, Page::Creator, Icon::Info, "Creator profile", "creator");
                }

                if self.owner_access() {
                    ui.add_space(18.0);
                    ui.label(RichText::new("OWNER").size(10.0).strong().color(MUTED));
                    ui.add_space(7.0);
                    self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");
                }
            });

        // Playback/account controls stay pinned below the scrolling navigation.
        ui.add_space(8.0);
        ui.with_layout(Layout::bottom_up(Align::Min), |ui| {
            ui.add_space(8.0);
            ui.label(RichText::new(format!("TEMPO {}", changelog::DISPLAY)).size(9.5).color(MUTED));
            if self.saved.login.is_some() {
                ui.add_space(8.0);
                let (account, _) = ui.allocate_exact_size(vec2(width, 42.0), Sense::hover());
                self.account_at(ui, account, true);
            }
            ui.add_space(8.0);
            let (playback, _) = ui.allocate_exact_size(vec2(width, 60.0), Sense::hover());
            ui.painter().rect_filled(playback, 12.0, CARD);
            ui.painter().rect_stroke(playback, 12.0, Stroke::new(1.0_f32, LINE), StrokeKind::Inside);
            self.master(ui, playback.shrink2(vec2(8.0, 5.0)), paused, true);
        });
    }

'@
$gui = $gui.Substring(0, $railStart) + $newWorkspaceRail + $gui.Substring($railEnd)

# Remove the old outer scroll area. The fixed header/footer and the navigation-only
# scroll area are now laid out inside workspace_rail.
$panelStart = $gui.IndexOf('        egui::SidePanel::left("zyroflow_workspace_rail")')
$panelEnd = $gui.IndexOf("        let margin =", $panelStart)
if ($panelStart -lt 0 -or $panelEnd -lt 0) {
    throw "Could not find the live left taskbar SidePanel boundaries."
}
$newPanel = @'
        egui::SidePanel::left("zyroflow_workspace_rail")
            .exact_width(218.0)
            .resizable(false)
            .frame(Frame::new().fill(CHROME).stroke(Stroke::new(1.0_f32, LINE)).inner_margin(Margin::symmetric(14, 16)))
            .show(ctx, |ui| self.workspace_rail(ui, t, status.macros_disabled));
'@
$gui = $gui.Substring(0, $panelStart) + $newPanel + $gui.Substring($panelEnd)
Write-Utf8 $guiPath $gui

# Keep the GitHub release check visible throughout the app. The check runs at startup;
# a newer version is linked for manual download, never forced or auto-installed.
$gui = Read-Utf8 $guiPath
$githubState = @'
        let update = status.update_for(VERSION);
        let github_update = self.available_update.as_ref();
'@
$gui = Replace-Once $gui '        let update = status.update_for(VERSION);' $githubState "GitHub update banner state"
$gui = Replace-Once $gui '        if !status.macros_disabled && announcement.is_none() && update.is_none() {' '        if !status.macros_disabled && announcement.is_none() && update.is_none() && github_update.is_none() {' "GitHub update banner visibility"
$oldUpdateBlock = @'
            if let Some(version) = update {
                if api::RELEASES.is_empty() {
                    ui.label(tr!("Update {version} is available; the release page is not configured yet.", version));
                } else {
                    ui.hyperlink_to(tr!("Update to Tempo {version}", version), format!("{}/tag/v{version}", api::RELEASES));
                }
            }
'@
$newUpdateBlock = @'
            if let Some(available) = github_update {
                let url = available.url();
                ui.horizontal_wrapped(|ui| {
                    ui.label(format!("A new version of Tempo (v{}) is available.", available.version));
                    if !url.is_empty() {
                        ui.hyperlink_to("Download the new version of Tempo", url);
                    }
                });
            } else if let Some(version) = update {
                if api::RELEASES.is_empty() {
                    ui.label(format!("A new version of Tempo (v{version}) is available."));
                } else {
                    ui.horizontal_wrapped(|ui| {
                        ui.label(format!("A new version of Tempo (v{version}) is available."));
                        ui.hyperlink_to("Download the new version of Tempo", format!("{}/tag/v{version}", api::RELEASES));
                    });
                }
            }
'@
$gui = Replace-Once $gui $oldUpdateBlock $newUpdateBlock "app-wide download link"
Write-Utf8 $guiPath $gui

# Verify the rendered taskbar, not the unused legacy sidebar.
if (!$gui.Contains('.id_salt("tempo-left-taskbar-scroll")') -or
    !$gui.Contains('ScrollBarVisibility::AlwaysVisible') -or
    !$gui.Contains('self.workspace_rail_item(ui, Page::About, Icon::Info, tr!("About"), "about");') -or
    !$gui.Contains('self.master(ui, playback.shrink2(vec2(8.0, 5.0)), paused, true);')) {
    throw "Live left taskbar verification failed: scrollbar, About or pinned footer is missing."
}
if ($gui.Contains('id_salt("tempo-owner-sidebar-scroll")')) {
    throw "The obsolete whole-sidebar scroll area is still active."
}

# Keep the existing About/check_update implementation, but make its page title and update action clear.
$about = Read-Utf8 $aboutPath
$about = Replace-Once $about 'head(ui, "Tempo", "Your Roblox Rivals macro workspace", 0.0, |_| {});' 'head(ui, "About Tempo", "Version information, release notes and updates", 0.0, |_| {});' "About page title"
$about = Replace-Once $about 'ui.label(RichText::new("Windows desktop").color(MUTED));' 'ui.label(RichText::new("Windows  ·  macOS  ·  Linux").color(MUTED));' "About platform list"
$about = Replace-Once $about 'ui.heading("Keep Tempo up to date");' 'ui.heading("Version and updates");' "About update heading"
$about = Replace-Once $about 'ui.label(RichText::new("Check for the latest improvements and fixes.").color(MUTED));' 'ui.label(RichText::new("Check GitHub for the latest stable Tempo release.").color(MUTED));' "About update description"
$about = Replace-Once $about 'button(ui, Some(Icon::Repeat), "Check now", Kind::Primary)' 'button(ui, Some(Icon::Repeat), tr!("Check for updates"), Kind::Primary)' "About update button"
$about = Replace-Once $about 'ui.hyperlink_to("View update and release notes", url);' 'ui.hyperlink_to("Download the new version of Tempo", url);' "About download link"
$latestChangesAnchor = '                if let Some((current, earlier)) = self.changelog.split_first() {'
$latestChangesReplacement = '                ui.add_space(8.0);' + [Environment]::NewLine +
    '                ui.label(RichText::new("This checks the public GitHub release. If a newer version exists, open its release page to download it; installation is manual.").small().color(MUTED));' + [Environment]::NewLine +
    $latestChangesAnchor
$about = Replace-Once $about $latestChangesAnchor $latestChangesReplacement "full-width About update note"
Write-Utf8 $aboutPath $about

# The legacy locale cleanup runs earlier; restore the About button's fallback afterwards.
$localeDirectory = Join-Path $projectRoot "assets/lang"
if (!(Test-Path $localeDirectory)) { throw "Missing assets/lang directory." }
$localeFiles = @(Get-ChildItem -LiteralPath $localeDirectory -Filter "*.json" -File)
if ($localeFiles.Count -eq 0) { throw "No locale JSON files were found." }
foreach ($localeFile in $localeFiles) {
    $translations = [System.IO.File]::ReadAllText($localeFile.FullName, [System.Text.Encoding]::UTF8) | ConvertFrom-Json -AsHashtable
    if ($translations -isnot [System.Collections.IDictionary]) { throw "Invalid locale JSON: $($localeFile.Name)" }
    $changed = $false
    if (!$translations.Contains("Check for updates")) {
        $translations["Check for updates"] = "Check for updates"
        $changed = $true
    }
    if (!$translations.Contains("YOUR APP")) {
        $translations["YOUR APP"] = "YOUR APP"
        $changed = $true
    }
    if ($changed) {
        [System.IO.File]::WriteAllText($localeFile.FullName, (ConvertTo-Json -InputObject $translations -Depth 100) + [Environment]::NewLine, $utf8)
    }
}

# Structural guard: About must be reachable, owner remains API-gated, and update action is real.
if (!$gui.Contains("self.sidebar_item(ui, width, Page::About") -or
    !$gui.Contains("if self.owner_access()") -or
    !$about.Contains('tr!("Check for updates")') -or
    !$about.Contains("self.check_update(ui.ctx(), true);")) {
    throw "Final Tempo navigation or About/update verification failed."
}
if (!$gui.Contains('let github_update = self.available_update.as_ref();') -or
    !$gui.Contains('Download the new version of Tempo') -or
    !$gui.Contains('A new version of Tempo (v')) {
    throw "App-wide manual update prompt verification failed."
}
if (!$about.Contains('ui.hyperlink_to("Download the new version of Tempo", url);')) {
    throw "About page download link verification failed."
}
if (!$widgets.Contains('"tempo-inter"') -or !$widgets.Contains('include_bytes!("../assets/fonts/Inter.ttf")')) {
    throw "Inter was not registered as the proportional UI font."
}
Write-Host "Applied charcoal/plum palette, bundled Inter typography, About navigation and GitHub release checking."
