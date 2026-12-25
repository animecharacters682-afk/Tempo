param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$mainPath = Join-Path $ProjectPath "src/main.rs"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
$hardwarePath = Join-Path $ProjectPath "src/hardware.rs"
foreach ($path in @($mainPath, $guiPath)) {
    if (!(Test-Path $path)) { throw "Could not find required source file '$path'." }
}

$utf8 = [System.Text.UTF8Encoding]::new($false)
$newline = [Environment]::NewLine

# A local-only Windows inventory. It reads device metadata, not key presses or mouse clicks.
$hardwareSource = @'
//! Local Windows keyboard and mouse inventory. This module does not record input events.

use serde::Deserialize;
use std::process::Command;

#[derive(Clone, Debug, Default, Deserialize)]
pub struct Device {
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub manufacturer: String,
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub buttons: Option<u32>,
    #[serde(default)]
    pub vendor_id: String,
    #[serde(default)]
    pub product_id: String,
    #[serde(default)]
    pub hardware_id: String,
    #[serde(default)]
    pub model_source: String,
    #[serde(default)]
    pub layout: Option<String>,
    #[serde(default)]
    pub side_buttons: Option<u32>,
}

#[derive(Clone, Debug, Default, Deserialize)]
pub struct Snapshot {
    #[serde(default)]
    pub keyboards: Vec<Device>,
    #[serde(default)]
    pub mice: Vec<Device>,
    #[serde(default)]
    pub layouts: Vec<String>,
}

#[cfg(windows)]
const POWERSHELL_SCAN: &str = r###"
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding -ArgumentList $false } catch {}

$vendorNames = @{
    '046D' = 'Logitech'
    '1532' = 'Razer'
    '1B1C' = 'Corsair'
    '1038' = 'SteelSeries'
    '045E' = 'Microsoft'
    '05AC' = 'Apple'
    '17EF' = 'Lenovo'
    '413C' = 'Dell'
    '03F0' = 'HP'
    '04F2' = 'Chicony'
    '04D9' = 'Holtek'
    '0C45' = 'Microdia'
    '258A' = 'SINO WEALTH (USB controller)'
}
$knownProducts = @{
    '046D:C07D' = 'Logitech G502'
    '046D:C07E' = 'Logitech G402'
    '046D:C080' = 'Logitech G303'
    '046D:C083' = 'Logitech G403 Prodigy'
    '046D:C084' = 'Logitech G203 Prodigy'
    '046D:C08B' = 'Logitech G502 HERO'
    '046D:C08D' = 'Logitech G502 Lightspeed'
    '046D:C091' = 'Logitech G903 Lightspeed'
    '046D:C092' = 'Logitech G102/G203 Lightsync'
    '046D:C31C' = 'Logitech K120'
    '046D:C331' = 'Logitech G810'
    '046D:C332' = 'Logitech G502 Proteus Spectrum'
    '046D:C335' = 'Logitech G910 Orion Spectrum'
    '046D:C336' = 'Logitech G213 Prodigy'
    '046D:C33A' = 'Logitech G413'
    '046D:C33E' = 'Logitech G915'
    '046D:C33F' = 'Logitech G815'
    '1532:0064' = 'Razer Basilisk'
    '1532:0065' = 'Razer Basilisk Essential'
    '1532:0067' = 'Razer Naga Trinity'
    '1532:006C' = 'Razer Mamba Elite'
    '1532:006E' = 'Razer DeathAdder Essential'
    '1532:0078' = 'Razer Viper'
    '1532:007A' = 'Razer Viper Ultimate wired'
    '1532:007B' = 'Razer Viper Ultimate receiver'
    '1532:0084' = 'Razer DeathAdder V2'
    '1532:0085' = 'Razer Basilisk V2'
    '1532:008A' = 'Razer Viper Mini'
    '1532:0096' = 'Razer Naga X'
    '1532:0099' = 'Razer Basilisk V3'
    '1532:00A3' = 'Razer Cobra'
    '1532:00A5' = 'Razer Viper V2 Pro wired'
    '1532:00A6' = 'Razer Viper V2 Pro wireless'
    '1532:00B2' = 'Razer DeathAdder V3'
    '1532:00B8' = 'Razer Viper V3 HyperSpeed'
    '1532:00BE' = 'Razer DeathAdder V4 Pro wired'
    '1532:00BF' = 'Razer DeathAdder V4 Pro wireless'
    '1532:00C0' = 'Razer Viper V3 Pro wired'
    '1532:00C1' = 'Razer Viper V3 Pro wireless'
    '1532:010D' = 'Razer BlackWidow Ultimate 2012'
    '1532:0203' = 'Razer BlackWidow Chroma'
    '1532:0226' = 'Razer Huntsman Elite'
    '1532:0227' = 'Razer Huntsman'
    '1532:0243' = 'Razer Huntsman Tournament Edition'
    '1532:024E' = 'Razer BlackWidow V3'
    '1532:0257' = 'Razer Huntsman Mini'
    '1532:026B' = 'Razer Huntsman V2 TKL'
    '1532:026C' = 'Razer Huntsman V2'
    '1532:0287' = 'Razer BlackWidow V4'
    '1532:028D' = 'Razer BlackWidow V4 Pro'
    '1532:02A5' = 'Razer BlackWidow V4 75%'
    '1532:02A7' = 'Razer Huntsman V3 Pro TKL'
    '1532:02B0' = 'Razer Huntsman V3 Pro Mini'
    '1532:02E3' = 'Razer Reclusa X Mini 65%'
    '1532:0A24' = 'Razer BlackWidow V3 Tenkeyless'
}

function Get-DeviceProperty($instanceId, $keyName) {
    if ([string]::IsNullOrWhiteSpace([string]$instanceId)) { return $null }
    try {
        $property = Get-PnpDeviceProperty -InstanceId $instanceId -KeyName $keyName -ErrorAction Stop
        return $property.Data
    } catch { return $null }
}

function Get-KeyboardSize([string]$model) {
    if ([string]::IsNullOrWhiteSpace($model)) { return $null }
    if ($model -match '(?i)(Planck|Vortex Core|40\s*%)') { return '40%' }
    if ($model -match '(?i)(Huntsman Mini|K617|K630|RK61|Anne Pro 2|GK61|SK61|One 2 Mini|Ducky One 2 Mini|60\s*%)') { return '60%' }
    if ($model -match '(?i)(RK68|Keychron K6\b|BlackWidow V3 Mini|BlackWidow V4 Mini|Reclusa X Mini|Akko 3068|65\s*%)') { return '65%' }
    if ($model -match '(?i)(AULA F75|AK820|RK84|Keychron K2\b|Keychron K3\b|Keychron V1\b|Keychron Q1\b|BlackWidow V4 75%|75\s*%)') { return '75%' }
    if ($model -match '(?i)(K552|Alloy Origins Core|Apex Pro TKL|Apex 7 TKL|G Pro X TKL|G915 TKL|RK87|Keychron K8\b|Huntsman Tournament Edition|Huntsman V2 TKL|Huntsman V3 Pro TKL|BlackWidow.*Tournament Edition|BlackWidow.*Tenkeyless|DeathStalker V2 Pro TKL|TKL|Tenkeyless)') { return 'TKL' }
    if ($model -match '(?i)(Keychron K4\b|AULA F99|Akko 3098|96\s*%)') { return '96%' }
    if ($model -match '(?i)(K120|G213|G413|G512|G810|G910|G915(?!\s*TKL)|G815|K70|Apex 3\b|K100|BlackWidow(?!.*(Mini|TKL|Tenkeyless|Tournament))|Huntsman Elite|Huntsman V2(?! TKL)|full[- ]?size|104[- ]?key|100\s*%)') { return '100%' }
    return $null
}

function Get-MouseSideButtons([string]$model) {
    if ([string]::IsNullOrWhiteSpace($model)) { return $null }
    # This is the pair of programmable thumb controls exposed as Mouse4/Mouse5,
    # not the total number of physical buttons on the mouse.
    if ($model -match '(?i)(Naga|Scimitar|M908)') { return $null }
    if ($model -match '(?i)(G502|Basilisk|G102|G203|G305|G403|G Pro X Superlight|DeathAdder|Viper|Mamba|Orochi|Atheris|Lancehead|Pro Click|Cobra|Harpoon|Rival 3|Aerox 3|Model O|Model D|M65|M711|Katar)') { return 2 }
    if ($model -match '(?i)(M100|M90\b|B100|MS116|X500|Basic Optical)') { return 0 }
    return $null
}

function Get-DeviceRecord($device, [string]$kind, $pointingDevice) {
    $instanceId = [string]$device.InstanceId
    $hardwareIds = @(Get-DeviceProperty $instanceId 'DEVPKEY_Device_HardwareIds')
    $hardwareId = [string]($hardwareIds | Select-Object -First 1)
    $idText = (@($hardwareIds) + @($instanceId)) -join ' '
    $idMatch = [regex]::Match($idText, 'VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})')
    $vendorId = ''
    $productId = ''
    if ($idMatch.Success) {
        $vendorId = $idMatch.Groups[1].Value.ToUpperInvariant()
        $productId = $idMatch.Groups[2].Value.ToUpperInvariant()
    }

    $busName = [string](Get-DeviceProperty $instanceId 'DEVPKEY_Device_BusReportedDeviceDesc')
    $friendlyName = [string]$device.FriendlyName
    $genericPattern = '(?i)^(HID Keyboard Device|HID-compliant mouse|USB Input Device|USB Composite Device|Unknown device|Keyboard Device|Mouse Device)$'
    $candidate = ''
    if (![string]::IsNullOrWhiteSpace($busName) -and $busName -notmatch $genericPattern) {
        $candidate = $busName.Trim()
    } elseif (![string]::IsNullOrWhiteSpace($friendlyName) -and $friendlyName -notmatch $genericPattern) {
        $candidate = $friendlyName.Trim()
    }

    $catalogKey = if ($vendorId -and $productId) { "$($vendorId):$($productId)" } else { '' }
    $modelSource = 'Windows device descriptor'
    if ([string]::IsNullOrWhiteSpace($candidate)) {
        if ($knownProducts.ContainsKey($catalogKey)) {
            $candidate = $knownProducts[$catalogKey]
            $modelSource = 'Local hardware-ID catalogue'
        } else {
            $candidate = 'Unknown model'
            $modelSource = 'Model not exposed by Windows'
        }
    }

    $manufacturer = [string]$device.Manufacturer
    if ([string]::IsNullOrWhiteSpace($manufacturer) -or $manufacturer -match '(?i)standard system devices|unknown') {
        if ($vendorNames.ContainsKey($vendorId)) {
            $manufacturer = $vendorNames[$vendorId]
        }
    }
    if ([string]::IsNullOrWhiteSpace($manufacturer)) { $manufacturer = 'Unknown manufacturer' }
    if ($kind -eq 'mouse' -and $candidate -match '(?i)(receiver|dongle|transceiver)') {
        $candidate = if ($manufacturer -ne 'Unknown manufacturer') { "$manufacturer wireless receiver (paired mouse model unknown)" } else { 'Wireless receiver (paired mouse model unknown)' }
        $modelSource = 'Receiver ID only; paired mouse model is not exposed by Windows'
    }

    $buttonCount = $null
    if ($null -ne $pointingDevice -and $null -ne $pointingDevice.NumberOfButtons) {
        try { $buttonCount = [int]$pointingDevice.NumberOfButtons } catch {}
    }

    $layout = $null
    $sideButtons = $null
    if ($kind -eq 'keyboard') {
        $layout = Get-KeyboardSize $candidate
    } else {
        $sideButtons = Get-MouseSideButtons $candidate
    }

    return [pscustomobject]@{
        name = $candidate
        manufacturer = $manufacturer
        status = [string]$device.Status
        buttons = $buttonCount
        vendor_id = $vendorId
        product_id = $productId
        hardware_id = $hardwareId
        model_source = $modelSource
        layout = $layout
        side_buttons = $sideButtons
    }
}

$keyboardPnp = @()
$mousePnp = @()
try { $keyboardPnp = @(Get-PnpDevice -PresentOnly -Class Keyboard | Where-Object { $_.Status -eq 'OK' }) } catch {}
try { $mousePnp = @(Get-PnpDevice -PresentOnly -Class Mouse | Where-Object { $_.Status -eq 'OK' }) } catch {}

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

$layouts = @()
try {
    foreach ($language in (Get-WinUserLanguageList)) {
        foreach ($tip in $language.InputMethodTips) {
            if (![string]::IsNullOrWhiteSpace([string]$tip)) {
                $layoutId = ([string]$tip -split ':')[-1]
                $label = [string]$language.LocalizedName
                if ([string]::IsNullOrWhiteSpace($label)) { $label = [string]$language.LanguageTag }
                $layouts += "$label ($layoutId)"
            }
        }
    }
} catch {}

[pscustomobject]@{
    keyboards = @($keyboardList)
    mice = @($mouseList)
    layouts = @($layouts | Select-Object -Unique)
} | ConvertTo-Json -Depth 6 -Compress
"###;

#[cfg(windows)]
pub fn scan() -> Result<Snapshot, String> {
    use std::os::windows::process::CommandExt;

    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let output = Command::new("powershell.exe")
        .args(["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command", POWERSHELL_SCAN])
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .map_err(|error| format!("Could not start the Windows device scan: {error}"))?;

    if !output.status.success() {
        let detail = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        return Err(if detail.is_empty() { "Windows device scan failed.".into() } else { detail });
    }

    let stdout = String::from_utf8_lossy(&output.stdout);
    serde_json::from_str(stdout.trim_start_matches('\u{feff}').trim())
        .map_err(|error| format!("Windows returned unreadable device information: {error}"))
}

#[cfg(not(windows))]
pub fn scan() -> Result<Snapshot, String> {
    Err("Automatic device detection is available in the Windows build.".into())
}
'@

[System.IO.File]::WriteAllText($hardwarePath, $hardwareSource, $utf8)

$main = [System.IO.File]::ReadAllText($mainPath)
if (!$main.Contains("mod hardware;")) {
    if (!$main.Contains("mod gui;")) { throw "Could not locate module declarations in src/main.rs." }
    $main = $main.Replace("mod gui;", ("mod hardware;" + $newline + "mod gui;"))
    [System.IO.File]::WriteAllText($mainPath, $main, $utf8)
}

$gui = [System.IO.File]::ReadAllText($guiPath)
$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = $gui.Replace($crlf, $lf)

if (!$gui.Contains("use crate::hardware;")) {
    $anchor = "use crate::instance::{self, Claim};"
    if (!$gui.Contains($anchor)) { throw "Could not find the GUI import boundary." }
    $gui = $gui.Replace($anchor, ("use crate::hardware;" + $lf + $anchor))
}

if (!$gui.Contains("hardware_results: mpsc::Receiver<Result<hardware::Snapshot, String>>")) {
    $anchor = "    faces: Faces,"
    if (!$gui.Contains($anchor)) { throw "Could not find the App hardware-state insertion point." }
    $fields = @'
    faces: Faces,
    hardware_snapshot: hardware::Snapshot,
    hardware_error: Option<String>,
    hardware_scanning: bool,
    hardware_last_scan: Option<Instant>,
    hardware_results: mpsc::Receiver<Result<hardware::Snapshot, String>>,
    hardware_sender: mpsc::Sender<Result<hardware::Snapshot, String>>,
'@
    $gui = $gui.Replace($anchor, $fields.TrimEnd())
}

if (!$gui.Contains("let (hardware_sender, hardware_results) = mpsc::channel();")) {
    $anchor = "        let (reply, replies) = mpsc::channel();"
    if (!$gui.Contains($anchor)) { throw "Could not find the App channel initialization point." }
    $gui = $gui.Replace($anchor, ($anchor + $lf + "        let (hardware_sender, hardware_results) = mpsc::channel();"))
}

if (!$gui.Contains("hardware_snapshot: hardware::Snapshot::default(),")) {
    $anchor = "            faces: Faces { known: HashMap::new(), zyroflow: None },"
    if (!$gui.Contains($anchor)) { throw "Could not find the App initializer for hardware state." }
    $replacement = @'
            faces: Faces { known: HashMap::new(), zyroflow: None },
            hardware_snapshot: hardware::Snapshot::default(),
            hardware_error: None,
            hardware_scanning: false,
            hardware_last_scan: None,
            hardware_results,
            hardware_sender,
'@
    $gui = $gui.Replace($anchor, $replacement.TrimEnd())
}

if (!$gui.Contains("app.refresh_hardware(&cc.egui_ctx);")) {
    $anchor = "        app.read_settings();"
    if (!$gui.Contains($anchor)) { throw "Could not find the post-initialization point for the first device scan." }
    $gui = $gui.Replace($anchor, ($anchor + $lf + "        if app.shot.is_none() {" + $lf + "            app.refresh_hardware(&cc.egui_ctx);" + $lf + "        }"))
}

if (!$gui.Contains("fn refresh_hardware(&mut self, ctx: &egui::Context)")) {
    $anchor = "    fn preferences(&mut self, ui: &mut Ui) {"
    if (!$gui.Contains($anchor)) { throw "Could not find the Settings methods insertion point." }
    $methods = @'
    fn refresh_hardware(&mut self, ctx: &egui::Context) {
        if self.hardware_scanning {
            return;
        }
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
                Ok(snapshot) => {
                    self.hardware_snapshot = snapshot;
                    self.hardware_error = None;
                }
                Err(error) => self.hardware_error = Some(error),
            }
        }
    }

    fn hardware_panel(&mut self, ui: &mut Ui) {
        let scanning = self.hardware_scanning;
        let snapshot = self.hardware_snapshot.clone();
        let error = self.hardware_error.clone();
        let mut refresh = false;
        ui.add_space(14.0);
        card(ui, |ui| {
            ui.horizontal(|ui| {
                ui.heading("Connected hardware");
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    let label = if scanning { "Scanning…" } else { "Refresh devices" };
                    if button(ui, None, label, if scanning { Kind::Quiet } else { Kind::Plain }).clicked() && !scanning {
                        refresh = true;
                    }
                });
            });
            ui.label(RichText::new("Detected locally by Windows. ZyroFlow does not upload device details or record your typing/clicks here.").small().color(MUTED));
            ui.add_space(8.0);
            if scanning {
                note(ui, Icon::Info, "Checking connected input devices…", MUTED);
            }
            if let Some(error) = &error {
                note(ui, Icon::Warning, error, INK);
            } else {
                Self::hardware_device_group(ui, "Keyboards", &snapshot.keyboards, false);
                ui.add_space(8.0);
                Self::hardware_device_group(ui, "Mice and pointing devices", &snapshot.mice, true);
                ui.add_space(8.0);
                ui.label(RichText::new("Windows keyboard layout").strong());
                if snapshot.layouts.is_empty() {
                    ui.label(RichText::new("Unknown — Windows did not return an active input layout.").color(MUTED));
                } else {
                    for layout in &snapshot.layouts {
                        ui.label(layout);
                    }
                }
                ui.add_space(6.0);
                ui.label(RichText::new("Physical keyboard size: Unknown. Windows does not reliably expose whether a keyboard is 60%, 65%, TKL or full-size.").small().color(MUTED));
            }
        });
        if refresh {
            self.refresh_hardware(ui.ctx());
        }
    }

    fn hardware_device_group(ui: &mut Ui, title: &str, devices: &[hardware::Device], is_mouse: bool) {
        ui.label(RichText::new(title).strong());
        if devices.is_empty() {
            ui.label(RichText::new("Windows did not return a device name for this category.").color(MUTED));
            return;
        }
        for device in devices {
            ui.horizontal_wrapped(|ui| {
                let name = if device.name.trim().is_empty() { "Unknown device" } else { device.name.as_str() };
                ui.label(RichText::new(name).strong());
                if !device.manufacturer.trim().is_empty() && !device.manufacturer.eq_ignore_ascii_case("(standard system devices)") {
                    ui.label(RichText::new(format!("· {}", device.manufacturer)).color(MUTED));
                }
                if is_mouse {
                    let count = device.buttons.map_or_else(
                        || "Buttons: Unknown".to_owned(),
                        |count| format!("Windows reports {count} button(s)"),
                    );
                    ui.label(RichText::new(count).small().color(MUTED));
                }
            });
            if is_mouse && device.buttons.is_some_and(|count| count > 3) {
                ui.label(RichText::new("Extra buttons are reported, but Windows does not identify their M4/M5 mapping reliably.").small().color(MUTED));
            }
        }
    }

'@
    $gui = $gui.Replace($anchor, $methods + $anchor)
}

if (!$gui.Contains("self.hardware_panel(ui);")) {
    $anchor = "        self.preferences(ui);"
    if (!$gui.Contains($anchor)) { throw "Could not find the Settings hardware-panel insertion point." }
    $gui = $gui.Replace($anchor, ($anchor + $lf + "        self.hardware_panel(ui);"))
}

if (!$gui.Contains("self.take_hardware();")) {
    $anchor = "        self.take_replies(ctx);"
    if (!$gui.Contains($anchor)) { throw "Could not find the update loop for hardware scan responses." }
    $gui = $gui.Replace($anchor, ($anchor + $lf + "        self.take_hardware();" + $lf + "        if self.page == Page::Settings && self.shot.is_none() && !self.hardware_scanning && self.hardware_last_scan.is_none_or(|last| last.elapsed() >= Duration::from_secs(30)) {" + $lf + "            self.refresh_hardware(ctx);" + $lf + "        }"))
}

[System.IO.File]::WriteAllText($guiPath, $gui, $utf8)
Write-Host "Added the local Windows keyboard/mouse inventory and Settings panel."