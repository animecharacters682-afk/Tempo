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
$shortcut.Description = 'Tempo desktop macro workspace (1.10.3)'
$shortcut.Save()
"#;
    let _ = std::process::Command::new("powershell.exe")
        .args(["-NoLogo", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-STA", "-Command", script])
        .env("TEMPO_START_MENU_EXE", executable)
        .creation_flags(0x08000000)
        .spawn();
}
'@

$gui = $gui.Remove($matches[0].Index, $matches[0].Length).Insert($matches[0].Index, $replacement.TrimEnd())
$requiredFragments = @(
    'Tempo desktop macro workspace (1.10.3)',
    "'Tempo.lnk'",
    'Remove-Item -LiteralPath $_.FullName'
)
foreach ($fragment in $requiredFragments) {
    if (!$gui.Contains($fragment)) {
        throw "Updated Start Menu shortcut cleanup verification failed: missing $fragment"
    }
}
[IO.File]::WriteAllText($guiPath, $gui, [Text.UTF8Encoding]::new($false))
Write-Host "Updated Tempo's Start Menu shortcut, removed stale Tempo links, and kept user executable files untouched."
