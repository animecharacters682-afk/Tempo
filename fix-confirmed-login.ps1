param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$apiPath = Join-Path $ProjectPath "src/api.rs"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
if (!(Test-Path $apiPath) -or !(Test-Path $guiPath)) {
    throw "Could not find the ZyroFlow API and GUI Rust sources."
}

$api = [System.IO.File]::ReadAllText($apiPath).Replace("`r`n", "`n")
$apiMarker = @'
/// Redeems the one-time EvilZyro code. The backend binds the session to the Discord member who requested it.
pub fn redeem_code(code: &str) -> Result<Login, Failed> {
    let device_id = format!("{}-{}", std::env::consts::OS, std::process::id());
    let device_name = if cfg!(target_os = "windows") { "Windows PC" } else { std::env::consts::OS };
    let sent = agent().post(format!("{}/activation/redeem", base())).content_type("application/json").send(serde_json::json!({
        "code": code.trim(),
        "deviceId": device_id,
        "deviceName": device_name,
    }).to_string());
    let given: serde_json::Value = read(&answer(sent)?)?;
    let token = given["token"].as_str().ok_or_else(|| Failed::Said(tr!("ZyroFlow's API did not return an activation session").into()))?;
    who(token.to_owned(), &given["user"])
}
'@ -replace "`r`n", "`n"

$apiAdded = $apiMarker + @'


/// Confirms the app has saved and accepted the session; only then does EvilZyro send a success DM.
pub fn confirm_activation(token: &str) -> Result<(), Failed> {
    let sent = agent().post(format!("{}/activation/confirm", base()))
        .header("authorization", format!("Bearer {token}"))
        .send_empty();
    answer(sent).map(drop)
}
'@ -replace "`r`n", "`n"

if (!$api.Contains("pub fn confirm_activation(")) {
    if (!$api.Contains($apiMarker)) { throw "Could not find redeem_code function; refusing to patch a different source version." }
    $api = $api.Replace($apiMarker, $apiAdded)
    [System.IO.File]::WriteAllText($apiPath, $api, [System.Text.UTF8Encoding]::new($false))
}

$gui = [System.IO.File]::ReadAllText($guiPath).Replace("`r`n", "`n")
$guiOld = @'
                        Ok(()) => {
                            *self.session_token.lock().unwrap() = Some(login.token.clone());
                            self.activation_code.clear();
                            self.saved.login = Some(login.clone());
                            self.say(ctx, format!("Welcome to ZyroFlow, {}. Your account is authorized.", login.name), false);
                            self.sync();
                            ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
                        }
'@ -replace "`r`n", "`n"

$guiNew = @'
                        Ok(()) => {
                            *self.session_token.lock().unwrap() = Some(login.token.clone());
                            self.activation_code.clear();
                            self.saved.login = Some(login.clone());
                            self.say(ctx, format!("Welcome to ZyroFlow, {}. Your account is authorized.", login.name), false);
                            self.sync();
                            // Notify EvilZyro only after the desktop has validated the session and saved it securely.
                            let confirmation_token = login.token.clone();
                            std::thread::spawn(move || {
                                for attempt in 0..3 {
                                    match api::confirm_activation(&confirmation_token) {
                                        Ok(()) => break,
                                        Err(error) => {
                                            eprintln!("[ZYROFLOW_ACTIVATION_CONFIRM_FAILED] {error:?}");
                                            if attempt < 2 { std::thread::sleep(Duration::from_secs(2)); }
                                        }
                                    }
                                }
                            });
                            ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
                        }
'@ -replace "`r`n", "`n"

if (!$gui.Contains("api::confirm_activation(&confirmation_token)")) {
    if (!$gui.Contains($guiOld)) { throw "Could not find the activation success handler; refusing to patch a different source version." }
    $gui = $gui.Replace($guiOld, $guiNew)
    [System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))
}

Write-Host "Applied confirmed-login notification patch."
