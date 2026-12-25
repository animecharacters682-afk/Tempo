[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ProjectPath).Path
$utf8 = [Text.UTF8Encoding]::new($false)
$crlf = [string][char]13 + [char]10
$lf = [string][char]10

function Replace-Exactly([string]$Source, [string]$Old, [string]$New, [string]$Label) {
    # The build source archive and PowerShell here-strings may use different line endings.
    # Normalize source and snippets before matching to avoid false misses on Windows.
    $normalizedSource = $Source.Replace($crlf, $lf).Replace($([char]13), $lf)
    $oldText = $Old.TrimEnd().Replace($crlf, $lf).Replace($([char]13), $lf)
    $newText = $New.TrimEnd().Replace($crlf, $lf).Replace($([char]13), $lf)
    $count = [regex]::Matches($normalizedSource, [regex]::Escape($oldText)).Count
    if ($count -eq 1) { return $normalizedSource.Replace($oldText, $newText) }
    if ($count -eq 0 -and $normalizedSource.Contains($newText)) { return $normalizedSource }
    throw "$Label did not match the expected source exactly once after line-ending normalization (found $count)."
}

# An authenticated status payload must explicitly report true/false authorization.
# An older/partial JSON response must not be deserialized as authorized=false.
$apiPath = Join-Path $root "src/api.rs"
$api = [IO.File]::ReadAllText($apiPath).Replace($crlf, $lf)

$statusMarker = "pub fn client_status_for(token: Option<&str>) -> Option<ClientStatus> {"
$parseHelper = @'
fn parse_client_status(body: &[u8], authenticated: bool) -> Option<ClientStatus> {
    let value: serde_json::Value = serde_json::from_slice(body).ok()?;
    if authenticated && value.get("authorized").and_then(serde_json::Value::as_bool).is_none() {
        return None;
    }
    let mut status: ClientStatus = serde_json::from_value(value).ok()?;
    status.checked = true;
    Some(status)
}
'@
if (!$api.Contains("fn parse_client_status(body: &[u8], authenticated: bool)")) {
    if (!$api.Contains($statusMarker)) { throw "Could not find the client-status API function." }
    $api = $api.Replace($statusMarker, $parseHelper.TrimEnd() + $lf + $lf + $statusMarker)
}

$oldStatusBody = @'
    let mut status: ClientStatus = serde_json::from_slice(&reply.body_mut().with_config().limit(8192).read_to_vec().ok()?).ok()?;
    status.checked = true;
    Some(status)
'@
$newStatusBody = @'
    let body = reply.body_mut().with_config().limit(8192).read_to_vec().ok()?;
    parse_client_status(&body, token.is_some_and(|value| !value.is_empty()))
'@
$api = Replace-Exactly $api $oldStatusBody $newStatusBody "Authenticated client-status parsing"

$testMarker = @'
    #[test]
    fn a_picture_comes_only_from_discord_and_is_cut_round() {
'@
$testAddition = @'
    #[test]
    fn authenticated_status_requires_an_explicit_authorization_boolean() {
        assert!(parse_client_status(br#"{"macros_disabled":false}"#, true).is_none());
        assert!(parse_client_status(br#"{"authorized":"true"}"#, true).is_none());
        assert!(parse_client_status(br#"{"authorized":false}"#, true).is_some_and(|status| !status.authorized));
        assert!(parse_client_status(br#"{"authorized":true}"#, true).is_some_and(|status| status.authorized));
        assert!(parse_client_status(br#"{"macros_disabled":false}"#, false).is_some());
    }

    #[test]
    fn a_picture_comes_only_from_discord_and_is_cut_round() {
'@
if (!$api.Contains("fn authenticated_status_requires_an_explicit_authorization_boolean()")) {
    $api = Replace-Exactly $api $testMarker $testAddition "Authenticated status regression test"
}
if (!$api.Contains("fn parse_client_status(body: &[u8], authenticated: bool)") -or
    !$api.Contains("parse_client_status(&body, token.is_some_and(|value| !value.is_empty()))") -or
    !$api.Contains("fn authenticated_status_requires_an_explicit_authorization_boolean()")) {
    throw "Client-status protection was not fully applied."
}
[IO.File]::WriteAllText($apiPath, $api, $utf8)

# Keep local Rivals settings through a temporary/expired authorization session.
# They are still bound to their original Discord ID and are cleared when another account signs in.
$guiPath = Join-Path $root "src/gui.rs"
$gui = [IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

$oldStartupWithoutLogin = @'
            } else {
                app.saved.settings.clear();
                app.saved.settings_owner.clear();
                app.read_settings();
            }
'@
$newStartupWithoutLogin = @'
            } else {
                // Keep the locally stored code while signed out. Its Discord owner is checked on the next sign-in.
                app.read_settings();
            }
'@
$gui = Replace-Exactly $gui $oldStartupWithoutLogin $newStartupWithoutLogin "Startup settings retention while signed out"

$accountMarker = "    fn switch_account_preferences(&mut self, next: &Login) {"
$accountHelper = @'
    fn keep_settings_for_account(&mut self, next: &Login) {
        if self.saved.settings_owner != next.id {
            self.saved.settings.clear();
            self.saved.settings_owner.clear();
            self.read_settings();
        }
    }

'@
if (!$gui.Contains("fn keep_settings_for_account(&mut self, next: &Login)")) {
    if (!$gui.Contains($accountMarker)) { throw "Could not find the account preference switch." }
    $gui = $gui.Replace($accountMarker, $accountHelper + $accountMarker)
}

$oldLoginReply = @'
                Reply::LoggedIn(Ok(login)) => {
                    self.logging_in = None;
                    self.switch_account_preferences(&login);
                    if self.saved.login.as_ref().is_some_and(|old| old.id != login.id) {
                        self.saved.settings.clear();
                        self.saved.settings_owner.clear();
                        self.read_settings();
                    }
'@
$newLoginReply = @'
                Reply::LoggedIn(Ok(login)) => {
                    self.logging_in = None;
                    // Do not let a stale authorization result from the previous token log out this account.
                    *self.client_status.lock().unwrap() = api::ClientStatus::default();
                    self.keep_settings_for_account(&login);
                    self.switch_account_preferences(&login);
'@
$gui = Replace-Exactly $gui $oldLoginReply $newLoginReply "Account login settings ownership"

$oldActivationReply = @'
                            self.switch_account_preferences(&login);
                            *self.session_token.lock().unwrap() = Some(login.token.clone());
                            self.activation_code.clear();
                            self.saved.settings.clear();
                            self.saved.settings_owner.clear();
                            self.read_settings();
                            self.saved.login = Some(login.clone());
'@
$newActivationReply = @'
                            self.keep_settings_for_account(&login);
                            self.switch_account_preferences(&login);
                            *self.session_token.lock().unwrap() = Some(login.token.clone());
                            self.activation_code.clear();
                            self.saved.login = Some(login.clone());
'@
$gui = Replace-Exactly $gui $oldActivationReply $newActivationReply "Account activation settings retention"

$oldNamedReply = @'
                Reply::Named(Ok(now)) => {
                    self.switch_account_preferences(&now);
                    if self.saved.login.as_ref().is_some_and(|login| login.id != now.id) {
                        self.saved.settings.clear();
                        self.saved.settings_owner.clear();
                        self.read_settings();
                    }
'@
$newNamedReply = @'
                Reply::Named(Ok(now)) => {
                    self.keep_settings_for_account(&now);
                    self.switch_account_preferences(&now);
'@
$gui = Replace-Exactly $gui $oldNamedReply $newNamedReply "Refreshed account settings ownership"

$oldStatusExpiry = @'
        if status.checked && !status.authorized && self.saved.login.is_some() {
            self.save_active_account_preferences();
            self.saved.login = None;
            *self.session_token.lock().unwrap() = None;
            crate::credentials::clear();
            self.saved.settings.clear();
            self.saved.settings_owner.clear();
            self.read_settings();
            self.engine.remote_pause().store(true, Ordering::Relaxed);
            self.sync();
            if self.page != Page::Settings { self.open(ctx, Page::Settings); }
            self.say(ctx, "Your Zyro Central authorization is no longer active. Rejoin and get a new code from #macro-code.", true);
        }
'@
$newStatusExpiry = @'
        if status.checked && !status.authorized && self.saved.login.is_some() {
            self.save_active_account_preferences();
            self.saved.login = None;
            *self.session_token.lock().unwrap() = None;
            crate::credentials::clear();
            // Keep the local settings code for the same Discord account. A different account
            // is checked by keep_settings_for_account() before it can use these binds.
            self.engine.remote_pause().store(true, Ordering::Relaxed);
            self.sync();
            if self.page != Page::Settings { self.open(ctx, Page::Settings); }
            self.say(ctx, "Your authorization is no longer active. Your Rivals settings code is kept on this PC for the same account.", true);
        }
'@
$gui = Replace-Exactly $gui $oldStatusExpiry $newStatusExpiry "Authorization expiry settings retention"

$oldPublishedExpiry = @'
                Reply::Published(Err(Failed::LoggedOut)) | Reply::Changed(Err(Failed::LoggedOut)) | Reply::Named(Err(Failed::LoggedOut)) => {
                    self.save_active_account_preferences();
                    if self.saved.login.take().is_some() {
                        *self.session_token.lock().unwrap() = None;
                        crate::credentials::clear();
                        self.saved.settings.clear();
                        self.saved.settings_owner.clear();
                        self.read_settings();
                        self.sync();
                        if self.page != Page::Settings { self.open(ctx, Page::Settings); }
                        self.say(ctx, "Your Tempo authorization expired. Generate a new code in #macro-code.", true);
                    }
                }
'@
$newPublishedExpiry = @'
                Reply::Published(Err(Failed::LoggedOut)) | Reply::Changed(Err(Failed::LoggedOut)) | Reply::Named(Err(Failed::LoggedOut)) => {
                    self.save_active_account_preferences();
                    if self.saved.login.take().is_some() {
                        *self.session_token.lock().unwrap() = None;
                        crate::credentials::clear();
                        self.sync();
                        if self.page != Page::Settings { self.open(ctx, Page::Settings); }
                        self.say(ctx, "Your Tempo authorization expired. Your local Rivals settings are kept for the same account.", true);
                    }
                }
'@
$gui = Replace-Exactly $gui $oldPublishedExpiry $newPublishedExpiry "Discovery session expiry settings retention"

$oldRemovedExpiry = @'
                Reply::Removed(_, _, Err(Failed::LoggedOut)) => {
                    self.save_active_account_preferences();
                    self.saved.login = None;
                    *self.session_token.lock().unwrap() = None;
                    crate::credentials::clear();
                    self.saved.settings.clear();
                    self.saved.settings_owner.clear();
                    self.read_settings();
                    self.sync();
                    if self.page != Page::Settings { self.open(ctx, Page::Settings); }
                    self.say(ctx, "Your Tempo authorization expired. Generate a new code in #macro-code.", true);
                }
'@
$newRemovedExpiry = @'
                Reply::Removed(_, _, Err(Failed::LoggedOut)) => {
                    self.save_active_account_preferences();
                    self.saved.login = None;
                    *self.session_token.lock().unwrap() = None;
                    crate::credentials::clear();
                    self.sync();
                    if self.page != Page::Settings { self.open(ctx, Page::Settings); }
                    self.say(ctx, "Your Tempo authorization expired. Your local Rivals settings are kept for the same account.", true);
                }
'@
$gui = Replace-Exactly $gui $oldRemovedExpiry $newRemovedExpiry "Removed-macro session expiry settings retention"

# Persist the complete Saved record on the existing 3-second autosave, not only account preferences.
$oldAutosave = @'
            if let Some(storage) = frame.storage_mut() {
                // Only app preferences are flushed here. Macro content and gameplay
                // sequences retain the existing normal save lifecycle.
                eframe::set_value(storage, "zyroflow.account.preferences", &self.saved.account_preferences);
                storage.flush();
            }
'@
$newAutosave = @'
            if let Some(storage) = frame.storage_mut() {
                // Persist the whole local state, including the Rivals settings code, every autosave cycle.
                eframe::App::save(self, storage);
                eframe::set_value(storage, "zyroflow.account.preferences", &self.saved.account_preferences);
                storage.flush();
            }
'@
$gui = Replace-Exactly $gui $oldAutosave $newAutosave "Complete local-state autosave"

if (!$gui.Contains("fn keep_settings_for_account(&mut self, next: &Login)") -or
    !$gui.Contains("Your Rivals settings code is kept on this PC") -or
    !$gui.Contains("eframe::App::save(self, storage);")) {
    throw "Local settings retention and autosave checks were not fully applied."
}
[IO.File]::WriteAllText($guiPath, $gui, $utf8)

Write-Host "Protected authorization parsing, retained same-account settings after session expiry, and autosaved the complete local state."
