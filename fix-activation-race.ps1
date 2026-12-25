param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
if (!(Test-Path $guiPath)) { throw "Could not find src/gui.rs under '$ProjectPath'." }

$gui = [System.IO.File]::ReadAllText($guiPath).Replace("`r`n", "`n")

$oldWatcher = @'
            while let Some(shared) = status.upgrade() {
                let token = token.lock().unwrap().clone();
                if let Some(new) = api::client_status_for(token.as_deref()) {
                    last_success = Instant::now();
                    pause.store(new.macros_disabled || !new.authorized, Ordering::Relaxed);
                    let mut current = shared.lock().unwrap();
                    if new != *current {
                        *current = new;
                        ctx.request_repaint();
                    }
                } else if last_success.elapsed() > Duration::from_secs(30) {
                    // A prolonged network/API outage is not treated as authorization.
                    pause.store(true, Ordering::Relaxed);
                    ctx.request_repaint();
                }
                drop(shared);
                std::thread::sleep(STATUS_INTERVAL);
            }
'@ -replace "`r`n", "`n"

$newWatcher = @'
            while let Some(shared) = status.upgrade() {
                let requested_token = token.lock().unwrap().clone();
                if let Some(requested_token) = requested_token {
                    if let Some(new) = api::client_status_for(Some(&requested_token)) {
                        // Ignore a response for an old token if activation or logout happened while it was in flight.
                        if token.lock().unwrap().as_deref() == Some(requested_token.as_str()) {
                            last_success = Instant::now();
                            pause.store(new.macros_disabled || !new.authorized, Ordering::Relaxed);
                            let mut current = shared.lock().unwrap();
                            if new != *current {
                                *current = new;
                                ctx.request_repaint();
                            }
                        }
                    } else if token.lock().unwrap().as_deref() == Some(requested_token.as_str())
                        && last_success.elapsed() > Duration::from_secs(30)
                    {
                        // A prolonged network/API outage is not treated as authorization.
                        pause.store(true, Ordering::Relaxed);
                        ctx.request_repaint();
                    }
                } else {
                    // No session exists yet. Do not ask the API to check an empty token or
                    // publish an unauthenticated result that could race with a new activation.
                    pause.store(true, Ordering::Relaxed);
                }
                drop(shared);
                std::thread::sleep(STATUS_INTERVAL);
            }
'@ -replace "`r`n", "`n"

if ($gui.Contains($oldWatcher)) {
    $gui = $gui.Replace($oldWatcher, $newWatcher)
} elseif (!$gui.Contains($newWatcher)) {
    throw "Could not find the expected session status watcher; refusing to patch an unknown source version."
}

$oldActivation = @'
                Reply::Activated(Ok(login)) => {
                    self.activating = false;
                    match crate::credentials::save(&login.token) {
'@ -replace "`r`n", "`n"

$newActivation = @'
                Reply::Activated(Ok(login)) => {
                    self.activating = false;
                    // Discard any status response captured before this new token was installed.
                    *self.client_status.lock().unwrap() = api::ClientStatus::default();
                    match crate::credentials::save(&login.token) {
'@ -replace "`r`n", "`n"

if ($gui.Contains($oldActivation)) {
    $gui = $gui.Replace($oldActivation, $newActivation)
} elseif (!$gui.Contains($newActivation)) {
    throw "Could not find the activation success handler; refusing to patch an unknown source version."
}

[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))
Write-Host "Applied ZyroFlow activation/status race fix."
