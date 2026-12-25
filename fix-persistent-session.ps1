param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

# keyring 3 requires explicit persistent stores for each desktop platform.
$cargoPath = Join-Path $ProjectPath "Cargo.toml"
$cargo = [System.IO.File]::ReadAllText($cargoPath).Replace("`r`n", "`n")
$oldDependency = 'keyring = "3.6"'
$newDependency = 'keyring = { version = "3.6", features = ["apple-native", "windows-native", "sync-secret-service"] }'
if ($cargo.Contains($oldDependency)) {
    $cargo = $cargo.Replace($oldDependency, $newDependency)
} elseif (!$cargo.Contains($newDependency)) {
    throw "Could not find keyring dependency; refusing to build without persistent OS credential storage."
}
[System.IO.File]::WriteAllText($cargoPath, $cargo, $utf8)

$credentialsPath = Join-Path $ProjectPath "src/credentials.rs"
$credentials = [System.IO.File]::ReadAllText($credentialsPath).Replace("`r`n", "`n")
if (!$credentials.Contains("use crate::api::Login;")) {
    $anchor = '//! The eframe settings file only stores the public account profile, never the bearer token.'
    if (!$credentials.Contains($anchor)) { throw "Could not locate credential module header." }
    $credentials = $credentials.Replace($anchor, $anchor + "`n`nuse crate::api::Login;")
}
if (!$credentials.Contains("pub fn restore(profile: Option<Login>) -> Option<Login>")) {
$append = @'
/// Restores the account even if desktop preferences were not flushed before the previous close.
pub fn restore(profile: Option<Login>) -> Option<Login> {
    restore_with_token(profile, load())
}

fn restore_with_token(profile: Option<Login>, token: Option<String>) -> Option<Login> {
    let token = token.filter(|value| !value.trim().is_empty())?;
    Some(match profile {
        Some(mut login) => {
            login.token = token;
            login
        }
        None => Login {
            token,
            name: "Discord account".into(),
            avatar: String::new(),
            id: String::new(),
            admin: false,
        },
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn profile() -> Login {
        Login { token: String::new(), name: "Player".into(), avatar: "avatar".into(), id: "123".into(), admin: false }
    }

    #[test]
    fn restores_a_saved_session_when_profile_metadata_exists() {
        let login = restore_with_token(Some(profile()), Some("persisted-token".into())).unwrap();
        assert_eq!(login.token, "persisted-token");
        assert_eq!(login.name, "Player");
        assert_eq!(login.id, "123");
    }

    #[test]
    fn restores_a_saved_session_even_if_profile_metadata_was_not_flushed() {
        let login = restore_with_token(None, Some("persisted-token".into())).unwrap();
        assert_eq!(login.token, "persisted-token");
        assert_eq!(login.name, "Discord account");
        assert!(login.id.is_empty());
    }

    #[test]
    fn does_not_restore_an_empty_or_missing_token() {
        assert!(restore_with_token(Some(profile()), None).is_none());
        assert!(restore_with_token(None, Some("  ".into())).is_none());
    }
}
'@
    $credentials = $credentials.TrimEnd() + "`n`n" + $append + "`n"
}
[System.IO.File]::WriteAllText($credentialsPath, $credentials, $utf8)

$guiPath = Join-Path $ProjectPath "src/gui.rs"
$gui = [System.IO.File]::ReadAllText($guiPath).Replace("`r`n", "`n")
$oldRestore = @'
        // Session tokens are not stored in eframe's preferences. Restore them from the OS credential vault.
        if shot.is_none() {
            if let Some(login) = saved.login.as_mut() {
                login.token = crate::credentials::load().unwrap_or_default();
                if login.token.is_empty() { saved.login = None; }
            }
        }
'@
$newRestore = @'
        // The OS keychain is authoritative. Recover the session even if profile metadata
        // was not flushed to desktop preferences before the previous close.
        if shot.is_none() {
            saved.login = crate::credentials::restore(saved.login.take());
        }
'@
$oldRestore = $oldRestore.Replace("`r`n", "`n")
$newRestore = $newRestore.Replace("`r`n", "`n")
if ($gui.Contains($oldRestore)) {
    $gui = $gui.Replace($oldRestore, $newRestore)
} elseif (!$gui.Contains("crate::credentials::restore(saved.login.take())")) {
    throw "Could not find the saved-session startup code in src/gui.rs."
}
[System.IO.File]::WriteAllText($guiPath, $gui, $utf8)

Write-Host "Enabled persistent native OS credential stores and robust saved-session recovery."
