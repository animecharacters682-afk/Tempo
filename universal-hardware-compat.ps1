param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)
$ErrorActionPreference = "Stop"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$guiPath = Join-Path $ProjectPath "src/gui.rs"
$hardwarePath = Join-Path $ProjectPath "src/hardware.rs"
if (!(Test-Path $guiPath) -or !(Test-Path $hardwarePath)) { throw "Hardware source files were not generated." }

$gui = [System.IO.File]::ReadAllText($guiPath, [System.Text.Encoding]::UTF8).Replace(([string][char]13 + [string][char]10), [string][char]10)
$hardware = [System.IO.File]::ReadAllText($hardwarePath, [System.Text.Encoding]::UTF8).Replace(([string][char]13 + [string][char]10), [string][char]10)

# Unknown physical size must never block the macro keyboard. Use the universal 100% map.
$oldGuard = @'
.show(ui, |ui| {
            if layout == "UNKNOWN" {
                ui.add_space(20.0);
                ui.label(RichText::new("Keyboard layout could not be identified. Select the physical size in Settings to show the correct keyboard.").color(MUTED));
                None
            } else {
                board(ui, macros, awake, carried, t, max_key, layout, side_buttons)
            }
        })
'@ -replace "`r`n", "`n"
$newGuard = '.show(ui, |ui| board(ui, macros, awake, carried, t, max_key, layout, side_buttons))'
if ($gui.Contains($oldGuard)) {
    $gui = $gui.Replace($oldGuard, $newGuard)
} elseif (!$gui.Contains($newGuard)) {
    throw "Could not locate the unknown-keyboard blocking message."
}

if ($gui.Contains('.unwrap_or("UNKNOWN");')) {
    $gui = $gui.Replace('.unwrap_or("UNKNOWN");', '.unwrap_or("100%");')
} elseif (!$gui.Contains('.unwrap_or("100%");')) {
    throw "Could not set the universal keyboard fallback."
}

# A previous build could persist the literal value "UNKNOWN". Option::unwrap_or()
# does not replace Some("UNKNOWN"), so validate both saved and detected values.
$layoutStart = $gui.IndexOf("let detected_keyboard_layout =")
$mouseProfileStart = if ($layoutStart -ge 0) { $gui.IndexOf("let detected_mouse_side_buttons =", $layoutStart) } else { -1 }
if ($layoutStart -lt 0 -or $mouseProfileStart -lt 0) {
    throw "Could not locate the keyboard layout profile and mouse profile declarations."
}
$layoutLineStart = $gui.LastIndexOf([char]10, $layoutStart) + 1
$mouseLineStart = $gui.LastIndexOf([char]10, $mouseProfileStart) + 1
$normalizedProfile = @'
        let detected_keyboard_layout = self.saved.hardware_keyboard_layout.as_deref()
            .map(str::trim)
            .filter(|layout| matches!(*layout, "40%" | "60%" | "65%" | "75%" | "TKL" | "96%" | "100%"))
            .or_else(|| self.hardware_snapshot.keyboards.iter().find_map(|device| {
                device.layout.as_deref()
                    .map(str::trim)
                    .filter(|layout| matches!(*layout, "40%" | "60%" | "65%" | "75%" | "TKL" | "96%" | "100%"))
            }))
            .unwrap_or("100%");
'@ -replace "`r`n", "`n"
$gui = $gui.Substring(0, $layoutLineStart) + $normalizedProfile + $gui.Substring($mouseLineStart)

# Never ship a canvas branch that displays the old blocking warning.
if ($gui.Contains("Keyboard layout could not be identified.") -or $gui.Contains('if layout == "UNKNOWN"')) {
    throw "The keyboard canvas still contains the blocking unknown-layout branch."
}
if (!$gui.Contains('.unwrap_or("100%");')) {
    throw "The universal 100% keyboard fallback was not applied."
}

# For generic HID mice, Windows may report only the three primary buttons. Keep
# Mouse4/Mouse5 mapping slots visible in Auto mode instead of treating missing data
# as proof that the physical mouse has no thumb buttons. An explicit saved 0 still wins.
$oldMouseDefault = @'
let detected_mouse_side_buttons = self.saved.hardware_mouse_side_buttons
            .or_else(|| self.hardware_snapshot.mice.iter().find_map(|device| device.side_buttons))
            .unwrap_or(0);
'@ -replace "`r`n", "`n"
$newMouseDefault = @'
let detected_mouse_side_buttons = self.saved.hardware_mouse_side_buttons
            .or_else(|| self.hardware_snapshot.mice.iter().find_map(|device| device.side_buttons))
            .unwrap_or(2);
'@ -replace "`r`n", "`n"
if ($gui.Contains($oldMouseDefault)) {
    $gui = $gui.Replace($oldMouseDefault, $newMouseDefault)
} elseif (!$gui.Contains($newMouseDefault)) {
    throw "Could not set the safe two-slot fallback for unreported generic mouse hardware."
}

# Make the Settings label accurately describe mapping availability, not a verified count.
$gui = $gui.Replace(
    'let detected_mouse_label = detected_side_buttons.map_or_else(|| "Unknown".to_owned(), |count| format!("{count} side button(s)"));',
    'let detected_mouse_label = detected_side_buttons.map_or_else(|| if snapshot.mice.is_empty() { "No mouse detected".to_owned() } else { "2 mapping slots (Windows cannot confirm hardware)".to_owned() }, |count| format!("{count} side button(s)"));'
)
$gui = $gui.Replace(
    'When Windows exposes only a generic name, select the physical size or side-button count. Your choices stay saved on this PC. The canvas supports two thumb buttons (Mouse4/Mouse5); larger MMO button grids are not mapped yet.',
    'Auto mode keeps Mouse4 and Mouse5 available as mapping slots when Windows cannot confirm a generic mouse model. Choose 0 if your mouse has no side buttons; your choice stays saved on this PC. The canvas supports two standard thumb-button mappings; larger MMO button grids are not mapped yet.'
)
if (!$gui.Contains('.unwrap_or(2);')) {
    throw "The generic mouse mapping fallback was not applied."
}
if ($hardware.Contains('if ($buttonCount -le 3) { $sideButtons = 0 }')) {
    throw "The unsafe low-button-count to zero inference is still present."
}

$gui = $gui.Replace(
    'let detected_layout_label = detected_layout.as_deref().unwrap_or("Unknown");',
    'let detected_layout_label = detected_layout.as_deref().unwrap_or("Universal standard key map");'
)
$gui = $gui.Replace('ui.label(RichText::new(format!("Physical size: {}", device.layout.as_deref().unwrap_or("Unknown"))).small().color(MUTED));',
    'ui.label(RichText::new(format!("Physical size: {}", device.layout.as_deref().unwrap_or("Not exposed by Windows; universal map active"))).small().color(MUTED));')
$gui = $gui.Replace('egui::ComboBox::from_label("Physical keyboard size")',
    'egui::ComboBox::from_label("Keyboard diagram")')
$gui = $gui.Replace(
    'ui.label(RichText::new("When Windows exposes only a generic name, select the physical size or side-button count. Your choices stay saved on this PC. The canvas supports two thumb buttons (Mouse4/Mouse5); larger MMO button grids are not mapped yet.").small().color(MUTED));',
    'ui.label(RichText::new("Works with built-in, USB, wireless, Bluetooth and generic HID keyboards. Auto mode uses a universal key map when Windows cannot identify the physical size, so you can still assign keys. The diagram is only a visual helper. Mouse side buttons use the count Windows reports when available; otherwise choose the optional count here.").small().color(MUTED));'
)

# Include every Windows keyboard reported by either Plug-and-Play or WMI.
$oldKeyboardScan = @'
$keyboardList = @()
foreach ($device in $keyboardPnp) {
    $keyboardList += Get-DeviceRecord $device 'keyboard' $null
}
if ($keyboardList.Count -eq 0) {
    foreach ($device in @(Get-CimInstance -ClassName Win32_Keyboard)) {
        $fallback = [pscustomobject]@{
            InstanceId = [string]$device.PNPDeviceID
            FriendlyName = [string]$device.Name
            Manufacturer = [string]$device.Manufacturer
            Status = [string]$device.Status
        }
        $keyboardList += Get-DeviceRecord $fallback 'keyboard' $null
    }
}
'@ -replace "`r`n", "`n"
$newKeyboardScan = @'
$keyboardList = @()
$keyboardSeen = @{}
foreach ($device in $keyboardPnp) {
    $id = [string]$device.InstanceId
    if ($id) { $keyboardSeen[$id] = $true }
    $keyboardList += Get-DeviceRecord $device 'keyboard' $null
}
foreach ($device in @(Get-CimInstance -ClassName Win32_Keyboard)) {
    $id = [string]$device.PNPDeviceID
    if ($id -and $keyboardSeen.ContainsKey($id)) { continue }
    if ($id) { $keyboardSeen[$id] = $true }
    $fallback = [pscustomobject]@{
        InstanceId = $id
        FriendlyName = [string]$device.Name
        Manufacturer = [string]$device.Manufacturer
        Status = [string]$device.Status
    }
    $keyboardList += Get-DeviceRecord $fallback 'keyboard' $null
}
'@ -replace "`r`n", "`n"
if ($hardware.Contains($oldKeyboardScan)) {
    $hardware = $hardware.Replace($oldKeyboardScan, $newKeyboardScan)
} elseif (!$hardware.Contains('$keyboardSeen = @{}')) {
    throw "Could not update universal keyboard enumeration."
}

# Include every Windows pointing device, even if the Plug-and-Play class filter misses it.
$oldMouseScan = @'
$pointing = @(Get-CimInstance -ClassName Win32_PointingDevice)
$mouseList = @()
foreach ($device in $mousePnp) {
    $match = $pointing | Where-Object { $_.PNPDeviceID -eq $device.InstanceId } | Select-Object -First 1
    $mouseList += Get-DeviceRecord $device 'mouse' $match
}
if ($mouseList.Count -eq 0) {
    foreach ($device in $pointing) {
        $fallback = [pscustomobject]@{
            InstanceId = [string]$device.PNPDeviceID
            FriendlyName = [string]$device.Name
            Manufacturer = [string]$device.Manufacturer
            Status = [string]$device.Status
        }
        $mouseList += Get-DeviceRecord $fallback 'mouse' $device
    }
}
'@ -replace "`r`n", "`n"
$newMouseScan = @'
$pointing = @(Get-CimInstance -ClassName Win32_PointingDevice)
$mouseList = @()
$mouseSeen = @{}
foreach ($device in $mousePnp) {
    $id = [string]$device.InstanceId
    if ($id) { $mouseSeen[$id] = $true }
    $match = $pointing | Where-Object { $_.PNPDeviceID -eq $device.InstanceId } | Select-Object -First 1
    $mouseList += Get-DeviceRecord $device 'mouse' $match
}
foreach ($device in $pointing) {
    $id = [string]$device.PNPDeviceID
    if ($id -and $mouseSeen.ContainsKey($id)) { continue }
    if ($id) { $mouseSeen[$id] = $true }
    $fallback = [pscustomobject]@{
        InstanceId = $id
        FriendlyName = [string]$device.Name
        Manufacturer = [string]$device.Manufacturer
        Status = [string]$device.Status
    }
    $mouseList += Get-DeviceRecord $fallback 'mouse' $device
}
'@ -replace "`r`n", "`n"
if ($hardware.Contains($oldMouseScan)) {
    $hardware = $hardware.Replace($oldMouseScan, $newMouseScan)
} elseif (!$hardware.Contains('$mouseSeen = @{}')) {
    throw "Could not update universal mouse enumeration."
}

# Generic mouse devices often expose only their total button count. Use that metadata
# to infer the number of standard thumb buttons without requiring a model-name match.
$oldButtonInference = @'
    if ($kind -eq 'keyboard') {
        $layout = Get-KeyboardSize $candidate
    } else {
        $sideButtons = Get-MouseSideButtons $candidate
    }
'@ -replace "`r`n", "`n"
$newButtonInference = @'
    if ($kind -eq 'keyboard') {
        $layout = Get-KeyboardSize $candidate
    } else {
        $sideButtons = Get-MouseSideButtons $candidate
        if ($candidate -notmatch '(?i)(Naga|Scimitar|M908)' -and $null -eq $sideButtons -and $null -ne $buttonCount) {
            # Some Windows mouse drivers report only the three standard buttons even
            # when Mouse4/Mouse5 exist. Never infer zero from a low/legacy count.
            if ($buttonCount -ge 5) { $sideButtons = 2 }
            elseif ($buttonCount -eq 4) { $sideButtons = 1 }
        }
    }
'@ -replace "`r`n", "`n"
if ($hardware.Contains($oldButtonInference)) {
    $hardware = $hardware.Replace($oldButtonInference, $newButtonInference)
} elseif (!$hardware.Contains("if ($candidate -notmatch '(?i)(Naga|Scimitar|M908)'")) {
    throw "Could not add generic mouse button-count detection."
}

[System.IO.File]::WriteAllText($guiPath, $gui, $utf8)
[System.IO.File]::WriteAllText($hardwarePath, $hardware, $utf8)
Write-Host "Enabled a universal keyboard map and expanded generic Windows keyboard/mouse enumeration."
