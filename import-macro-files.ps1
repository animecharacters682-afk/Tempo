[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path (Resolve-Path -LiteralPath $ProjectPath).Path "src/gui.rs"
if (!(Test-Path -LiteralPath $guiPath)) { throw "Could not find the ZyroFlow GUI source: $guiPath" }

$utf8 = [Text.UTF8Encoding]::new($false)
$nl = [Environment]::NewLine
$gui = [IO.File]::ReadAllText($guiPath)

$libraryStart = $gui.IndexOf("    fn library(&mut self, ui: &mut Ui, paused: bool) {")
if ($libraryStart -lt 0) { throw "Could not locate the Your Macros page." }
$libraryEnd = $gui.IndexOf("    fn take_recording(", $libraryStart)
if ($libraryEnd -lt 0) { throw "Could not locate the end of the Your Macros page." }
$library = $gui.Substring($libraryStart, $libraryEnd - $libraryStart)

# Add an obvious multi-file import action beside Paste, including when the library is empty.
$oldState = "        let (mut paste, mut rest) = (false, false);"
$newState = "        let (mut paste, mut rest, mut import_macro) = (false, false, false);"
$stateOldCount = [regex]::Matches($library, [regex]::Escape($oldState)).Count
if ($stateOldCount -eq 1) {
    $library = $library.Replace($oldState, $newState)
} elseif ($stateOldCount -ne 0 -or !$library.Contains($newState)) {
    throw "Could not safely add the macro import button state."
}

$pasteLine = '            paste = button(ui, Some(Icon::Paste), tr!("Paste a macro"), Kind::Quiet).clicked();'
$importLine = '            import_macro = button(ui, None, "Import Macro", Kind::Quiet).clicked();'
if (!$library.Contains($importLine)) {
    if ([regex]::Matches($library, [regex]::Escape($pasteLine)).Count -ne 1) {
        throw "Could not locate the Paste a macro button."
    }
    $library = $library.Replace($pasteLine, $pasteLine + $nl + $importLine)
}
if (!$library.Contains("let (mut paste, mut rest, mut import_macro)") -or !$library.Contains($importLine)) {
    throw "The visible macro import button was not installed."
}

# Reuse the validated macro-file reader. Imported macros remain disabled and Discovery-only data is stripped.
$importBlock = @(
    "        if import_macro {"
    "            let files = rfd::FileDialog::new()"
    '                .set_title("Import Macro")'
    '                .add_filter("Macro files", &["lore"])'
    "                .pick_files();"
    "            if let Some(files) = files {"
    "                for file in files {"
    "                    self.import_file(ui.ctx(), &file);"
    "                }"
    "            }"
    "        }"
) -join $nl

if (!$library.Contains("if import_macro {")) {
    $pasteAt = $library.IndexOf("ViewportCommand::RequestPaste")
    if ($pasteAt -lt 0) { throw "Could not locate the paste action before the library's empty state." }
    $emptyAt = $library.IndexOf("if self.saved.macros.is_empty() {", $pasteAt)
    if ($emptyAt -lt 0) { throw "Could not locate the empty-library return after the paste action." }
    $lineStart = $library.LastIndexOf([char]10, $emptyAt)
    $lineStart = if ($lineStart -lt 0) { 0 } else { $lineStart + 1 }
    $library = $library.Insert($lineStart, $importBlock + $nl)
}
if (!$library.Contains(".pick_files()") -or !$library.Contains("self.import_file(ui.ctx(), &file);")) {
    throw "The macro file picker does not call the validated import handler."
}

# Keep the live board responsive while ZyroFlow is the active window, but do not repaint the full
# UI over Roblox or another app. The engine input hook keeps tracking in the background; the latest
# state is drawn as soon as ZyroFlow regains focus. This avoids stealing game rendering time.
$oldPoll = "ui.ctx().request_repaint_after(Duration::from_millis(16));"
$newPoll = @(
    "if ui.ctx().input(|i| i.focused) {"
    "    ui.ctx().request_repaint_after(Duration::from_millis(33));"
    "}"
) -join $nl
$pollOldCount = [regex]::Matches($library, [regex]::Escape($oldPoll)).Count
$focusPollCount = [regex]::Matches($library, [regex]::Escape("if ui.ctx().input(|i| i.focused) {")).Count
if ($pollOldCount -eq 1 -and $focusPollCount -eq 0) {
    $library = $library.Replace($oldPoll, $newPoll)
} elseif ($pollOldCount -eq 0 -and $focusPollCount -eq 0) {
    # The legacy 16 ms poll is no longer inserted by the disabled sound patch.
    # Install only the intended 30 Hz focused-window refresh needed by the live board.
    $librarySignature = "    fn library(&mut self, ui: &mut Ui, paused: bool) {"
    if ([regex]::Matches($library, [regex]::Escape($librarySignature)).Count -ne 1) {
        throw "Could not safely insert the live board refresh into Your Macros."
    }
    if ($library.Contains("request_repaint_after(Duration::from_millis(")) {
        throw "Found an unexpected live-board refresh cadence; refusing to overwrite it."
    }
    $library = $library.Replace($librarySignature, $librarySignature + $nl + $newPoll)
} elseif ($pollOldCount -ne 0 -or $focusPollCount -ne 1) {
    throw "Could not safely make the live keyboard repaint focus-aware."
}
$library = $library.Replace(
    "        // Keep the keyboard monitor responsive while another app has focus.",
    "        // Keep the live board smooth here; pause whole-window redraws while a game is focused elsewhere."
)
if (!$library.Contains("if ui.ctx().input(|i| i.focused) {") -or
    !$library.Contains("ui.ctx().request_repaint_after(Duration::from_millis(33));")) {
    throw "The focus-aware visualizer refresh was not applied."
}

$gui = $gui.Substring(0, $libraryStart) + $library + $gui.Substring($libraryEnd)
[IO.File]::WriteAllText($guiPath, $gui, $utf8)

Write-Host "Macro file import button installed; keyboard visualizer repaint is 30 Hz."
