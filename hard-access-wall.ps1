param(
    [string]$ProjectPath = "workspace/ZyroFlow"
)

$ErrorActionPreference = "Stop"
$guiPath = Join-Path $ProjectPath "src/gui.rs"
if (!(Test-Path $guiPath)) { throw "Could not find src/gui.rs under '$ProjectPath'." }

$crlf = [string][char]13 + [string][char]10
$lf = [string][char]10
$gui = [System.IO.File]::ReadAllText($guiPath).Replace($crlf, $lf)

# Hard stop before drawing any navigation, sidebar, dock, page, shortcut-driven page content or overlays.
# This is deliberately outside the Page match so every page is inaccessible until API membership is confirmed.
$marker = "        // ZYROFLOW_HARD_AUTH_WALL_V1"
if (!$gui.Contains($marker)) {
    $anchor = "        let modern = self.saved.appearance == Appearance::Modern;"
    if (!$gui.Contains($anchor)) {
        throw "Could not locate the app layout boundary for the hard authorization wall."
    }

    $wall = @'
        // ZYROFLOW_HARD_AUTH_WALL_V1
        if !self.authorized() {
            let ground = if self.saved.appearance == Appearance::Modern { GROUND } else { SIMPLE_GROUND };
            ctx.layer_painter(egui::LayerId::background()).rect_filled(ctx.screen_rect(), 0.0, ground);
            egui::CentralPanel::default()
                .frame(Frame::new().inner_margin(Margin::symmetric(26, 18)))
                .show(ctx, |ui| {
                    self.authorization_gate(ui);
                });
            self.toast(ctx);
            if self.intro {
                self.intro(ctx, t);
            }
            return;
        }

'@
    $gui = $gui.Replace($anchor, $wall + $anchor)
}

[System.IO.File]::WriteAllText($guiPath, $gui, [System.Text.UTF8Encoding]::new($false))
Write-Host "Applied a hard authorization wall before any ZyroFlow navigation or workspace UI."
