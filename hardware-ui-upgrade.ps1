param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)
$lf = [Environment]::NewLine
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$mousePath = Join-Path $ProjectPath "src/gui/mouse.rs"
if (!(Test-Path $guiPath) -or !(Test-Path $mousePath)) { throw "Could not find the ZyroFlow GUI or mouse renderer." }
$gui = [System.IO.File]::ReadAllText($guiPath).Replace(([string][char]13 + [string][char]10), [string][char]10)
$mouse = [System.IO.File]::ReadAllText($mousePath).Replace(([string][char]13 + [string][char]10), [string][char]10)

if (!$gui.Contains("hardware_keyboard_layout: Option<String>")) {
    $anchor = "    appearance: Appearance,"
    if (!$gui.Contains($anchor)) { throw "Saved settings structure changed." }
    $gui = $gui.Replace($anchor, $anchor + $lf + "    hardware_keyboard_layout: Option<String>," + $lf + "    hardware_mouse_side_buttons: Option<u32>,")
}
if (!$gui.Contains("hardware_keyboard_layout: None,")) {
    $anchor = "            appearance: Appearance::default(),"
    if (!$gui.Contains($anchor)) { throw "Saved defaults changed." }
    $gui = $gui.Replace($anchor, $anchor + $lf + "            hardware_keyboard_layout: None," + $lf + "            hardware_mouse_side_buttons: None,")
}

$methodsStart = $gui.IndexOf("    fn refresh_hardware(&mut self, ctx: &egui::Context)")
$methodsEnd = $gui.IndexOf("    fn preferences(&mut self, ui: &mut Ui)", $methodsStart)
if ($methodsStart -lt 0 -or $methodsEnd -lt 0) { throw "Could not locate injected hardware Settings methods." }
$newMethods = @'
    fn refresh_hardware(&mut self, ctx: &egui::Context) {
        if self.hardware_scanning { return; }
        self.hardware_scanning = true;
        self.hardware_error = None;
        let sender = self.hardware_sender.clone();
        let ctx = ctx.clone();
        std::thread::spawn(move || {
            let _ = sender.send(hardware::scan());
            ctx.request_repaint();
        });
    }

    fn take_hardware(&mut self) {
        while let Ok(result) = self.hardware_results.try_recv() {
            self.hardware_scanning = false;
            self.hardware_last_scan = Some(Instant::now());
            match result {
                Ok(snapshot) => { self.hardware_snapshot = snapshot; self.hardware_error = None; }
                Err(error) => self.hardware_error = Some(error),
            }
        }
    }

    fn hardware_panel(&mut self, ui: &mut Ui) {
        let scanning = self.hardware_scanning;
        let snapshot = self.hardware_snapshot.clone();
        let error = self.hardware_error.clone();
        let detected_layout = snapshot.keyboards.iter().find_map(|device| device.layout.clone());
        let detected_side_buttons = snapshot.mice.iter().find_map(|device| device.side_buttons);
        let mut refresh = false;
        card(ui, |ui| {
            ui.horizontal(|ui| {
                ui.heading("Detected devices");
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    let label = if scanning { "Scanning…" } else { "Scan again" };
                    if button(ui, None, label, if scanning { Kind::Quiet } else { Kind::Plain }).clicked() && !scanning { refresh = true; }
                });
            });
            ui.label(RichText::new("Scans connected devices at startup using Windows device names and hardware IDs. This is local hardware detection, not key or click recording.").small().color(MUTED));
            ui.add_space(10.0);
            if scanning { note(ui, Icon::Info, "Detecting keyboard and mouse…", MUTED); }
            if let Some(error) = &error {
                note(ui, Icon::Warning, error, INK);
            } else {
                Self::hardware_device_group(ui, "Keyboard", &snapshot.keyboards, false);
                ui.add_space(10.0);
                Self::hardware_device_group(ui, "Mouse", &snapshot.mice, true);
                ui.add_space(10.0);
                ui.label(RichText::new("Windows input language").strong());
                if snapshot.layouts.is_empty() { ui.label(RichText::new("Unknown").color(MUTED)); }
                else { for layout in &snapshot.layouts { ui.label(layout); } }
            }
            ui.separator();
            ui.label(RichText::new("Macro canvas hardware").strong());
            let detected_layout_label = detected_layout.as_deref().unwrap_or("Unknown");
            let mut layout_choice = self.saved.hardware_keyboard_layout.clone().unwrap_or_else(|| "__AUTO__".to_owned());
            let selected_layout = if layout_choice == "__AUTO__" { format!("Auto detect · {detected_layout_label}") } else { format!("Manual · {layout_choice}") };
            egui::ComboBox::from_label("Physical keyboard size")
                .selected_text(selected_layout)
                .show_ui(ui, |ui| {
                    ui.selectable_value(&mut layout_choice, "__AUTO__".to_owned(), format!("Auto detect · {detected_layout_label}"));
                    for size in ["40%", "60%", "65%", "75%", "TKL", "96%", "100%"] {
                        ui.selectable_value(&mut layout_choice, size.to_owned(), size);
                    }
                });
            self.saved.hardware_keyboard_layout = if layout_choice == "__AUTO__" { None } else { Some(layout_choice) };
            let detected_mouse_label = detected_side_buttons.map_or_else(|| "Unknown".to_owned(), |count| format!("{count} side button(s)"));
            let mut side_choice = self.saved.hardware_mouse_side_buttons.map_or_else(|| "__AUTO__".to_owned(), |count| count.to_string());
            let selected_mouse = if side_choice == "__AUTO__" { format!("Auto detect · {detected_mouse_label}") } else { format!("Manual · {side_choice} side button(s)") };
            egui::ComboBox::from_label("Mouse side buttons")
                .selected_text(selected_mouse)
                .show_ui(ui, |ui| {
                    ui.selectable_value(&mut side_choice, "__AUTO__".to_owned(), format!("Auto detect · {detected_mouse_label}"));
                    for count in [0_u32, 1, 2] {
                        ui.selectable_value(&mut side_choice, count.to_string(), format!("{count} side button(s)"));
                    }
                });
            self.saved.hardware_mouse_side_buttons = if side_choice == "__AUTO__" { None } else { side_choice.parse::<u32>().ok() };
            ui.label(RichText::new("Choose how many side-button mapping slots your mouse uses. If Windows cannot identify them, set the count manually. Your choice stays saved on this PC.").small().color(MUTED));
        });
        if refresh { self.refresh_hardware(ui.ctx()); }
    }

    fn hardware_device_group(ui: &mut Ui, title: &str, devices: &[hardware::Device], is_mouse: bool) {
        ui.label(RichText::new(title).strong());
        if devices.is_empty() { ui.label(RichText::new("No device detected.").color(MUTED)); return; }
        for device in devices {
            ui.horizontal_wrapped(|ui| {
                let name = if device.name.trim().is_empty() { "Unknown model" } else { device.name.as_str() };
                ui.label(RichText::new(name).strong());
                if !device.manufacturer.trim().is_empty() && !device.manufacturer.eq_ignore_ascii_case("(standard system devices)") {
                    ui.label(RichText::new(format!("· {}", device.manufacturer)).color(MUTED));
                }
            });
            if !device.model_source.trim().is_empty() {
                ui.label(RichText::new(format!("Identification: {}", device.model_source)).small().color(MUTED));
            }
            if !device.vendor_id.is_empty() || !device.product_id.is_empty() {
                ui.label(RichText::new(format!("Hardware VID/PID: {}:{}", if device.vendor_id.is_empty() { "????" } else { &device.vendor_id }, if device.product_id.is_empty() { "????" } else { &device.product_id })).small().color(MUTED));
            }
            if is_mouse {
                ui.label(RichText::new(device.side_buttons.map_or_else(|| "Side buttons: Unknown".to_owned(), |count| format!("Side buttons: {count}"))).small().color(MUTED));
                ui.label(RichText::new(device.buttons.map_or_else(|| "Total buttons: Unknown".to_owned(), |count| format!("Total buttons reported by Windows: {count}"))).small().color(MUTED));
            } else {
                ui.label(RichText::new(format!("Physical size: {}", device.layout.as_deref().unwrap_or("Unknown"))).small().color(MUTED));
            }
            if !device.hardware_id.is_empty() { ui.label(RichText::new(format!("Device ID: {}", device.hardware_id)).small().color(MUTED)); }
        }
    }

'@
$gui = $gui.Substring(0, $methodsStart) + $newMethods + $gui.Substring($methodsEnd)
$gui = $gui.Replace("if self.page == Page::Settings && self.shot.is_none() && !self.hardware_scanning", "if self.shot.is_none() && !self.hardware_scanning")

$boardAnchor = "fn keyboard_card(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32) -> Option<(usize, Input)> {"
if (!$gui.Contains("const BOARD_60:")) {
    if (!$gui.Contains($boardAnchor)) { throw "Could not locate keyboard canvas." }
    $boards = @'
const BOARD_40: &[&[(&str, &str, f32)]] = &[
    &[("Escape","Esc",1.0),("1","",1.0),("2","",1.0),("3","",1.0),("4","",1.0),("5","",1.0),("6","",1.0),("7","",1.0),("8","",1.0),("9","",1.0),("0","",1.0),("Backspace","Back",1.5)],
    &[("Tab","",1.25),("Q","",1.0),("W","",1.0),("E","",1.0),("R","",1.0),("T","",1.0),("Y","",1.0),("U","",1.0),("I","",1.0),("O","",1.0),("P","",1.0),("Backslash","\\",1.25)],
    &[("LControl","Ctrl",1.25),("A","",1.0),("S","",1.0),("D","",1.0),("F","",1.0),("G","",1.0),("H","",1.0),("J","",1.0),("K","",1.0),("L","",1.0),("Enter","",1.5)],
    &[("LShift","Shift",1.5),("Z","",1.0),("X","",1.0),("C","",1.0),("V","",1.0),("B","",1.0),("N","",1.0),("M","",1.0),("Comma",",",1.0),("Space","",2.0),("Period",".",1.0),("Slash","/",1.0)],
];
const BOARD_60: &[&[(&str, &str, f32)]] = &[
    &[("Escape","Esc",1.0),("Grave","Backtick",1.0),("1","",1.0),("2","",1.0),("3","",1.0),("4","",1.0),("5","",1.0),("6","",1.0),("7","",1.0),("8","",1.0),("9","",1.0),("0","",1.0),("Minus","-",1.0),("Equals","=",1.0),("Backspace","Back",2.0)],
    &[("Tab","",1.5),("Q","",1.0),("W","",1.0),("E","",1.0),("R","",1.0),("T","",1.0),("Y","",1.0),("U","",1.0),("I","",1.0),("O","",1.0),("P","",1.0),("LeftBracket","[",1.0),("RightBracket","]",1.0),("Backslash","\\",1.5)],
    &[("CapsLock","Caps",1.75),("A","",1.0),("S","",1.0),("D","",1.0),("F","",1.0),("G","",1.0),("H","",1.0),("J","",1.0),("K","",1.0),("L","",1.0),("Semicolon",";",1.0),("Apostrophe","'",1.0),("Enter","",2.25)],
    &[("LShift","Shift",2.25),("Z","",1.0),("X","",1.0),("C","",1.0),("V","",1.0),("B","",1.0),("N","",1.0),("M","",1.0),("Comma",",",1.0),("Period",".",1.0),("Slash","/",1.0),("RShift","Shift",2.75)],
    &[("LControl","Ctrl",1.25),("LWin","Win",1.25),("LAlt","Alt",1.25),("Space","",6.25),("RAlt","Alt",1.25),("RWin","Win",1.25),("Menu","",1.25),("RControl","Ctrl",1.25)],
];
const BOARD_65: &[&[(&str, &str, f32)]] = &[
    &[("Escape","Esc",1.0),("Grave","Backtick",1.0),("1","",1.0),("2","",1.0),("3","",1.0),("4","",1.0),("5","",1.0),("6","",1.0),("7","",1.0),("8","",1.0),("9","",1.0),("0","",1.0),("Minus","-",1.0),("Equals","=",1.0),("Backspace","Back",2.0)],
    &[("Tab","",1.5),("Q","",1.0),("W","",1.0),("E","",1.0),("R","",1.0),("T","",1.0),("Y","",1.0),("U","",1.0),("I","",1.0),("O","",1.0),("P","",1.0),("LeftBracket","[",1.0),("RightBracket","]",1.0),("Backslash","\\",1.5),("Delete","Del",1.0)],
    &[("CapsLock","Caps",1.75),("A","",1.0),("S","",1.0),("D","",1.0),("F","",1.0),("G","",1.0),("H","",1.0),("J","",1.0),("K","",1.0),("L","",1.0),("Semicolon",";",1.0),("Apostrophe","'",1.0),("Enter","",2.25),("PageUp","PgUp",1.0)],
    &[("LShift","Shift",2.25),("Z","",1.0),("X","",1.0),("C","",1.0),("V","",1.0),("B","",1.0),("N","",1.0),("M","",1.0),("Comma",",",1.0),("Period",".",1.0),("Slash","/",1.0),("RShift","Shift",2.75),("Up","",1.0),("PageDown","PgDn",1.0)],
    &[("LControl","Ctrl",1.25),("LWin","Win",1.25),("LAlt","Alt",1.25),("Space","",4.5),("RAlt","Alt",1.0),("Left","",1.0),("Down","",1.0),("Right","",1.0),("RControl","Ctrl",1.25)],
];
const BOARD_75: &[&[(&str, &str, f32)]] = &[
    &[("Escape","Esc",1.0),("","",0.5),("F1","",1.0),("F2","",1.0),("F3","",1.0),("F4","",1.0),("","",0.5),("F5","",1.0),("F6","",1.0),("F7","",1.0),("F8","",1.0),("","",0.5),("F9","",1.0),("F10","",1.0),("F11","",1.0),("F12","",1.0),("","",0.5),("Delete","Del",1.0)],
    &[("Grave","Backtick",1.0),("1","",1.0),("2","",1.0),("3","",1.0),("4","",1.0),("5","",1.0),("6","",1.0),("7","",1.0),("8","",1.0),("9","",1.0),("0","",1.0),("Minus","-",1.0),("Equals","=",1.0),("Backspace","Back",2.0),("","",0.5),("Home","",1.0),("PageUp","PgUp",1.0)],
    &[("Tab","",1.5),("Q","",1.0),("W","",1.0),("E","",1.0),("R","",1.0),("T","",1.0),("Y","",1.0),("U","",1.0),("I","",1.0),("O","",1.0),("P","",1.0),("LeftBracket","[",1.0),("RightBracket","]",1.0),("Backslash","\\",1.5),("","",0.5),("End","",1.0),("PageDown","PgDn",1.0)],
    &[("CapsLock","Caps",1.75),("A","",1.0),("S","",1.0),("D","",1.0),("F","",1.0),("G","",1.0),("H","",1.0),("J","",1.0),("K","",1.0),("L","",1.0),("Semicolon",";",1.0),("Apostrophe","'",1.0),("Enter","",2.25)],
    &[("LShift","Shift",2.25),("Z","",1.0),("X","",1.0),("C","",1.0),("V","",1.0),("B","",1.0),("N","",1.0),("M","",1.0),("Comma",",",1.0),("Period",".",1.0),("Slash","/",1.0),("RShift","Shift",2.75),("Up","",1.0)],
    &[("LControl","Ctrl",1.25),("LWin","Win",1.25),("LAlt","Alt",1.25),("Space","",6.25),("RAlt","Alt",1.25),("RWin","Win",1.25),("Menu","",1.25),("RControl","Ctrl",1.25),("","",0.5),("Left","",1.0),("Down","",1.0),("Right","",1.0)],
];
const BOARD_FULL: &[&[(&str, &str, f32)]] = &[
    &[("Escape","Esc",1.0),("","",0.5),("F1","",1.0),("F2","",1.0),("F3","",1.0),("F4","",1.0),("","",0.5),("F5","",1.0),("F6","",1.0),("F7","",1.0),("F8","",1.0),("","",0.5),("F9","",1.0),("F10","",1.0),("F11","",1.0),("F12","",1.0),("","",0.5),("PrintScreen","PrtSc",1.0),("ScrollLock","ScrLk",1.0),("Pause","",1.0),("","",0.5),("NumLock","Num",1.0),("NumpadDivide","/",1.0),("NumpadMultiply","*",1.0),("NumpadSubtract","-",1.0)],
    &[("Grave","Backtick",1.0),("1","",1.0),("2","",1.0),("3","",1.0),("4","",1.0),("5","",1.0),("6","",1.0),("7","",1.0),("8","",1.0),("9","",1.0),("0","",1.0),("Minus","-",1.0),("Equals","=",1.0),("Backspace","Back",2.0),("","",0.5),("Insert","Ins",1.0),("Home","",1.0),("PageUp","PgUp",1.0),("","",0.5),("Numpad7","7",1.0),("Numpad8","8",1.0),("Numpad9","9",1.0),("NumpadAdd","+",1.0)],
    &[("Tab","",1.5),("Q","",1.0),("W","",1.0),("E","",1.0),("R","",1.0),("T","",1.0),("Y","",1.0),("U","",1.0),("I","",1.0),("O","",1.0),("P","",1.0),("LeftBracket","[",1.0),("RightBracket","]",1.0),("Backslash","\\",1.5),("","",0.5),("Delete","Del",1.0),("End","",1.0),("PageDown","PgDn",1.0),("","",0.5),("Numpad4","4",1.0),("Numpad5","5",1.0),("Numpad6","6",1.0)],
    &[("CapsLock","Caps",1.75),("A","",1.0),("S","",1.0),("D","",1.0),("F","",1.0),("G","",1.0),("H","",1.0),("J","",1.0),("K","",1.0),("L","",1.0),("Semicolon",";",1.0),("Apostrophe","'",1.0),("Enter","",2.25),("","",0.5),("Numpad1","1",1.0),("Numpad2","2",1.0),("Numpad3","3",1.0)],
    &[("LShift","Shift",2.25),("Z","",1.0),("X","",1.0),("C","",1.0),("V","",1.0),("B","",1.0),("N","",1.0),("M","",1.0),("Comma",",",1.0),("Period",".",1.0),("Slash","/",1.0),("RShift","Shift",2.75),("","",0.5),("Up","",1.0),("","",0.5),("Numpad0","0",2.0),("NumpadDecimal",".",1.0)],
    &[("LControl","Ctrl",1.25),("LWin","Win",1.25),("LAlt","Alt",1.25),("Space","",6.25),("RAlt","Alt",1.25),("RWin","Win",1.25),("Menu","",1.25),("RControl","Ctrl",1.25),("","",0.5),("Left","",1.0),("Down","",1.0),("Right","",1.0),("","",0.5),("NumpadEnter","Enter",1.0)],
];

fn keyboard_rows(layout: &str) -> &'static [&'static [(&'static str, &'static str, f32)]] {
    match layout {
        "40%" => BOARD_40,
        "60%" => BOARD_60,
        "65%" => BOARD_65,
        "75%" => BOARD_75,
        "96%" | "100%" => BOARD_FULL,
        _ => &BOARD,
    }
}

'@
    $gui = $gui.Replace($boardAnchor, $boards + $boardAnchor)
}

$gui = $gui.Replace(
    "fn keyboard_card(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32) -> Option<(usize, Input)> {",
    "fn keyboard_card(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32, layout: &str, side_buttons: u32) -> Option<(usize, Input)> {"
)
$boardClosure = @'
.show(ui, |ui| {
            if layout == "UNKNOWN" {
                ui.add_space(20.0);
                ui.label(RichText::new("Keyboard layout could not be identified. Select the physical size in Settings to show the correct keyboard.").color(MUTED));
                None
            } else {
                board(ui, macros, awake, carried, t, max_key, layout, side_buttons)
            }
        })
'@
$gui = $gui.Replace(".show(ui, |ui| board(ui, macros, awake, carried, t, max_key))", $boardClosure.TrimEnd())
$gui = $gui.Replace(
    "fn board(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32) -> Option<(usize, Input)> {",
    "fn board(ui: &mut Ui, macros: &[Macro], awake: bool, carried: bool, t: f32, max_key: f32, layout: &str, side_buttons: u32) -> Option<(usize, Input)> {"
)

$oldGeometry = @'
    const WIDE: f32 = 22.5;
    const RIM: f32 = 8.0;
'@
$newGeometry = @'
    const RIM: f32 = 8.0;
    let rows = keyboard_rows(layout);
    let keyboard_wide = rows.iter().map(|cells| cells.iter().map(|(_, _, wide)| *wide).sum::<f32>()).fold(0.0_f32, f32::max);
    let total_wide = keyboard_wide + 4.03;
'@
if ($gui.Contains($oldGeometry)) { $gui = $gui.Replace($oldGeometry,$newGeometry) }
$gui = $gui.Replace("let unit = ((ui.available_width() - 2.0 * RIM) / WIDE).clamp(18.0, max_key).floor();", "let unit = ((ui.available_width() - 2.0 * RIM) / total_wide).clamp(18.0, max_key).floor();")
$newArea = @'
let row_count = rows.len();
    let has_function_row = matches!(layout, "75%" | "TKL" | "96%" | "100%");
    let vertical_gap = if has_function_row { apart } else { 0.0 };
    let (area, _) = ui.allocate_exact_size(vec2(ui.available_width(), unit * row_count as f32 + vertical_gap + 2.0 * RIM), Sense::hover());
'@
$gui = $gui.Replace(
    "let (area, _) = ui.allocate_exact_size(vec2(ui.available_width(), unit * 6.0 + apart + 2.0 * RIM), Sense::hover());",
    $newArea.TrimEnd()
)
$gui = $gui.Replace("let left = (area.center().x - unit * WIDE / 2.0 - RIM).round();", "let left = (area.center().x - unit * total_wide / 2.0 - RIM).round();")
$gui = $gui.Replace("let tray = Rect::from_min_size(pos2(left, area.top()), vec2(18.5 * unit + 2.0 * RIM, area.height()));", "let tray = Rect::from_min_size(pos2(left, area.top()), vec2(keyboard_wide * unit + 2.0 * RIM, area.height()));")
$gui = $gui.Replace("let mouse = mouse::Mouse::new(ui, pos2(tray.right() + 2.4 * unit, area.center().y), unit, &shown);", "let mouse = mouse::Mouse::new(ui, pos2(tray.right() + 2.4 * unit, area.center().y), unit, &shown, side_buttons);")
$gui = $gui.Replace("(middle.x - left) / (WIDE * unit)", "(middle.x - left) / (total_wide * unit)")

$oldRows = @'
    for (row, cells) in BOARD.iter().enumerate() {
        let mut x = tray.left() + RIM;
        let y = tray.top() + RIM + row as f32 * unit + if row > 0 { apart } else { 0.0 };
'@
$newRows = @'
    for (row, cells) in rows.iter().enumerate() {
        let row_wide = cells.iter().map(|(_, _, wide)| *wide).sum::<f32>();
        let mut x = tray.left() + RIM + (keyboard_wide - row_wide) * unit * 0.5;
        let y = tray.top() + RIM + row as f32 * unit + if row > 0 { vertical_gap } else { 0.0 };
'@
if ($gui.Contains($oldRows)) { $gui = $gui.Replace($oldRows,$newRows) }

$oldButtons = @'
    let buttons = [
        key(mouse.button(true), "Mouse1"),
        key(mouse.button(false), "Mouse2"),
        key(wheel, "Mouse3"),
        key(mouse.side(true), "Mouse5"),
        key(mouse.side(false), "Mouse4"),
    ];
    mouse.paint(&painter, t, buttons);
'@
$newButtons = @'
    let buttons = [key(mouse.button(true), "Mouse1"), key(mouse.button(false), "Mouse2"), key(wheel, "Mouse3")];
    let front = if side_buttons >= 2 { Some(key(mouse.side(true), "Mouse5")) } else { None };
    let back = if side_buttons >= 1 { Some(key(mouse.side(false), "Mouse4")) } else { None };
    mouse.paint(&painter, t, buttons, front, back);
'@
if ($gui.Contains($oldButtons)) { $gui = $gui.Replace($oldButtons,$newButtons) }

if (!$gui.Contains("let detected_keyboard_layout = self.saved.hardware_keyboard_layout.as_deref()")) {
    $anchor = "        let playing = self.saved.on && !paused;"
    if (!$gui.Contains($anchor)) { throw "Could not add detected profile to macro canvas." }
    $profile = @'
        let detected_keyboard_layout = self.saved.hardware_keyboard_layout.as_deref()
            .or_else(|| self.hardware_snapshot.keyboards.iter().find_map(|device| device.layout.as_deref()))
            .unwrap_or("UNKNOWN");
        let detected_mouse_side_buttons = self.saved.hardware_mouse_side_buttons
            .or_else(|| self.hardware_snapshot.mice.iter().find_map(|device| device.side_buttons))
            .unwrap_or(0);
'@
    $gui = $gui.Replace($anchor, $profile + $anchor)
}
$gui = $gui.Replace("keyboard_card(ui, &self.saved.macros, playing, carried.is_some(), t, max_key)", "keyboard_card(ui, &self.saved.macros, playing, carried.is_some(), t, max_key, detected_keyboard_layout, detected_mouse_side_buttons)")
$gui = $gui.Replace("keyboard_card(ui, &self.saved.macros, playing, carried.is_some(), t, 24.0)", "keyboard_card(ui, &self.saved.macros, playing, carried.is_some(), t, 24.0, detected_keyboard_layout, detected_mouse_side_buttons)")

if (!$mouse.Contains("side_buttons: u32")) {
    $mouse = $mouse.Replace("pub(super) fn new(ui: &Ui, center: Pos2, unit: f32, shown: &str) -> Self {", "pub(super) fn new(ui: &Ui, center: Pos2, unit: f32, shown: &str, side_buttons: u32) -> Self {")
    $mouse = $mouse.Replace("let thumb = pose.side(true).union(pose.side(false)).expand(2.0);", "let thumb = if side_buttons == 0 { Rect::NOTHING } else { pose.side(true).union(pose.side(false)).expand(2.0) };")
    $oldPreview = @'
        let preview = ["Mouse4", "Mouse5"].iter().any(|name| {
            let key = Id::new(("board", name));
            shown.eq_ignore_ascii_case(name) || ui.memory(|m| m.is_popup_open(key.with("list")) || m.has_focus(key))
        });
'@
    $newPreview = @'
        let preview = side_buttons > 0 && ["Mouse4", "Mouse5"].iter().take(side_buttons.min(2) as usize).any(|name| {
            let key = Id::new(("board", name));
            shown.eq_ignore_ascii_case(name) || ui.memory(|m| m.is_popup_open(key.with("list")) || m.has_focus(key))
        });
'@
    if ($mouse.Contains($oldPreview)) { $mouse = $mouse.Replace($oldPreview,$newPreview) }
    $mouse = $mouse.Replace("let target = preview || ui.rect_contains_pointer(thumb) || hold;", "let target = preview || (side_buttons > 0 && ui.rect_contains_pointer(thumb)) || hold;")
    $mouse = $mouse.Replace("pub(super) fn paint(&self, painter: &Painter, t: f32, [left, right, wheel, front, back]: [KeyLight; 5]) {", "pub(super) fn paint(&self, painter: &Painter, t: f32, [left, right, wheel]: [KeyLight; 3], front: Option<KeyLight>, back: Option<KeyLight>) {")
    $oldThumbCalls = @'
        view.paint_thumb(painter, true, front);
        view.paint_thumb(painter, false, back);
'@
    $newThumbCalls = @'
        if let Some(front) = front { view.paint_thumb(painter, true, front); }
        if let Some(back) = back { view.paint_thumb(painter, false, back); }
'@
    if ($mouse.Contains($oldThumbCalls)) { $mouse = $mouse.Replace($oldThumbCalls,$newThumbCalls) }
    [System.IO.File]::WriteAllText($mousePath, $mouse, $utf8)
}

# Optional side-button lights are absent for mice with fewer thumb buttons.
$mouse = $mouse.Replace(
    "let thumb = front.zoom.max(back.zoom);",
    "let thumb = front.map_or(0.0, |light| light.zoom).max(back.map_or(0.0, |light| light.zoom));"
)
[System.IO.File]::WriteAllText($mousePath, $mouse, $utf8)
[System.IO.File]::WriteAllText($guiPath, $gui, $utf8)
Write-Host "Updated the connected-device panel and hardware-shaped macro canvas."
