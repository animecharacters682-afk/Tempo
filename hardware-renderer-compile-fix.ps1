param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$mousePath = Join-Path $ProjectPath "src/gui/mouse.rs"
if (!(Test-Path $guiPath) -or !(Test-Path $mousePath)) { throw "Missing GUI source files." }

$gui = [System.IO.File]::ReadAllText($guiPath).Replace(([string][char]13 + [string][char]10), [string][char]10)
$mouse = [System.IO.File]::ReadAllText($mousePath).Replace(([string][char]13 + [string][char]10), [string][char]10)

# Ensure the layout-dependent geometry is declared inside board(), before it is used.
$boardStart = $gui.IndexOf("fn board(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32, layout: &str, side_buttons: u32)")
if ($boardStart -lt 0) { throw "Could not find the hardware-aware board() function." }
$unitIndex = $gui.IndexOf("let unit =", $boardStart)
if ($unitIndex -lt 0) { throw "Could not find the keyboard unit calculation." }
$beforeUnit = $gui.Substring($boardStart, $unitIndex - $boardStart)
if (!$beforeUnit.Contains("let keyboard_wide =")) {
    $geometry = @'
    let rows = keyboard_rows(layout);
    let keyboard_wide = rows.iter().map(|cells| cells.iter().map(|(_, _, wide)| *wide).sum::<f32>()).fold(0.0_f32, f32::max);
    let total_wide = keyboard_wide + 4.03;
'@
    $gui = $gui.Insert($unitIndex, $geometry)
}
$gui = $gui.Replace("/ WIDE).clamp(18.0, max_key).floor()", "/ total_wide).clamp(18.0, max_key).floor()")

# Replace the old 5-light mouse call with the 3 main buttons plus optional thumb buttons.
$buttonStart = $gui.IndexOf("    let buttons = [", $boardStart)
if ($buttonStart -lt 0) { throw "Could not find the keyboard canvas mouse button array." }
$oldPaintCall = "    mouse.paint(&painter, t, buttons);"
$newPaintCall = "    mouse.paint(&painter, t, buttons, front, back);"
$paintCall = $gui.IndexOf($oldPaintCall, $buttonStart)
if ($paintCall -ge 0) {
    $endBlock = $paintCall + $oldPaintCall.Length
    $buttonBlock = @'
    let buttons = [
        key(mouse.button(true), "Mouse1"),
        key(mouse.button(false), "Mouse2"),
        key(wheel, "Mouse3"),
    ];
    let front = if side_buttons >= 2 { Some(key(mouse.side(true), "Mouse5")) } else { None };
    let back = if side_buttons >= 1 { Some(key(mouse.side(false), "Mouse4")) } else { None };
    mouse.paint(&painter, t, buttons, front, back);
'@
    $gui = $gui.Substring(0, $buttonStart) + $buttonBlock + $gui.Substring($endBlock)
} elseif ($gui.IndexOf($newPaintCall, $buttonStart) -lt 0) {
    throw "Could not find either the legacy or updated keyboard canvas mouse.paint call."
}

# Mouse::paint accepts optional thumb lights; paint those controls only when present.
$paintStart = $mouse.IndexOf("pub(super) fn paint(&self, painter: &Painter, t: f32, [left, right, wheel]: [KeyLight; 3], front: Option<KeyLight>, back: Option<KeyLight>)")
if ($paintStart -lt 0) { throw "Could not find the updated optional-light mouse paint function." }
$oldFront = "        view.paint_thumb(painter, true, front);"
$oldBack = "        view.paint_thumb(painter, false, back);"
$newFront = "        if let Some(front) = front { view.paint_thumb(painter, true, front); }"
$newBack = "        if let Some(back) = back { view.paint_thumb(painter, false, back); }"
$mouse = $mouse.Replace($oldFront, $newFront)
$mouse = $mouse.Replace($oldBack, $newBack)
if ($mouse.Contains($oldFront) -or $mouse.Contains($oldBack)) { throw "Optional mouse thumb-light replacement did not apply." }

# A device without side buttons must not reserve or react to the thumb-button hitbox.
$mouse = $mouse.Replace(
    "let thumb = pose.side(true).union(pose.side(false)).expand(2.0);",
    "let thumb = if side_buttons == 0 { Rect::NOTHING } else { pose.side(true).union(pose.side(false)).expand(2.0) };"
)
$mouse = $mouse.Replace(
    "let target = preview || ui.rect_contains_pointer(thumb) || hold;",
    "let target = preview || (side_buttons > 0 && ui.rect_contains_pointer(thumb)) || hold;"
)

# Update the mouse renderer's unit-test fixture for its new side-button argument.
$oldMouseTest = 'Mouse::new(ui, center, 30.0, "")'
$newMouseTest = 'Mouse::new(ui, center, 30.0, "", 2)'
if ($mouse.Contains($oldMouseTest)) {
    $mouse = $mouse.Replace($oldMouseTest, $newMouseTest)
} elseif (!$mouse.Contains($newMouseTest)) {
    throw "Could not find the mouse test fixture that needs the side-button argument."
}

# Update the keyboard canvas unit-test call for its hardware-layout arguments.
$oldBoardTest = 'board(ui, &[], true, false, 0.0, 30.0);'
$newBoardTest = 'board(ui, &[], true, false, 0.0, 30.0, "100%", 2);'
if ($gui.Contains($oldBoardTest)) {
    $gui = $gui.Replace($oldBoardTest, $newBoardTest)
} elseif (!$gui.Contains($newBoardTest)) {
    throw "Could not find the board test call that needs keyboard layout and side-button arguments."
}

[System.IO.File]::WriteAllText($guiPath, $gui, $utf8)
[System.IO.File]::WriteAllText($mousePath, $mouse, $utf8)
Write-Host "Repaired keyboard layout geometry, mouse side-button rendering, and hardware-aware test fixtures."
