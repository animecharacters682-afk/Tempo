#!/usr/bin/env python3
"""Polish ZyroFlow's sign-in/workspace UI and add macOS/Linux device inventory."""
from __future__ import annotations
import argparse
from pathlib import Path

def read(p):
    if not p.is_file(): raise SystemExit(f"Missing required source file: {p}")
    return p.read_text(encoding="utf-8").replace("\r\n", "\n")
def write(p, s): p.write_text(s, encoding="utf-8", newline="\n")
def once(s, old, new, label):
    if s.count(old) != 1: raise SystemExit(f"Expected one {label}; refusing an unsafe patch.")
    return s.replace(old, new, 1)
def region(s, start, end, new, label):
    a=s.find(start); b=s.find(end, a+len(start)) if a>=0 else -1
    if a<0 or b<0: raise SystemExit(f"Could not locate {label}; refusing an unsafe patch.")
    return s[:a]+new+s[b:]

def patch_gui(s):
    s=region(s,
      "    /// Keeps the Library, Discovery and Maker behind Zyro Central authorization.\n    fn authorization_gate",
      "    /// What the library and Discovery show until a settings code has given ZyroFlow the player's keys.\n    fn gate",
      r'''    /// Dedicated sign-in surface with the activation steps separated from the account action.
    fn authorization_gate(&mut self, ui: &mut Ui) {
        let login = self.saved.login.clone();
        let mut switch_account = false;
        ui.vertical_centered(|ui| {
            ui.add_space(24.0);
            ui.label(RichText::new("ZYROFLOW  /  ACCOUNT ACCESS").size(11.0).strong().color(Color32::from_rgb(91, 174, 255)));
            ui.add_space(6.0);
            ui.label(RichText::new("Your workspace starts here").size(30.0).strong().color(INK));
            ui.label(RichText::new("Connect the Discord account verified in Zyro Central.").color(MUTED));
            ui.add_space(22.0);
            Frame::new().fill(CARD).stroke(Stroke::new(1.0_f32, LINE)).corner_radius(18).inner_margin(Margin::same(24)).show(ui, |ui| {
                ui.set_max_width(900.0);
                ui.columns(2, |columns| {
                    columns[0].vertical(|ui| {
                        ui.label(RichText::new("GET ACCESS").size(10.0).strong().color(Color32::from_rgb(91, 174, 255)));
                        ui.add_space(8.0); ui.heading("One account. One workspace.");
                        ui.add(egui::Label::new(RichText::new("Your Discord account controls access to macros, Discovery and publishing.").color(MUTED)).wrap());
                        ui.add_space(18.0);
                        for (n, title, detail) in [("01","Join Zyro Central","Open the community server."),("02","Complete verification","Finish member verification."),("03","Get your private code","Ask EvilZyro in #macro-code for a one-time code.")] {
                            ui.horizontal_top(|ui| {
                                let (dot, _) = ui.allocate_exact_size(vec2(30.0,30.0), Sense::hover());
                                ui.painter().circle_filled(dot.center(),14.0,Color32::from_rgb(21,54,83));
                                ui.painter().text(dot.center(),Align2::CENTER_CENTER,n,FontId::proportional(11.0),Color32::from_rgb(136,199,255));
                                ui.vertical(|ui| { ui.label(RichText::new(title).strong().color(INK)); ui.add(egui::Label::new(RichText::new(detail).small().color(MUTED)).wrap()); });
                            }); ui.add_space(12.0);
                        }
                        if button(ui,None,"Open Zyro Central",Kind::Primary).clicked(){self.open_discord_app(ui.ctx());}
                        if button(ui,None,"Use browser instead",Kind::Plain).clicked(){self.open_discord_browser(ui.ctx());}
                    });
                    columns[1].vertical(|ui| {
                        ui.label(RichText::new("SECURE SIGN-IN").size(10.0).strong().color(Color32::from_rgb(91,174,255)));
                        ui.add_space(8.0);
                        if let Some(login)=&login {
                            ui.heading("Checking your account");
                            ui.label(RichText::new(format!("Signed in as {}",login.name)).strong());
                            ui.horizontal(|ui|{ui.spinner();ui.label("Confirming Zyro Central access…");});
                            ui.add(egui::Label::new(RichText::new("Macros stay paused until the server confirms this session.").small().color(MUTED)).wrap());
                            ui.add_space(16.0);
                            if button(ui,None,"Switch Discord account",Kind::Plain).clicked(){switch_account=true;}
                        } else {
                            ui.heading("Connect Discord");
                            ui.add(egui::Label::new(RichText::new("Paste the one-time activation code EvilZyro sent to your Discord DMs.").color(MUTED)).wrap());
                            ui.add_space(18.0); ui.label(RichText::new("PRIVATE ACTIVATION CODE").size(10.0).strong().color(MUTED));
                            ui.add(egui::TextEdit::singleline(&mut self.activation_code).password(true).char_limit(48).desired_width(f32::INFINITY).hint_text("Paste your private code"));
                            ui.add_space(10.0);
                            let response=ui.add_enabled(!self.activating&&!self.activation_code.trim().is_empty(),egui::Button::new(if self.activating{"Verifying…"}else{"Activate account"}).min_size(vec2(ui.available_width(),42.0)));
                            if response.clicked(){self.activate(ui.ctx());}
                            if self.activating{ui.horizontal(|ui|{ui.spinner();ui.label(RichText::new("Checking code…").color(MUTED));});}
                            ui.add_space(10.0); note(ui,Icon::Lock,"Codes work once and expire after 20 minutes. Never share your code.",MUTED);
                        }
                    });
                });
            });
            ui.add_space(12.0);
            ui.label(RichText::new("Your session is stored in your operating system's secure credential store.").small().color(MUTED));
        });
        if switch_account { self.log_out(ui.ctx()); }
    }

''',"sign-in screen")
    s=region(s,
      "    /// ZyroFlow's workspace navigation: grouped, labelled destinations and a clear playback control.\n    fn top_navigation",
      "    fn account_at(",
      r'''    /// Persistent navigation rail with grouped workspace and app destinations.
    fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool) {
        ui.add_space(14.0); let (_, row)=ui.allocate_space(vec2(ui.available_width(),46.0)); brand(ui,row,t);
        ui.add_space(12.0); ui.separator(); ui.add_space(14.0);
        ui.label(RichText::new("WORKSPACE").size(10.0).strong().color(MUTED)); ui.add_space(7.0);
        let pages=Page::tabs();
        for index in [0usize,1usize,2usize] {
            let (page,icon,label)=pages[index]; let (rect,_)=ui.allocate_exact_size(vec2(ui.available_width(),42.0),Sense::hover());
            let response=ui.interact(rect,Id::new(("zyroflow-nav",index)),Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked(){self.open(ui.ctx(),page);}
            let selected=self.page==page; let fill=if selected{Color32::from_rgb(18,57,92)}else if response.hovered(){RAISED}else{CHROME};
            ui.painter().rect_filled(rect.shrink(1.0),9.0,fill);
            if selected{ui.painter().rect_filled(Rect::from_min_size(rect.min+vec2(1.0,8.0),vec2(3.0,rect.height()-16.0)),2.0,Color32::from_rgb(70,166,255));}
            let ink=if selected||response.hovered(){INK}else{MUTED}; paint_icon(ui,rect.left_center()+vec2(22.0,0.0),icon,ink,1.0);
            ui.painter().text(rect.left_center()+vec2(42.0,0.0),Align2::LEFT_CENTER,label,FontId::proportional(14.0),ink);
        }
        ui.add_space(18.0); ui.label(RichText::new("APP").size(10.0).strong().color(MUTED)); ui.add_space(7.0);
        for index in [3usize,4usize] {
            let (page,icon,label)=pages[index]; let (rect,_)=ui.allocate_exact_size(vec2(ui.available_width(),42.0),Sense::hover());
            let response=ui.interact(rect,Id::new(("zyroflow-nav",index)),Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked(){self.open(ui.ctx(),page);}
            let selected=self.page==page; let ink=if selected||response.hovered(){INK}else{MUTED};
            ui.painter().rect_filled(rect.shrink(1.0),9.0,if selected{Color32::from_rgb(18,57,92)}else if response.hovered(){RAISED}else{CHROME});
            paint_icon(ui,rect.left_center()+vec2(22.0,0.0),icon,ink,1.0);
            ui.painter().text(rect.left_center()+vec2(42.0,0.0),Align2::LEFT_CENTER,label,FontId::proportional(14.0),ink);
        }
        if self.owner_access(){let (page,icon,label)=pages[5];let (rect,_)=ui.allocate_exact_size(vec2(ui.available_width(),42.0),Sense::hover());
            let response=ui.interact(rect,Id::new("zyroflow-owner-nav"),Sense::click()).on_hover_cursor(egui::CursorIcon::PointingHand);
            if response.clicked(){self.open(ui.ctx(),page);}let selected=self.page==page;let ink=if selected||response.hovered(){INK}else{MUTED};
            ui.painter().rect_filled(rect.shrink(1.0),9.0,if selected{Color32::from_rgb(18,57,92)}else{CHROME});
            paint_icon(ui,rect.left_center()+vec2(22.0,0.0),icon,ink,1.0);ui.painter().text(rect.left_center()+vec2(42.0,0.0),Align2::LEFT_CENTER,label,FontId::proportional(14.0),ink);}
        ui.with_layout(Layout::bottom_up(Align::Min),|ui|{let (rect,_)=ui.allocate_exact_size(vec2(ui.available_width(),54.0),Sense::hover());self.master(ui,rect,paused,true);
            if self.saved.login.is_some(){ui.add_space(8.0);let (rect,_)=ui.allocate_exact_size(vec2(ui.available_width(),44.0),Sense::hover());self.account_at(ui,rect,true);}
            ui.add_space(8.0);ui.separator();ui.label(RichText::new(format!("ZyroFlow {}",changelog::DISPLAY)).small().color(MUTED));});
    }

''',"sidebar")
    s=once(s,
      '''        egui::TopBottomPanel::top("zyroflow_command_header")
            .exact_height(104.0)
            .frame(Frame::new().fill(CHROME).stroke(Stroke::new(1.0_f32, LINE)).inner_margin(Margin::symmetric(22, 10)))
            .show(ctx, |ui| self.top_navigation(ui, t, status.macros_disabled));        let margin = if modern { Margin::symmetric(26, 14) } else { Margin::symmetric(22, 18) };
''',
      '''        egui::SidePanel::left("zyroflow_workspace_sidebar")
            .exact_width(SIDEBAR_WIDTH).resizable(false)
            .frame(Frame::new().fill(CHROME).stroke(Stroke::new(1.0_f32, LINE)).inner_margin(Margin::symmetric(14, 10)))
            .show(ctx, |ui| self.sidebar(ui, t, status.macros_disabled));
        let margin = if modern { Margin::symmetric(26, 14) } else { Margin::symmetric(22, 18) };
''',"main workspace shell")
    s=s.replace("Scans connected devices at startup using Windows device names and hardware IDs. This is local hardware detection, not key or click recording.","Scans locally connected keyboards and pointing devices using the operating system device registry. This does not record key presses or clicks.")
    s=s.replace("Total buttons reported by Windows:","Total buttons reported by system:").replace("Windows input language","System input language")
    s=s.replace('tr!("Allow ZyroFlow under Accessibility in System Settings, then open it again.")','tr!("Allow ZyroFlow under Accessibility and Input Monitoring in System Settings, then restart it.")')
    s=s.replace('tr!("ZyroFlow needs an X11 session to read the keyboard.")','tr!("Linux global macro triggers currently require an X11 session; Wayland is not supported yet.")')
    old_board='board(ui, &[], true, false, 0.0, 30.0);';new_board='board(ui, &[], true, false, 0.0, 30.0, "100%", 2);'
    if old_board in s: s=s.replace(old_board,new_board)
    elif new_board not in s: raise SystemExit("Missing board test fixture; refusing an unsafe modification.")
    return s

def patch_hardware(s):
    old='''#[cfg(not(windows))]
pub fn scan() -> Result<Snapshot, String> {
    Err("Automatic device detection is available in the Windows build.".into())
}'''
    new=r'''#[cfg(target_os = "linux")]
pub fn scan() -> Result<Snapshot, String> {
    use std::fs;
    let text=fs::read_to_string("/proc/bus/input/devices").map_err(|e|format!("Could not read Linux input devices: {e}"))?;
    let mut result=Snapshot::default();
    for block in text.split("\n\n") {
        let name=block.lines().find_map(|l|l.strip_prefix("N: Name=")).map(|v|v.trim().trim_matches('"').to_owned()).filter(|v|!v.is_empty());
        let Some(name)=name else{continue};
        let handlers=block.lines().find_map(|l|l.strip_prefix("H: Handlers=")).unwrap_or("");
        let identity=block.lines().find_map(|l|l.strip_prefix("I: Bus=")).unwrap_or("");
        let field=|key:&str|identity.split_whitespace().find_map(|p|p.strip_prefix(key)).map(str::to_ascii_uppercase).unwrap_or_default();
        let vendor=field("Vendor=");let product=field("Product=");
        let device=Device{name:name.clone(),manufacturer:String::new(),status:"Connected".into(),buttons:None,vendor_id:vendor.clone(),product_id:product.clone(),
            hardware_id:if vendor.is_empty()&&product.is_empty(){String::new()}else{format!("VID_{vendor}&PID_{product}")},model_source:"Linux input subsystem".into(),layout:None,side_buttons:None};
        if handlers.split_whitespace().any(|h|h=="kbd"){result.keyboards.push(device.clone());}
        if handlers.split_whitespace().any(|h|h.starts_with("mouse")){result.mice.push(device);}
    }
    Ok(result)
}

#[cfg(target_os = "macos")]
pub fn scan() -> Result<Snapshot, String> {
    use std::process::Command;
    let output=Command::new("ioreg").args(["-r","-c","IOHIDDevice","-l","-w0"]).output().map_err(|e|format!("Could not query macOS HID devices: {e}"))?;
    if !output.status.success(){return Err(String::from_utf8_lossy(&output.stderr).trim().to_owned());}
    let text=String::from_utf8_lossy(&output.stdout);let mut result=Snapshot::default();
    let(mut name,mut manufacturer,mut page,mut usage,mut vendor,mut product)=(String::new(),String::new(),String::new(),String::new(),String::new(),String::new());
    let mut save=|name:&str,manufacturer:&str,page:&str,usage:&str,vendor:&str,product:&str|{
        if name.is_empty()||page!="1"{return;}let device=Device{name:name.into(),manufacturer:manufacturer.into(),status:"Connected".into(),buttons:None,vendor_id:vendor.into(),product_id:product.into(),
            hardware_id:if vendor.is_empty()&&product.is_empty(){String::new()}else{format!("VID_{vendor}&PID_{product}")},model_source:"macOS HID registry".into(),layout:None,side_buttons:None};
        match usage{"6"=>result.keyboards.push(device),"2"=>result.mice.push(device),_=>{}}
    };
    for line in text.lines(){if line.trim_start().starts_with("+-o "){save(&name,&manufacturer,&page,&usage,&vendor,&product);name.clear();manufacturer.clear();page.clear();usage.clear();vendor.clear();product.clear();}
        let line=line.trim();let Some((key,raw))=line.split_once(" = ")else{continue};let value=raw.trim().trim_matches('"');
        match key{"\"Product\""=>name=value.into(),"\"Manufacturer\""=>manufacturer=value.into(),"\"PrimaryUsagePage\""=>page=value.into(),"\"PrimaryUsage\""=>usage=value.into(),
            "\"VendorID\""=>vendor=value.parse::<u32>().map(|v|format!("{v:04X}")).unwrap_or_default(),"\"ProductID\""=>product=value.parse::<u32>().map(|v|format!("{v:04X}")).unwrap_or_default(),_=>{}}
    }
    save(&name,&manufacturer,&page,&usage,&vendor,&product);Ok(result)
}

#[cfg(all(unix,not(any(target_os="linux",target_os="macos"))))]
pub fn scan()->Result<Snapshot,String>{Err("Automatic device inventory is not available on this Unix platform.".into())}
'''
    return once(s,old,new,"non-Windows hardware scan")

def main():
    ap=argparse.ArgumentParser();ap.add_argument("project_path",nargs="?",default="workspace/ZyroFlow");root=Path(ap.parse_args().project_path)
    gui=patch_gui(read(root/"src/gui.rs"));hardware=patch_hardware(read(root/"src/hardware.rs"))
    mouse_path=root/"src/gui/mouse.rs";mouse=read(mouse_path)
    old_mouse='Mouse::new(ui, center, 30.0, "")';new_mouse='Mouse::new(ui, center, 30.0, "", 2)'
    if old_mouse in mouse: mouse=mouse.replace(old_mouse,new_mouse)
    elif new_mouse not in mouse: raise SystemExit("Missing mouse test fixture; refusing an unsafe modification.")
    write(root/"src/gui.rs",gui);write(root/"src/hardware.rs",hardware);write(mouse_path,mouse)
    assert "fn sidebar(&mut self, ui: &mut Ui, t: f32, paused: bool)" in gui
    assert '#[cfg(target_os = "linux")]\npub fn scan()' in hardware and '#[cfg(target_os = "macos")]\npub fn scan()' in hardware
    assert "    use std::process::Command;" in hardware and "    #[cfg(windows)]\nuse std::process::Command;" not in hardware
    print("Applied the refreshed sign-in/workspace UI and native macOS/Linux device inventory.")
if __name__=="__main__":main()
