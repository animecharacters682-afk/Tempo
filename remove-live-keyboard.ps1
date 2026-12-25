[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
$projectRoot = (Resolve-Path -LiteralPath $ProjectPath).Path
$guiPath = Join-Path $projectRoot "src/gui.rs"
if (!(Test-Path -LiteralPath $guiPath)) { throw "Could not find ZyroFlow GUI source: $guiPath" }

$utf8 = [Text.UTF8Encoding]::new($false)
$nl = [Environment]::NewLine
$gui = [IO.File]::ReadAllText($guiPath)

# Keep the live keyboard and mouse board on Your Macros, where the user requested it.
$libraryStart = $gui.IndexOf("    fn library(&mut self, ui: &mut Ui, paused: bool) {")
if ($libraryStart -lt 0) { throw "Could not locate the Your Macros page." }
$libraryEnd = $gui.IndexOf("    fn take_recording(", $libraryStart)
if ($libraryEnd -lt 0) { throw "Could not locate the end of the Your Macros page." }
$library = $gui.Substring($libraryStart, $libraryEnd - $libraryStart)

# The old combined patch also wired the live board here. Keep that visual behavior
# without applying its rejected sound changes.
$liveCall = "detected_mouse_side_buttons, &live_inputs, true)"
$staticCall = "detected_mouse_side_buttons, &[], true)"
$liveCount = [regex]::Matches($library, [regex]::Escape($liveCall)).Count
$staticCount = [regex]::Matches($library, [regex]::Escape($staticCall)).Count
if ($liveCount -eq 0 -and $staticCount -eq 2) {
    $library = $library.Replace($staticCall, $liveCall)
} elseif ($liveCount -ne 2 -or $staticCount -ne 0) {
    throw "Expected two live keyboard board calls on Your Macros; found live=$liveCount static=$staticCount."
}

# Ensure the held-input snapshot is refreshed by Your Macros itself.
if (!$library.Contains("let live_inputs = self.engine.held_inputs();")) {
    $librarySignature = "    fn library(&mut self, ui: &mut Ui, paused: bool) {"
    if ([regex]::Matches($library, [regex]::Escape($librarySignature)).Count -ne 1) {
        throw "Could not safely insert the Your Macros live-input snapshot."
    }
    $library = $library.Replace($librarySignature, $librarySignature + $nl + "        let live_inputs = self.engine.held_inputs();")
}
if (!$library.Contains("let live_inputs = self.engine.held_inputs();") -or
    !$library.Contains("ui.ctx().request_repaint_after(Duration::from_millis(33));")) {
    throw "Your Macros live keyboard monitor must remain enabled at 30 Hz."
}

$gui = $gui.Substring(0, $libraryStart) + $library + $gui.Substring($libraryEnd)

# Macro Studio is Page::Maker. Remove its entire live monitor and its 60 Hz repaint loop.
$makerStart = $gui.IndexOf("    fn maker(&mut self, ui: &mut Ui) {")
if ($makerStart -lt 0) { throw "Could not locate the Macro Studio page." }
$makerEnd = $gui.IndexOf("    fn owner_denied(", $makerStart)
if ($makerEnd -lt 0) { throw "Could not locate the end of the Macro Studio page." }
$maker = $gui.Substring($makerStart, $makerEnd - $makerStart)

$visualStart = $maker.IndexOf("        // The reader runs on its own thread")
$pageStart = if ($visualStart -ge 0) {
    $maker.IndexOf("        let page = egui::ScrollArea::vertical().auto_shrink(false);", $visualStart)
} else {
    -1
}

if ($visualStart -ge 0 -and $pageStart -gt $visualStart) {
    $maker = $maker.Remove($visualStart, $pageStart - $visualStart)
} elseif ($visualStart -ge 0 -or $maker.Contains("studio live keyboard and mouse") -or
          $maker.Contains("engine.held_inputs()") -or $maker.Contains("live_inputs")) {
    throw "Could not safely remove the complete Macro Studio live input panel."
}

if ($maker.Contains("studio live keyboard and mouse") -or
    $maker.Contains("engine.held_inputs()") -or
    $maker.Contains("live_inputs") -or
    $maker.Contains("request_repaint_after(Duration::from_millis(16))")) {
    throw "Macro Studio still contains live input polling or its forced 60 Hz repaint."
}

$gui = $gui.Substring(0, $makerStart) + $maker + $gui.Substring($makerEnd)
# Remove translation entries for the two labels that no longer exist in Macro Studio.
$languagesPath = Join-Path $projectRoot "assets/lang"
if (!(Test-Path -LiteralPath $languagesPath)) { throw "Could not find ZyroFlow language files: $languagesPath" }
$obsoleteTexts = @("LIVE INPUT", "Press any key or mouse button to light it up")
foreach ($file in Get-ChildItem -LiteralPath $languagesPath -File -Filter "*.json") {
    $translations = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json -AsHashtable
    if ($translations -isnot [System.Collections.IDictionary]) {
        throw "Language file is not a flat translation map: $($file.Name)"
    }
    $changed = $false
    foreach ($phrase in $obsoleteTexts) {
        if ($translations.Contains($phrase)) {
            [void]$translations.Remove($phrase)
            $changed = $true
        }
    }
    if ($changed) {
        $json = $translations | ConvertTo-Json -Depth 100
        [IO.File]::WriteAllText($file.FullName, $json + $nl, $utf8)
    }
}

[IO.File]::WriteAllText($guiPath, $gui, $utf8)
Write-Host "Removed the live keyboard/mouse panel and 60 Hz polling from Macro Studio; Your Macros keeps its 30 Hz live monitor."
