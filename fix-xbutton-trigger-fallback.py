#!/usr/bin/env python3
"""Keep Windows XBUTTON1/XBUTTON2 macro triggers from false-clearing hook state."""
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
        raise SystemExit("usage: fix-xbutton-trigger-fallback.py <Tempo project directory>")
    engine_path = Path(sys.argv[1]).resolve() / "src" / "engine.rs"
    if not engine_path.is_file():
        raise SystemExit(f"Tempo engine source is missing: {engine_path}")
    engine = engine_path.read_text(encoding="utf-8")

    old_helper = """    pub fn remapped_down(vk: usize) -> bool {
        ACTIVE[vk & 0xFF].load(Relaxed) != 0
    }
"""
    new_helper = """    pub fn remapped_down(vk: usize) -> bool {
        ACTIVE[vk & 0xFF].load(Relaxed) != 0
    }

    /// XBUTTON1/XBUTTON2 are tracked by the low-level mouse hook. Do not clear their
    /// state from GetAsyncKeyState: Windows can return zero when that query is denied
    /// for the foreground process, which is indistinguishable from a released button.
    pub fn async_state_may_clear_hooked_input(input: Input) -> bool {
        !matches!(input, Input::Mouse(3 | 4))
    }
"""
    engine = replace_once(engine, old_helper, new_helper, "XBUTTON hook-state policy")

    old_check = """                #[cfg(not(test))]
                if hooked_down && unsafe { GetAsyncKeyState(input.vk()) } >= 0 {
                    hook::DOWN[index].store(false, Relaxed);
                    return false;
                }
"""
    new_check = """                #[cfg(not(test))]
                if hooked_down
                    && hook::async_state_may_clear_hooked_input(input)
                    && unsafe { GetAsyncKeyState(input.vk()) } >= 0
                {
                    hook::DOWN[index].store(false, Relaxed);
                    return false;
                }
"""
    engine = replace_once(engine, old_check, new_check, "GetAsyncKeyState reconciliation guard")

    old_test = """        #[test]
        fn both_xbuttons_are_decoded_on_press_and_release() {
            assert_eq!(mouse_button(0x20B, 1 << 16), Some((0x05, true)));
            assert_eq!(mouse_button(0x20C, 1 << 16), Some((0x05, false)));
            assert_eq!(mouse_button(0x20B, 2 << 16), Some((0x06, true)));
            assert_eq!(mouse_button(0x20C, 2 << 16), Some((0x06, false)));
            assert_eq!(mouse_button(0x20B, 0), None);
        }
"""
    new_test = old_test + """
        #[test]
        fn xbutton_macro_triggers_trust_the_low_level_hook_state() {
            assert!(!async_state_may_clear_hooked_input(Input::named("Mouse4").unwrap()));
            assert!(!async_state_may_clear_hooked_input(Input::named("Mouse5").unwrap()));
            assert!(async_state_may_clear_hooked_input(Input::named("A").unwrap()));
        }

        #[test]
        fn keyboard_hook_failure_does_not_disable_mouse_hook() {
            assert_eq!(hook_availability(false, true, true), (true, true));
            assert_eq!(hook_availability(false, true, false), (false, true));
            assert_eq!(hook_availability(true, false, false), (true, false));
        }

        #[test]
        fn a_live_hook_keeps_hardware_trigger_state_separate_from_macro_output() {
            assert!(super::super::ignore_synthetic_input(true, false));
            assert!(!super::super::ignore_synthetic_input(true, true));
            assert!(!super::super::ignore_synthetic_input(false, false));
        }

        #[test]
        fn both_side_buttons_fire_press_macros() {
            use crate::engine::Engine;
            use crate::macros::{Macro, Mode, Step};
            let _turn = TURN.lock().unwrap();
            let nap = |ms| std::thread::sleep(std::time::Duration::from_millis(ms));
            let side = |message, button: u32| unsafe {
                pointer(0, message, &Pointer {
                    x: 0, y: 0, data: button << 16, flags: 0, time: 0, extra: 0
                } as *const Pointer as isize)
            };

            for (name, button) in [("Mouse4", 1u32), ("Mouse5", 2u32)] {
                let engine = Engine::start();
                engine.set_macros(vec![Macro {
                    name: format!("{name} trigger regression"),
                    trigger: name.into(),
                    mode: Mode::Press,
                    enabled: true,
                    steps: vec![Step::Wait(10)],
                    ..Macro::default()
                }]);
                engine.set_on(true);
                nap(80);
                side(0x20B, button);
                nap(50);
                side(0x20C, button);
                nap(60);
                assert_eq!(engine.shared.fired.load(Relaxed), 1, "{name} should start the macro exactly once");
            }
        }
"""
    engine = replace_once(engine, old_test, new_test, "XBUTTON trigger regression test")

    # Install and report the keyboard and mouse hooks independently. A failed keyboard
    # hook must not prevent Windows side-button triggers from working.
    engine = replace_once(engine, "    pub fn start() -> bool {", "    pub fn start() -> (bool, bool) {", "hook startup return type")
    engine = replace_once(engine, "        static HOOKED: OnceLock<bool> = OnceLock::new();", "        static HOOKED: OnceLock<(bool, bool)> = OnceLock::new();", "hook availability cache")
    engine = replace_once(
        engine,
        "                let set = unsafe { SetWindowsHookExW(13, key, module, 0) != 0 && SetWindowsHookExW(14, pointer, module, 0) != 0 };",
        "                let keyboard_set = unsafe { SetWindowsHookExW(13, key, module, 0) != 0 };\n                let mouse_set = unsafe { SetWindowsHookExW(14, pointer, module, 0) != 0 };",
        "independent Windows hook installation"
    )
    engine = replace_once(engine, "                let _ = tell.send(set);\n", "", "early hook availability reply")
    engine = replace_once(
        engine,
        "                HEARD.store(heard, Relaxed);\n",
        "                HEARD.store(heard, Relaxed);\n                let availability = hook_availability(keyboard_set, mouse_set, heard);\n                let _ = tell.send(availability);\n",
        "hook availability reply"
    )
    engine = replace_once(engine, "                while (set || heard) &&", "                while (keyboard_set || mouse_set || heard) &&", "hook message loop condition")
    engine = replace_once(engine, "            told.recv().unwrap_or(false)", "            told.recv().unwrap_or((false, false))", "hook startup fallback")
    engine = replace_once(
        engine,
        "    pub fn start() -> (bool, bool) {",
        "    fn hook_availability(keyboard_hook: bool, mouse_hook: bool, raw_keyboard: bool) -> (bool, bool) {\n        (keyboard_hook || raw_keyboard, mouse_hook)\n    }\n\n    pub fn start() -> (bool, bool) {",
        "hook availability helper"
    )

    old_reader = """struct Reader {
    #[cfg(windows)]
    hooked: bool,
    #[cfg(not(windows))]
    device: DeviceState,
    #[cfg(not(windows))]
    down: (Vec<device_query::Keycode>, Vec<bool>),
}
"""
    new_reader = """struct Reader {
    #[cfg(windows)]
    hooked_keyboard: bool,
    #[cfg(windows)]
    hooked_mouse: bool,
    #[cfg(not(windows))]
    device: DeviceState,
    #[cfg(not(windows))]
    down: (Vec<device_query::Keycode>, Vec<bool>),
}
"""
    engine = replace_once(engine, old_reader, new_reader, "separate input hook states")

    old_new = """        #[cfg(windows)]
        return Some(Reader { hooked: hook::start() });
"""
    new_new = """        #[cfg(windows)]
        return Some({
            let (hooked_keyboard, hooked_mouse) = hook::start();
            Reader { hooked_keyboard, hooked_mouse }
        });
"""
    engine = replace_once(engine, old_new, new_new, "reader initialization")

    old_check = """            if self.hooked {
                let index = input.vk() as usize & 0xFF;
"""
    new_check = """            let hooked = match input {
                Input::Key(_) => self.hooked_keyboard,
                Input::Mouse(_) => self.hooked_mouse,
            };
            if hooked {
                let index = input.vk() as usize & 0xFF;
"""
    engine = replace_once(engine, old_check, new_check, "input state routing")

    # Preserve physical trigger state when a macro also emits that same input. Windows
    # hooks already filter Tempo's marked SendInput events; only the polling fallback
    # needs the synthetic-state suppression.
    engine = replace_once(
        engine,
        "struct Reader {",
        "fn ignore_synthetic_input(synthetic: bool, hooked: bool) -> bool {\n    synthetic && !hooked\n}\n\nstruct Reader {",
        "synthetic input suppression helper"
    )
    old_down_guard = """        // The top bit is set while the key is down, which makes the number negative.
        if synthetic_down(input) { return false; }
        #[cfg(windows)]
        {
            let hooked = match input {
                Input::Key(_) => self.hooked_keyboard,
                Input::Mouse(_) => self.hooked_mouse,
            };
            if hooked {
"""
    new_down_guard = """        // The top bit is set while the key is down, which makes the number negative.
        #[cfg(windows)]
        let hooked = match input {
            Input::Key(_) => self.hooked_keyboard,
            Input::Mouse(_) => self.hooked_mouse,
        };
        #[cfg(not(windows))]
        let hooked = false;
        if ignore_synthetic_input(synthetic_down(input), hooked) { return false; }
        #[cfg(windows)]
        {
            if hooked {
"""
    engine = replace_once(engine, old_down_guard, new_down_guard, "hardware input state before synthetic suppression")

    old_held_guard = """    fn is_held(&self, input: Input) -> bool {
        if synthetic_down(input) { return false; }
        #[cfg(windows)]
        return self.is_down(input) || (unsafe { GetAsyncKeyState(input.vk()) }) < 0;
        #[cfg(not(windows))]
        self.is_down(input)
    }
"""
    new_held_guard = """    fn is_held(&self, input: Input) -> bool {
        #[cfg(windows)]
        let hooked = match input {
            Input::Key(_) => self.hooked_keyboard,
            Input::Mouse(_) => self.hooked_mouse,
        };
        #[cfg(not(windows))]
        let hooked = false;
        if ignore_synthetic_input(synthetic_down(input), hooked) { return false; }
        #[cfg(windows)]
        return self.is_down(input) || (unsafe { GetAsyncKeyState(input.vk()) }) < 0;
        #[cfg(not(windows))]
        self.is_down(input)
    }
"""
    engine = replace_once(engine, old_held_guard, new_held_guard, "held input synthetic suppression")

    for required in [
        "async_state_may_clear_hooked_input(input)",
        "XBUTTON1/XBUTTON2 are tracked by the low-level mouse hook",
        "xbutton_macro_triggers_trust_the_low_level_hook_state",
        "keyboard_hook_failure_does_not_disable_mouse_hook",
        "hook_availability(keyboard_set, mouse_set, heard)",
        "ignore_synthetic_input(synthetic_down(input), hooked)",
        "fn ignore_synthetic_input(synthetic: bool, hooked: bool) -> bool",
        "both_side_buttons_fire_press_macros",
    ]:
        if required not in engine:
            raise SystemExit(f"XBUTTON trigger fix verification failed: missing {required}")
    engine_path.write_text(engine, encoding="utf-8", newline="\n")
    print("Applied Windows Mouse 4/Mouse 5 macro-trigger state fix and regression test.")

if __name__ == "__main__":
    main()
