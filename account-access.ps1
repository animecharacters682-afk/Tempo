param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
if (!(Test-Path $guiPath)) { throw "Could not find src/gui.rs under '$ProjectPath'." }

$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = [System.IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

# Access requires a non-empty saved token AND a successful server membership check.
$authorizationPattern = '(?s)    fn authorized\(&self\) -> bool \{\s*self\.saved\.login\.as_ref\(\)\.is_some_and\(\|login\| !login\.token\.is_empty\(\)\)\s*\}'
$authorizationReplacement = @'
    fn authorized(&self) -> bool {
        if self.shot.is_some() {
            return self.saved.login.as_ref().is_some_and(|login| !login.token.is_empty());
        }
        let has_session = self.saved.login.as_ref().is_some_and(|login| !login.token.is_empty());
        let status = self.client_status.lock().unwrap();
        has_session && status.checked && status.authorized
    }
'@
if (!$gui.Contains("has_session && status.checked && status.authorized")) {
    $before = $gui
    $gui = [regex]::Replace($gui, $authorizationPattern, $authorizationReplacement, 1)
    if ($gui -eq $before) { throw "Could not locate the current authorization function." }
}

# Replace the complete logout function by its source boundaries; the old exact-text patch was too brittle.
$logoutPattern = '(?s)    fn log_out\(&mut self, ctx: &egui::Context\) \{.*?\n    \}(?=\n\n    fn take_replies)'
$logoutReplacement = @'
    fn log_out(&mut self, ctx: &egui::Context) {
        if let Some(login) = self.saved.login.take() {
            *self.session_token.lock().unwrap() = None;
            crate::credentials::clear();
            *self.client_status.lock().unwrap() = api::ClientStatus::default();
            self.engine.remote_pause().store(true, Ordering::Relaxed);
            std::thread::spawn(move || api::log_out(&login.token));
            self.sync();
            self.say(ctx, "Discord account disconnected. You can now connect a different account with a new code.", false);
        }
    }
'@
if (!$gui.Contains("Discord account disconnected. You can now connect a different account")) {
    $before = $gui
    $gui = [regex]::Replace($gui, $logoutPattern, $logoutReplacement, 1)
    if ($gui -eq $before) { throw "Could not locate the current logout function." }
}
$gui = $gui.Replace('button(ui, None, "Log out", Kind::Plain)', 'button(ui, None, "Switch Discord account", Kind::Plain)')

# clean-interface.ps1 creates top_navigation before this patch runs.
$navStart = $gui.IndexOf("    fn top_navigation(")
$navEnd = $gui.IndexOf("    fn account_at(", $navStart)
if ($navStart -lt 0 -or $navEnd -lt 0) {
    throw "Could not locate the ZyroFlow navigation boundaries."
}
$newNavigation = @'
    fn top_navigation(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        let authorized = self.authorized();
        ui.horizontal(|ui| {
            let (brand_area, _) = ui.allocate_exact_size(vec2(154.0, 42.0), Sense::hover());
            brand(ui, brand_area, t);
            ui.add_space(8.0);
            ui.vertical(|ui| {
                ui.label(RichText::new("RIVALS WORKSPACE").size(10.0).strong().color(MUTED));
                ui.label(RichText::new("Create  ·  Organize  ·  Play").size(12.0).color(MUTED));
            });
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if authorized {
                    let (account_area, _) = ui.allocate_exact_size(vec2(150.0, 38.0), Sense::hover());
                    self.account_at(ui, account_area, true);
                    ui.add_space(8.0);
                    let (status_area, _) = ui.allocate_exact_size(vec2(178.0, 38.0), Sense::hover());
                    self.master(ui, status_area, paused, false);
                } else {
                    ui.label(RichText::new("ACCOUNT ACTIVATION REQUIRED").small().strong().color(MUTED));
                }
            });
        });

        if authorized {
            ui.add_space(10.0);
            ui.horizontal_wrapped(|ui| {
                for (page, icon, label) in Page::tabs() {
                    if button(ui, Some(icon), label, if self.page == page { Kind::Primary } else { Kind::Plain }).clicked() {
                        self.open(ui.ctx(), page);
                    }
                }
            });
        }
    }

'@
$gui = $gui.Substring(0, $navStart) + $newNavigation + $gui.Substring($navEnd)

# This pattern exists only in the central page renderer, not the clipboard event match.
$pagePattern = '(?s)match self\.page \{\s*Page::Library if !self\.authorized\(\) => self\.authorization_gate\(ui\),\s*Page::Market if !self\.authorized\(\) => self\.authorization_gate\(ui\),\s*Page::Maker if !self\.authorized\(\) => self\.authorization_gate\(ui\),'
$pageReplacement = @'
match self.page {
                        _ if !self.authorized() => self.authorization_gate(ui),
'@
if (!$gui.Contains("_ if !self.authorized() => self.authorization_gate(ui),")) {
    $before = $gui
    $gui = [regex]::Replace($gui, $pagePattern, $pageReplacement, 1)
    if ($gui -eq $before) { throw "Could not locate the central page renderer's existing authorization guards." }
}

[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))
Write-Host "Applied robust Discord account switching and an authorization wall across every page."
