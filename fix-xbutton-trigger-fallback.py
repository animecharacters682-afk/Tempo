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
"""
    engine = replace_once(engine, old_test, new_test, "XBUTTON trigger regression test")

    for required in [
        "async_state_may_clear_hooked_input(input)",
        "XBUTTON1/XBUTTON2 are tracked by the low-level mouse hook",
        "xbutton_macro_triggers_trust_the_low_level_hook_state",
    ]:
        if required not in engine:
            raise SystemExit(f"XBUTTON trigger fix verification failed: missing {required}")
    engine_path.write_text(engine, encoding="utf-8", newline="\\n")
    print("Applied Windows Mouse 4/Mouse 5 macro-trigger state fix and regression test.")

if __name__ == "__main__":
    main()
