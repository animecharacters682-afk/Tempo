param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"

$apiPath = Join-Path $ProjectPath "src/api.rs"
$guiPath = Join-Path $ProjectPath "src/gui.rs"

if (!(Test-Path $apiPath) -or !(Test-Path $guiPath)) {
    throw "Could not find the ZyroFlow Rust source files under '$ProjectPath'."
}

$api = [System.IO.File]::ReadAllText($apiPath).Replace("`r`n", "`n")

$oldLike = @'
pub fn set_liked(token: &str, id: u64, liked: bool) -> Result<(u64, bool), Failed> {
    let mut request = if liked {
        agent().post(format!("{}/macros/{id}/like", base()))
    } else {
        agent().delete(format!("{}/macros/{id}/like", base()))
    };
    request = request.header("authorization", format!("Bearer {token}"));
    let response: serde_json::Value = read(&answer(request.send_empty())?)?;
    let count = response["likes"].as_u64().ok_or_else(|| Failed::Said("The Discovery API did not return a like count.".into()))?;
    Ok((count, response["liked"].as_bool().unwrap_or(liked)))
}
'@ -replace "`r`n", "`n"

$newLike = @'
pub fn set_liked(token: &str, id: u64, liked: bool) -> Result<(u64, bool), Failed> {
    let url = format!("{}/macros/{id}/like", base());
    let authorization = format!("Bearer {token}");
    let sent = if liked {
        agent().post(url).header("authorization", authorization).send_empty()
    } else {
        agent().delete(url).header("authorization", authorization).call()
    };
    let response: serde_json::Value = read(&answer(sent)?)?;
    let count = response["likes"].as_u64().ok_or_else(|| Failed::Said("The Discovery API did not return a like count.".into()))?;
    Ok((count, response["liked"].as_bool().unwrap_or(liked)))
}
'@ -replace "`r`n", "`n"

$oldPin = @'
pub fn set_pinned(token: &str, id: u64, pinned: bool) -> Result<(), Failed> {
    let mut request = if pinned {
        agent().post(format!("{}/admin/macros/{id}/pin", base()))
    } else {
        agent().delete(format!("{}/admin/macros/{id}/pin", base()))
    };
    request = request.header("authorization", format!("Bearer {token}"));
    answer(request.send_empty()).map(drop)
}
'@ -replace "`r`n", "`n"

$newPin = @'
pub fn set_pinned(token: &str, id: u64, pinned: bool) -> Result<(), Failed> {
    let url = format!("{}/admin/macros/{id}/pin", base());
    let authorization = format!("Bearer {token}");
    let sent = if pinned {
        agent().post(url).header("authorization", authorization).send_empty()
    } else {
        agent().delete(url).header("authorization", authorization).call()
    };
    answer(sent).map(drop)
}
'@ -replace "`r`n", "`n"

if (!$api.Contains($oldLike)) { throw "Could not locate the expected set_liked function; refusing to patch an unknown source version." }
if (!$api.Contains($oldPin)) { throw "Could not locate the expected set_pinned function; refusing to patch an unknown source version." }

$api = $api.Replace($oldLike, $newLike).Replace($oldPin, $newPin)
[System.IO.File]::WriteAllText($apiPath, $api, [System.Text.UTF8Encoding]::new($false))

$gui = [System.IO.File]::ReadAllText($guiPath)
$gui = $gui.Replace(
    "button(ui, None, like_label, Kind::Plain)",
    "button(ui, None, &like_label, Kind::Plain)"
)
$gui = $gui.Replace(
    "line(ui, card, 1, &title, about, 200.0)",
    "line(ui, card, 1, &title, &about, 200.0)"
)

$gateMarker = "    /// What the library and Discovery show until a settings code has given ZyroFlow the player's keys."
if (!$gui.Contains($gateMarker)) { throw "Could not find the GUI gate insertion point; refusing to patch an unknown source version." }

$authorizationGate = @'
    /// Keeps the Library, Discovery and Maker behind Zyro Central authorization.
    fn authorization_gate(&mut self, ui: &mut Ui) {
        head(ui, "Connect to Zyro Central", "Join Zyro Central, verify your account, and activate ZyroFlow with a private code from EvilZyro.", 560.0, |_| {});
        Frame::new().fill(CARD).stroke(Stroke::new(1.0_f32, LINE)).corner_radius(14).inner_margin(Margin::same(22)).show(ui, |ui| {
            ui.set_width(ui.available_width());
            ui.heading("Unlock ZyroFlow");
            ui.label(RichText::new("1. Join Zyro Central.  2. Complete verification.  3. Open #macro-code and ask EvilZyro for your activation code.").color(MUTED));
            ui.add_space(12.0);
            ui.horizontal_wrapped(|ui| {
                if button(ui, None, "Open in Discord app", Kind::Primary).clicked() {
                    self.open_discord_app(ui.ctx());
                }
                if button(ui, None, "Open in browser", Kind::Plain).clicked() {
                    self.open_discord_browser(ui.ctx());
                }
            });
            ui.add_space(12.0);
            ui.label("Activation code (valid for 20 minutes)");
            ui.horizontal(|ui| {
                ui.add(egui::TextEdit::singleline(&mut self.activation_code)
                    .hint_text("ZYRO-XXXXX-XXXXX")
                    .desired_width(240.0));
                let response = ui.add_enabled(
                    !self.activating,
                    egui::Button::new(if self.activating { "Checking…" } else { "Activate ZyroFlow" }),
                );
                if response.clicked() {
                    self.activate(ui.ctx());
                }
            });
            ui.label(RichText::new("Your code is single-use and is delivered privately by EvilZyro.").small().color(MUTED));
        });
    }

'@ -replace "`r`n", "`n"

$gui = $gui.Replace($gateMarker, $authorizationGate + $gateMarker)
[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))

Write-Host "Applied ZyroFlow compile fixes to api.rs and gui.rs."
