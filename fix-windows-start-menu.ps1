[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path (Resolve-Path -LiteralPath $ProjectPath).Path "src/gui.rs"
if (!(Test-Path -LiteralPath $guiPath)) { throw "Tempo GUI source was not found: $guiPath" }
$gui = [IO.File]::ReadAllText($guiPath)

$pattern = '(?s)#\[cfg\(windows\)\]\s*fn ensure_start_menu_shortcut\(\) \{.*?\n\}(?=\r?\n\s*fn should_hide_to_tray)'
$matches = [regex]::Matches($gui, $pattern)
if ($matches.Count -ne 1) { throw "Could not uniquely locate the Windows Start Menu shortcut function (found $($matches.Count))." }

$replacement = @'
#[cfg(windows)]
fn ensure_start_menu_shortcut() {
    use std::os::windows::process::CommandExt;
    let Ok(executable) = std::env::current_exe() else { return };
    let script = r#"
$ErrorActionPreference = 'Stop'
$exe = $env:TEMPO_START_MENU_EXE
if ([string]::IsNullOrWhiteSpace($exe) -or !(Test-Path -LiteralPath $exe)) { exit 2 }
$programs = [Environment]::GetFolderPath('Programs')
if ([string]::IsNullOrWhiteSpace($programs)) { exit 3 }
New-Item -ItemType Directory -Force -Path $programs | Out-Null
$shell = New-Object -ComObject WScript.Shell

# Remove stale Tempo/ZyroFlow Start Menu links from earlier 1.00 builds.
# Do not touch executable files in Downloads or the user's macro data.
$roots = @($programs, [Environment]::GetFolderPath('CommonPrograms')) | Where-Object { ![string]::IsNullOrWhiteSpace($_) -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
foreach ($root in $roots) {
    Get-ChildItem -LiteralPath $root -Filter '*.lnk' -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
        $base = [IO.Path]::GetFileNameWithoutExtension($_.Name)
        if ($base -match '^(?i:Tempo|ZyroFlow)(?:[ _-].+|\.exe)$' -and $base -ne 'Tempo') {
            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            return
        }
        try {
            $old = $shell.CreateShortcut($_.FullName)
            $target = [IO.Path]::GetFullPath($old.TargetPath)
            $targetName = [IO.Path]::GetFileName($target)
            if (($targetName -ieq 'Tempo.exe' -or $targetName -ieq 'zyroflow.exe') -and $target -ine $exe) {
                Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue
            }
        } catch {
            # An unrelated or malformed shortcut is left untouched.
        }
    }
}

$link = Join-Path $programs 'Tempo.lnk'
$shortcut = $shell.CreateShortcut($link)
$shortcut.TargetPath = $exe
$shortcut.WorkingDirectory = Split-Path -LiteralPath $exe -Parent
$shortcut.IconLocation = "$exe,0"
$version = $env:TEMPO_START_MENU_VERSION
if ([string]::IsNullOrWhiteSpace($version)) { throw 'Tempo version was not provided to Start Menu registration.' }
$shortcut.Description = "Tempo desktop macro workspace ($version)"
$shortcut.Save()
if (!(Test-Path -LiteralPath $link)) { throw "Tempo Start Menu shortcut was not created: $link" }
$verified = $shell.CreateShortcut($link)
if ([IO.Path]::GetFullPath($verified.TargetPath) -ine [IO.Path]::GetFullPath($exe)) {
    throw "Tempo Start Menu shortcut points to the wrong executable."
}
"#;
    // Resolve Windows PowerShell by its system path rather than relying on PATH.
    let powershell = std::env::var_os("WINDIR")
        .map(|root| std::path::PathBuf::from(root)
            .join("System32")
            .join("WindowsPowerShell")
            .join("v1.0")
            .join("powershell.exe"))
        .filter(|path| path.is_file())
        .unwrap_or_else(|| std::path::PathBuf::from("powershell.exe"));

    // Finish registration before the window is ready, so immediate Start/Search queries
    // cannot race a detached process that has not created Tempo.lnk yet.
    let result = std::process::Command::new(powershell)
        .args(["-NoLogo", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-STA", "-ExecutionPolicy", "Bypass", "-Command", script])
        .env("TEMPO_START_MENU_EXE", executable)
        .env("TEMPO_START_MENU_VERSION", env!("CARGO_PKG_VERSION"))
        .creation_flags(0x08000000)
        .output();

    let diagnostic = match result {
        Ok(output) if output.status.success() => None,
        Ok(output) => Some(format!(
            "Tempo Start Menu registration failed ({}).\\nstdout: {}\\nstderr: {}",
            output.status,
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        )),
        Err(error) => Some(format!("Tempo could not launch Windows PowerShell: {error}")),
    };
    if let Some(diagnostic) = diagnostic {
        let _ = std::fs::write(std::env::temp_dir().join("Tempo-Start-Menu.log"), diagnostic);
    } else {
        let _ = std::fs::remove_file(std::env::temp_dir().join("Tempo-Start-Menu.log"));
    }
}
'@

$gui = $gui.Remove($matches[0].Index, $matches[0].Length).Insert($matches[0].Index, $replacement.TrimEnd())
$requiredFragments = @(
    '$env:TEMPO_START_MENU_VERSION',
    "'Tempo.lnk'",
    '$shortcut.Save()',
    'Test-Path -LiteralPath $link',
    '-ExecutionPolicy", "Bypass"',
    'Tempo-Start-Menu.log',
    '.env("TEMPO_START_MENU_VERSION", env!("CARGO_PKG_VERSION"))',
    'Remove-Item -LiteralPath $_.FullName'
)
foreach ($fragment in $requiredFragments) {
    if (!$gui.Contains($fragment)) {
        throw "Updated Start Menu shortcut cleanup verification failed: missing $fragment"
    }
}
[IO.File]::WriteAllText($guiPath, $gui, [Text.UTF8Encoding]::new($false))
Write-Host "Updated Tempo's Start Menu shortcut, removed stale Tempo links, and kept user executable files untouched."
