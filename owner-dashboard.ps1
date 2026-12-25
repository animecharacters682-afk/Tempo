param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
if (!(Test-Path $guiPath)) { throw "Could not find src/gui.rs under '$ProjectPath'." }

$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = [System.IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

function Replace-Once([string]$Source, [string]$Old, [string]$New, [string]$Label) {
    # PowerShell here-strings include a final newline; strip only that boundary so
    # exact source anchors still match whether the source file has a blank line after them.
    $Old = $Old.TrimEnd([char[]]@("`r", "`n"))
    $New = $New.TrimEnd([char[]]@("`r", "`n"))
    if ($Source.Contains($New)) { return $Source }
    if (!$Source.Contains($Old)) { throw "Could not locate the source anchor for $Label." }
    return $Source.Replace($Old, $New)
}

# The desktop app does not embed a Discord owner ID. The API is the authority.

$pagePattern = '(?s)(enum\s+Page\s*\{)(.*?)(\})'
$pageMatch = [regex]::Match($gui, $pagePattern)
if (!$pageMatch.Success) { throw "Could not find the Page enum in src/gui.rs." }
if ($pageMatch.Groups[2].Value -notmatch '\bOwner\b') {
    $body = $pageMatch.Groups[2].Value.TrimEnd()
    $replacement = $pageMatch.Groups[1].Value + $body + [Environment]::NewLine + '    Owner,' + [Environment]::NewLine + $pageMatch.Groups[3].Value
    $gui = $gui.Remove($pageMatch.Index, $pageMatch.Length).Insert($pageMatch.Index, $replacement)
}
Write-Host "Detected Page enum for Owner Dashboard: $($pageMatch.Value)"


$gui = Replace-Once $gui '    const COUNT: usize = 5;' '    const COUNT: usize = 6;' "page count"

$ownerTab = '(Self::Owner, Icon::Info, "Owner Dashboard"),'
if (!$gui.Contains($ownerTab)) {
    $tabsPattern = '(?s)(fn\s+tabs\(\)[^{]*\{\s*\[)(.*?)(\]\s*\})'
    $tabsMatch = [regex]::Match($gui, $tabsPattern)
    if (!$tabsMatch.Success) { throw "Could not locate Page::tabs() to add the Owner Dashboard navigation tab." }
    $body = $tabsMatch.Groups[2].Value.TrimEnd()
    $replacement = $tabsMatch.Groups[1].Value + $body + [Environment]::NewLine + '            ' + $ownerTab + [Environment]::NewLine + $tabsMatch.Groups[3].Value
    $gui = $gui.Remove($tabsMatch.Index, $tabsMatch.Length).Insert($tabsMatch.Index, $replacement)
}
Write-Host "Added the private Owner Dashboard navigation tab."

$gui = Replace-Once $gui '            Self::Library | Self::Settings | Self::About => None,' '            Self::Library | Self::Settings | Self::About | Self::Owner => None,' "Owner page loading label"

if (!$gui.Contains("owner_search: String")) {
    $searchField = [regex]::Match($gui, '(?m)^(?<indent>\s*)search:\s*String,')
    if (!$searchField.Success) { throw "Could not find the app search field for Owner Dashboard state." }
    $indent = $searchField.Groups["indent"].Value
    $newFields = $searchField.Value + [Environment]::NewLine +
        $indent + '/// Search query and edit/confirmation state for the private owner console.' + [Environment]::NewLine +
        $indent + 'owner_search: String,' + [Environment]::NewLine +
        $indent + 'owner_editing: Option<u64>,' + [Environment]::NewLine +
        $indent + 'owner_name: String,' + [Environment]::NewLine +
        $indent + 'owner_description: String,' + [Environment]::NewLine +
        $indent + 'owner_delete: Option<u64>,'
    $gui = $gui.Remove($searchField.Index, $searchField.Length).Insert($searchField.Index, $newFields)
}

if (!$gui.Contains("owner_search: String::new()")) {
    $searchInit = [regex]::Match($gui, '(?m)^(?<indent>\s*)search:\s*String::new\(\),')
    if (!$searchInit.Success) { throw "Could not find the app search initializer for Owner Dashboard state." }
    $indent = $searchInit.Groups["indent"].Value
    $newInit = $searchInit.Value + [Environment]::NewLine +
        $indent + 'owner_search: String::new(),' + [Environment]::NewLine +
        $indent + 'owner_editing: None,' + [Environment]::NewLine +
        $indent + 'owner_name: String::new(),' + [Environment]::NewLine +
        $indent + 'owner_description: String::new(),' + [Environment]::NewLine +
        $indent + 'owner_delete: None,'
    $gui = $gui.Remove($searchInit.Index, $searchInit.Length).Insert($searchInit.Index, $newInit)
}

if (!$gui.Contains("fn owner_access(&self) -> bool")) {
    $authMatch = [regex]::Match($gui, '(?ms)^    fn authorized\(&self\)\s*->\s*bool\s*\{.*?^    \}')
    if (!$authMatch.Success) { throw "Could not locate the authorized() function to add the owner access check." }
    $ownerAccess = @'
    
    /// The API grants admin only to authorized accounts; every mutation is authorized again server-side.
    fn owner_access(&self) -> bool {
        self.saved.login.as_ref().is_some_and(|login| login.admin)
    }
'@
    $gui = $gui.Insert($authMatch.Index + $authMatch.Length, $ownerAccess)
}

if (!$gui.Contains('Updated {} in Discovery.')) {
    $changedPattern = '(?ms)^                Reply::Changed\(Ok\(m\)\) => \{\s*.*?^                \}'
    $changedMatch = [regex]::Match($gui, $changedPattern)
    if (!$changedMatch.Success) { throw "Could not locate Reply::Changed(Ok(m)) in the API reply handler." }
    $changedBlock = @'
                Reply::Changed(Ok(m)) => {
                    if let Some(existing) = self.directory.iter_mut().find(|item| item.id == m.id) {
                        *existing = m.clone();
                    }
                    self.owner_editing = None;
                    if self.page == Page::Owner {
                        self.say(ctx, format!("Updated {} in Discovery.", m.name), false);
                    } else {
                        self.listing = None;
                        self.say(ctx, tr!("Saved {name} to Discovery.", name = m.name), false);
                        if self.page == Page::Maker {
                            self.open(ctx, Page::Market);
                        }
                    }
                }
'@
    $gui = $gui.Remove($changedMatch.Index, $changedMatch.Length).Insert($changedMatch.Index, $changedBlock.TrimEnd([char[]]@(13, 10)))
}

$gui = Replace-Once $gui '            if page == Page::Market && self.shot.is_none() && !self.fetching {' '            if matches!(page, Page::Market | Page::Owner) && self.shot.is_none() && !self.fetching {' "Owner catalogue loading"

if (!$gui.Contains('*page != Page::Owner || owner_access')) {
    $tabsLoop = [regex]::Match($gui, '(?m)^(?<indent>\s*)for \(page,\s*icon,\s*label\) in Page::tabs\(\) \{')
    if (!$tabsLoop.Success) { throw "Could not locate the Page::tabs() navigation loop." }
    $indent = $tabsLoop.Groups["indent"].Value
    $newLoop = $indent + 'let owner_access = self.owner_access();' + [Environment]::NewLine +
        $indent + 'for (page, icon, label) in Page::tabs().into_iter().filter(|(page, _, _)| *page != Page::Owner || owner_access) {'
    $gui = $gui.Remove($tabsLoop.Index, $tabsLoop.Length).Insert($tabsLoop.Index, $newLoop)
}

$ownerMethods = @'
    fn owner_denied(&mut self, ui: &mut Ui) {
        head(ui, "Owner Dashboard", "Private ZyroFlow administration", 0.0, |_| {});
        ui.add_space(18.0);
        ui.label(RichText::new("Access denied").size(20.0).strong().color(INK));
        ui.label(RichText::new("Your account does not have permission to view this page.").color(MUTED));
    }

    fn owner_dashboard(&mut self, ui: &mut Ui) {
        if !self.owner_access() {
            return self.owner_denied(ui);
        }

        egui::ScrollArea::vertical()
            .id_salt("owner-dashboard-scroll")
            .auto_shrink([false, false])
            .show(ui, |ui| {
        let ctx = ui.ctx().clone();
        let mut refresh = false;
        head(ui, "Owner Dashboard", "Private controls for the Discovery catalogue", 650.0, |ui| {
            if button(ui, None, "Refresh catalogue", Kind::Plain).clicked() {
                refresh = true;
            }
        });
        ui.horizontal(|ui| {
            ui.add(egui::TextEdit::singleline(&mut self.owner_search)
                .hint_text("Search names, authors and descriptions")
                .desired_width(320.0));
            if self.fetching {
                ui.spinner();
                ui.label(RichText::new("Loading catalogue").color(MUTED));
            } else {
                ui.label(RichText::new(format!("{} catalogue entries", self.directory.iter().filter(|m| m.id.is_some()).count())).color(MUTED));
            }
        });

        if refresh && !self.fetching {
            if let Some(token) = self.saved.login.as_ref().map(|login| login.token.clone()) {
                self.fetching = true;
                self.last_market_refresh = Instant::now();
                self.call(&ctx, move || Reply::Listed(api::list(&token)));
            }
        }

        let editing_macro = self.owner_editing.and_then(|id| self.directory.iter().find(|m| m.id == Some(id)).cloned());
        let mut save: Option<(u64, String, String)> = None;
        let mut cancel_edit = false;
        if let Some(m) = editing_macro {
            ui.add_space(10.0);
            ui.group(|ui| {
                ui.label(RichText::new(format!("Edit Discovery entry #{}", m.id.unwrap_or_default())).strong().color(INK));
                ui.add(egui::TextEdit::singleline(&mut self.owner_name).hint_text("Macro name"));
                ui.add(egui::TextEdit::multiline(&mut self.owner_description).desired_rows(3).hint_text("Description"));
                ui.horizontal(|ui| {
                    if button(ui, Some(Icon::Check), "Save changes", Kind::Primary).clicked() {
                        save = Some((m.id.unwrap_or_default(), self.owner_name.trim().to_owned(), self.owner_description.trim().to_owned()));
                    }
                    if button(ui, None, "Cancel", Kind::Plain).clicked() {
                        cancel_edit = true;
                    }
                });
            });
        } else if self.owner_editing.is_some() {
            self.owner_editing = None;
        }

        if cancel_edit {
            self.owner_editing = None;
        }
        if let Some((id, name, description)) = save {
            if name.is_empty() || name.chars().count() > 60 {
                self.say(&ctx, "Macro names must contain 1 to 60 characters.", true);
            } else if let (Some(login), Some(mut changed)) = (
                self.saved.login.as_ref(),
                self.directory.iter().find(|m| m.id == Some(id)).cloned()
            ) {
                changed.name = name;
                changed.description = description;
                let token = login.token.clone();
                self.say(&ctx, "Saving Discovery changes...", false);
                self.call(&ctx, move || Reply::Changed(api::change(&token, id, &changed)));
            }
        }

        let query = self.owner_search.trim().to_lowercase();
        let mut found: Vec<Macro> = self.directory.iter()
            .filter(|m| m.id.is_some())
            .filter(|m| {
                query.is_empty()
                    || m.name.to_lowercase().contains(&query)
                    || m.author.to_lowercase().contains(&query)
                    || m.description.to_lowercase().contains(&query)
            })
            .cloned()
            .collect();
        found.sort_by_key(|m| std::cmp::Reverse(m.updated));

        let mut edit_macro: Option<Macro> = None;
        let mut pin_macro: Option<(u64, bool)> = None;
        let mut remove_macro: Option<(u64, String)> = None;
        ui.add_space(10.0);
        if found.is_empty() {
            ui.label(RichText::new(if self.fetching { "Waiting for the Discovery catalogue..." } else { "No matching Discovery entries." }).color(MUTED));
        } else {
            ui.vertical(|ui| {
                for m in &found {
                    let id = m.id.unwrap_or_default();
                    ui.group(|ui| {
                        ui.horizontal(|ui| {
                            ui.vertical(|ui| {
                                ui.label(RichText::new(&m.name).strong().color(INK));
                                ui.label(RichText::new(format!("by {} · {} downloads · {} likes", m.author, m.downloads, m.likes)).small().color(MUTED));
                            });
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                let confirming = self.owner_delete == Some(id);
                                if button(ui, Some(Icon::Close), if confirming { "Confirm delete" } else { "Delete" }, if confirming { Kind::Primary } else { Kind::Plain }).clicked() {
                                    if confirming {
                                        remove_macro = Some((id, m.name.clone()));
                                        self.owner_delete = None;
                                    } else {
                                        self.owner_delete = Some(id);
                                    }
                                }
                                if confirming && button(ui, None, "Cancel", Kind::Plain).clicked() {
                                    self.owner_delete = None;
                                }
                                if button(ui, None, if m.discovery_pinned { "Unpin" } else { "Pin" }, Kind::Plain).clicked() {
                                    pin_macro = Some((id, !m.discovery_pinned));
                                }
                                if button(ui, Some(Icon::Edit), "Edit", Kind::Plain).clicked() {
                                    edit_macro = Some(m.clone());
                                }
                            });
                        });
                        if !m.description.is_empty() {
                            ui.label(RichText::new(&m.description).small().color(MUTED));
                        }
                    });
                    ui.add_space(5.0);
                }
            });
        }

        if let Some(m) = edit_macro {
            self.owner_editing = m.id;
            self.owner_name = m.name;
            self.owner_description = m.description;
            self.owner_delete = None;
        }
        if let Some((id, pinned)) = pin_macro {
            if let Some(login) = &self.saved.login {
                let token = login.token.clone();
                self.call(&ctx, move || Reply::Pinned(id, pinned, api::set_pinned(&token, id, pinned)));
            }
        }
        if let Some((id, name)) = remove_macro {
            if let Some(login) = &self.saved.login {
                let token = login.token.clone();
                self.say(&ctx, format!("Removing {name} from Discovery..."), false);
                self.call(&ctx, move || Reply::Removed(id, name, api::remove(&token, id)));
            }
        }
        });
    }

'@

$gui = Replace-Once $gui '    fn market(&mut self, ui: &mut Ui) {' ($ownerMethods + '    fn market(&mut self, ui: &mut Ui) {') "Owner Dashboard UI"

if (!$gui.Contains('Page::Owner => self.owner_dashboard(ui)')) {
    $marketRoute = [regex]::Match($gui, '(?m)^(?<indent>\s*)Page::Market\s*=>\s*self\.market\(ui\),')
    if (!$marketRoute.Success) { throw "Could not locate the Discovery page route to add Owner Dashboard routing." }
    $indent = $marketRoute.Groups["indent"].Value
    $ownerRoutes = $indent + 'Page::Owner if !self.owner_access() => self.owner_denied(ui),' + [Environment]::NewLine +
        $indent + 'Page::Owner => self.owner_dashboard(ui),' + [Environment]::NewLine +
        $marketRoute.Value
    $gui = $gui.Remove($marketRoute.Index, $marketRoute.Length).Insert($marketRoute.Index, $ownerRoutes)
}



# Put the Owner Dashboard link directly below the macro on/off card, as in the supplied layout.
# The sidebar uses a bottom-up layout, so this insertion order renders below playback and above the account card.
$ownerRailButton = '            self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");'
if ($gui.Contains($ownerRailButton)) {
    $gui = $gui.Replace($ownerRailButton, '')
}
$accountAnchor = @'
                self.account_at(ui, account, true);
            }
            ui.add_space(8.0);
            let (playback, _) = ui.allocate_exact_size(vec2(width, 60.0), Sense::hover());
'@
$accountReplacement = @'
                self.account_at(ui, account, true);
            }
            if self.owner_access() {
                ui.add_space(8.0);
                self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");
            }
            ui.add_space(8.0);
            let (playback, _) = ui.allocate_exact_size(vec2(width, 60.0), Sense::hover());
'@
if ($gui.Contains($accountAnchor)) {
    if (!$gui.Contains('self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");')) {
        $gui = $gui.Replace($accountAnchor, $accountReplacement)
    }
} elseif (!$gui.Contains('self.workspace_rail_item(ui, Page::Owner, Icon::Info, "Owner dashboard", "owner");')) {
    throw "Could not locate the workspace rail account/playback area for the Owner Dashboard entry."
}

# Allow the whole left rail to scroll when the available window height is short.
$oldRailShow = '.show(ctx, |ui| self.workspace_rail(ui, t, status.macros_disabled));'
$newRailShow = @'
.show(ctx, |ui| {
                egui::ScrollArea::vertical()
                    .id_salt("tempo-owner-sidebar-scroll")
                    .auto_shrink([false, false])
                    .show(ui, |ui| self.workspace_rail(ui, t, status.macros_disabled));
            });
'@
if ($gui.Contains($oldRailShow)) {
    $gui = $gui.Replace($oldRailShow, $newRailShow.Trim())
} elseif (!$gui.Contains('tempo-owner-sidebar-scroll')) {
    throw "Could not locate the left rail panel to make it scrollable."
}


if ($gui.Contains("OWNER_DISCORD_ID") -or $gui -match '\b\d{18,21}\b') {
    throw "The generated desktop client must not contain a Discord owner identifier."
}
[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))
Write-Host "Added the API-authorized Discovery administration dashboard."
