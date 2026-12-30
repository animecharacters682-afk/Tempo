#!/usr/bin/env python3
"""Fix Windows Input Mapper to match physical keyboard scan codes."""
from __future__ import annotations
import sys
from pathlib import Path

def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 0 and source.count(new) == 1:
        return source
    if count != 1:
        raise SystemExit(f"Expected one {label} anchor, found {count}; refusing an unsafe edit.")
    return source.replace(old, new, 1)

def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: apply-input-mapper-fix.py <Tempo project directory>")
    engine_path = Path(sys.argv[1]).resolve() / "src" / "engine.rs"
    if not engine_path.is_file():
        raise SystemExit(f"Tempo engine source is missing: {engine_path}")
    engine = engine_path.read_text(encoding="utf-8")

    old_block = '''    /// Encoded replacement input by physical Windows virtual-key code; zero means pass through.
    static MAPPINGS: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    /// Active replacement for a physical key/button. This guarantees key-up even after focus changes.
    static ACTIVE: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    static ROBLOX_FRONT: OnceLock<Mutex<super::front::Front>> = OnceLock::new();

    fn roblox_is_front() -> bool {
        let front = ROBLOX_FRONT.get_or_init(|| Mutex::new(super::front::Front::default()));
        front.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).roblox()
    }

    fn mapping(vk: usize) -> Option<u32> {
        let encoded = MAPPINGS[vk & 0xFF].load(Relaxed);
        (encoded != 0).then_some(encoded)
    }

    /// The original input is swallowed while its replacement is sent, so GetAsyncKeyState cannot be trusted.
    pub fn remapped_down(vk: usize) -> bool {
        ACTIVE[vk & 0xFF].load(Relaxed) != 0
    }

    /// Replaces the active map atomically from the hook's point of view.
    pub fn set_mappings(mappings: &[(Input, Input)]) {
        // Release any synthetic input before replacing the mapping table.
        for active in &ACTIVE {
            let target = active.swap(0, Relaxed);
            if target != 0 {
                send_mapped(target, false);
            }
        }
        for entry in &MAPPINGS {
            entry.store(0, Relaxed);
        }
        for (from, to) in mappings {
            let source = from.vk() as usize & 0xFF;
            let target = match to {
                Input::Key(_) => to.vk() as u32 + 1,
                Input::Mouse(index) => 0x101 + *index as u32,
            };
            if source != 0 && target != 0 {
                MAPPINGS[source].store(target, Relaxed);
            }
        }
    }

    /// Sends the replacement press/release with Tempo's marker, preventing recursive remapping.
    fn send_mapped(encoded: u32, down: bool) {
        let input = if encoded >= 0x101 {
            let index = (encoded - 0x101) as usize;
            let (data, down_flag, up_flag) = match index {
                0 => (0, 0x0002, 0x0004),
                1 => (0, 0x0008, 0x0010),
                2 => (0, 0x0020, 0x0040),
                3 => (1, 0x0080, 0x0100),
                4 => (2, 0x0080, 0x0100),
                _ => return,
            };
            NativeInput {
                kind: 0,
                data: InputData {
                    mouse: MouseInput {
                        dx: 0,
                        dy: 0,
                        data,
                        flags: if down { down_flag } else { up_flag },
                        time: 0,
                        extra: OURS,
                    },
                },
            }
        } else {
            let vk = (encoded - 1) as u16;
            let extended = matches!(vk, 0xA3 | 0xA5 | 0x5B | 0x5C | 0x21..=0x28 | 0x2D..=0x2E);
            NativeInput {
                kind: 1,
                data: InputData {
                    keyboard: KeyboardInput {
                        vk,
                        scan: 0,
                        flags: (if down { 0 } else { 0x0002 }) | if extended { 0x0001 } else { 0 },
                        time: 0,
                        extra: OURS,
                    },
                },
            }
        };
        unsafe { SendInput(1, &input, size_of::<NativeInput>() as i32); }
    }
'''
    new_block = '''    const MAPPED_MOUSE_BASE: u32 = 0x101;
    const MAPPED_KEY_BASE: u32 = 0x201;
    /// Keyboard remaps are indexed by physical Set-1 scan code, not layout-dependent virtual-key code.
    static KEY_MAPPINGS: [AtomicU32; 512] = [const { AtomicU32::new(0) }; 512];
    /// Mouse remaps are indexed by Windows mouse-button virtual-key value.
    static MOUSE_MAPPINGS: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    /// Active replacements are indexed by the original virtual-key/button for matching key-up.
    static ACTIVE: [AtomicU32; 256] = [const { AtomicU32::new(0) }; 256];
    static ROBLOX_FRONT: OnceLock<Mutex<super::front::Front>> = OnceLock::new();

    fn roblox_is_front() -> bool {
        let front = ROBLOX_FRONT.get_or_init(|| Mutex::new(super::front::Front::default()));
        front.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).roblox()
    }

    fn key_mapping_index(input: Input) -> Option<usize> {
        let Input::Key(_) = input else { return None };
        if !input.presses() { return None; }
        let code = input.code();
        let scan = (code & 0x00FF) as usize;
        if scan == 0 { return None; }
        Some(scan | if code & 0xFF00 == 0xE000 { 0x100 } else { 0 })
    }

    fn key_event_mapping_index(scan_code: u32, flags: u32) -> Option<usize> {
        let scan = (scan_code as usize) & 0xFF;
        if scan == 0 { return None; }
        Some(scan | if flags & 0x01 != 0 { 0x100 } else { 0 })
    }

    fn encode_target(input: Input) -> Option<u32> {
        match input {
            Input::Key(index) if Input::Key(index).presses() && Input::Key(index).code() != 0 => {
                Some(MAPPED_KEY_BASE + index as u32)
            }
            Input::Mouse(index) if index < 5 => Some(MAPPED_MOUSE_BASE + index as u32),
            _ => None,
        }
    }

    /// Returns a scan code and KEYEVENTF flags for a real press or its matching release.
    fn keyboard_scan_flags(input: Input, down: bool) -> Option<(u16, u32)> {
        let Input::Key(_) = input else { return None };
        if !input.presses() { return None; }
        let code = input.code();
        let scan = (code & 0x00FF) as u16;
        if scan == 0 { return None; }
        let extended = code & 0xFF00 == 0xE000;
        let flags = 0x0008 | if extended { 0x0001 } else { 0 } | if down { 0 } else { 0x0002 };
        Some((scan, flags))
    }

    fn mapping_key(index: usize) -> Option<u32> {
        let encoded = KEY_MAPPINGS.get(index)?.load(Relaxed);
        (encoded != 0).then_some(encoded)
    }

    fn mapping_mouse(vk: usize) -> Option<u32> {
        let encoded = MOUSE_MAPPINGS.get(vk & 0xFF)?.load(Relaxed);
        (encoded != 0).then_some(encoded)
    }

    /// The original input is swallowed while its replacement is sent, so GetAsyncKeyState cannot be trusted.
    pub fn remapped_down(vk: usize) -> bool {
        ACTIVE[vk & 0xFF].load(Relaxed) != 0
    }

    /// Replaces the active map atomically from the hook's point of view.
    pub fn set_mappings(mappings: &[(Input, Input)]) {
        for active in &ACTIVE {
            let target = active.swap(0, Relaxed);
            if target != 0 { send_mapped(target, false); }
        }
        for entry in &KEY_MAPPINGS { entry.store(0, Relaxed); }
        for entry in &MOUSE_MAPPINGS { entry.store(0, Relaxed); }
        for (from, to) in mappings {
            let Some(target) = encode_target(*to) else { continue };
            match *from {
                Input::Key(_) => {
                    if let Some(source) = key_mapping_index(*from) {
                        KEY_MAPPINGS[source].store(target, Relaxed);
                    }
                }
                Input::Mouse(_) => {
                    let source = from.vk() as usize;
                    if source < MOUSE_MAPPINGS.len() {
                        MOUSE_MAPPINGS[source].store(target, Relaxed);
                    }
                }
            }
        }
    }

    /// Sends the replacement press/release with Tempo's marker, preventing recursive remapping.
    fn send_mapped(encoded: u32, down: bool) {
        let input = if encoded >= MAPPED_KEY_BASE {
            let index = (encoded - MAPPED_KEY_BASE) as usize;
            let Some((scan, flags)) = keyboard_scan_flags(Input::Key(index), down) else { return };
            NativeInput {
                kind: 1,
                data: InputData {
                    keyboard: KeyboardInput { vk: 0, scan, flags, time: 0, extra: OURS },
                },
            }
        } else if encoded >= MAPPED_MOUSE_BASE {
            let index = (encoded - MAPPED_MOUSE_BASE) as usize;
            let (data, down_flag, up_flag) = match index {
                0 => (0, 0x0002, 0x0004),
                1 => (0, 0x0008, 0x0010),
                2 => (0, 0x0020, 0x0040),
                3 => (1, 0x0080, 0x0100),
                4 => (2, 0x0080, 0x0100),
                _ => return,
            };
            NativeInput {
                kind: 0,
                data: InputData {
                    mouse: MouseInput {
                        dx: 0, dy: 0, data,
                        flags: if down { down_flag } else { up_flag },
                        time: 0, extra: OURS,
                    },
                },
            }
        } else { return; };
        unsafe { SendInput(1, &input, size_of::<NativeInput>() as i32); }
    }
'''
    engine = replace_once(engine, old_block, new_block, "Input Mapper scan-code mapping engine")

    old_keyboard = '''        if let Some(event) = event.filter(|e| e.extra != OURS) {
            // Keep the physical trigger state, even when its original event is remapped for Roblox.
            let source = event.vk as usize & 0xFF;
            let down = event.flags & 0x80 == 0;
            DOWN[source].store(down, Relaxed);
            if down {
                if roblox_is_front() && let Some(replacement) = mapping(source) {
                    ACTIVE[source].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[source].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }'''
    new_keyboard = '''        if let Some(event) = event.filter(|e| e.extra != OURS) {
            // Keep normal virtual-key state for macro triggers; match mapper sources by physical scan code.
            let source_vk = event.vk as usize & 0xFF;
            let down = event.flags & 0x80 == 0;
            DOWN[source_vk].store(down, Relaxed);
            if down {
                if roblox_is_front()
                    && let Some(source_scan) = key_event_mapping_index(event.scan, event.flags)
                    && let Some(replacement) = mapping_key(source_scan)
                {
                    ACTIVE[source_vk].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[source_vk].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }'''
    engine = replace_once(engine, old_keyboard, new_keyboard, "Input Mapper physical keyboard interception")

    old_mouse = '''        if event.extra != OURS && let Some((vk, pressed)) = mouse_button(w, event.data) {
            DOWN[vk].store(pressed, Relaxed);
            if pressed {
                if roblox_is_front() && let Some(replacement) = mapping(vk) {
                    ACTIVE[vk].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[vk].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }'''
    new_mouse = '''        if event.extra != OURS && let Some((vk, pressed)) = mouse_button(w, event.data) {
            DOWN[vk].store(pressed, Relaxed);
            if pressed {
                if roblox_is_front() && let Some(replacement) = mapping_mouse(vk) {
                    ACTIVE[vk].store(replacement, Relaxed);
                    send_mapped(replacement, true);
                    return 1;
                }
            } else {
                let active = ACTIVE[vk].swap(0, Relaxed);
                if active != 0 {
                    send_mapped(active, false);
                    return 1;
                }
            }
        }
        unsafe { CallNextHookEx(0, code, w, l) }'''
    engine = replace_once(engine, old_mouse, new_mouse, "Input Mapper mouse button interception")

    old_test = '''        #[test]
        fn remapped_physical_press_remains_held_until_release() {
            let _turn = TURN.lock().unwrap();
            ACTIVE[0x05].store(0x42, Relaxed);
            assert!(remapped_down(0x05));
            ACTIVE[0x05].store(0, Relaxed);
            assert!(!remapped_down(0x05));
        }'''
    new_test = '''        #[test]
        fn remapped_physical_press_remains_held_until_release() {
            let _turn = TURN.lock().unwrap();
            ACTIVE[0x05].store(0x42, Relaxed);
            assert!(remapped_down(0x05));
            ACTIVE[0x05].store(0, Relaxed);
            assert!(!remapped_down(0x05));
        }

        #[test]
        fn punctuation_keys_match_physical_scan_codes_and_release_cleanly() {
            for (name, scan) in [("Period", 0x34u16), ("Slash", 0x35u16), ("X", 0x2Du16)] {
                let input = Input::named(name).expect("key name should exist");
                assert_eq!(key_mapping_index(input), Some(scan as usize), "{name}");
                assert_eq!(key_event_mapping_index(scan as u32, 0), Some(scan as usize), "{name}");
                assert_eq!(keyboard_scan_flags(input, true), Some((scan, 0x0008)), "{name} down");
                assert_eq!(keyboard_scan_flags(input, false), Some((scan, 0x000A)), "{name} up");
            }
        }

        #[test]
        fn mouse5_to_x_uses_a_scan_code_keyboard_target() {
            let mouse5 = Input::named("Mouse5").unwrap();
            let x = Input::named("X").unwrap();
            assert_eq!(encode_target(mouse5), Some(MAPPED_MOUSE_BASE + 4));
            let Input::Key(index) = x else { panic!("X must be a keyboard input") };
            assert_eq!(encode_target(x), Some(MAPPED_KEY_BASE + index as u32));
            assert_eq!(keyboard_scan_flags(x, true), Some((0x2D, 0x0008)));
            assert_eq!(keyboard_scan_flags(x, false), Some((0x2D, 0x000A)));
        }'''
    engine = replace_once(engine, old_test, new_test, "Input Mapper punctuation and Mouse5 regression tests")

    for required in [
        "static KEY_MAPPINGS: [AtomicU32; 512]",
        "static MOUSE_MAPPINGS: [AtomicU32; 256]",
        "key_event_mapping_index(event.scan, event.flags)",
        "mapping_mouse(vk)",
        "punctuation_keys_match_physical_scan_codes_and_release_cleanly",
        "mouse5_to_x_uses_a_scan_code_keyboard_target",
    ]:
        if required not in engine:
            raise SystemExit(f"Input Mapper fix verification failed: missing {required}")
    engine_path.write_text(engine, encoding="utf-8", newline="\n")
    print("Applied Windows Input Mapper scan-code fix: Mouse 5 -> X, Period, Slash, punctuation, and paired releases.")

if __name__ == "__main__":
    main()
