#!/usr/bin/env python3
"""Make installed Windows input hooks authoritative for macro-trigger state."""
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
        raise SystemExit("usage: fix-hooked-key-state.py <Tempo project directory>")

    project = Path(sys.argv[1]).resolve()
    engine_path = project / "src" / "engine.rs"
    if not engine_path.is_file():
        raise SystemExit(f"Tempo engine source is missing: {engine_path}")
    engine = engine_path.read_text(encoding="utf-8")

    old_helper = """    /// XBUTTON1/XBUTTON2 are tracked by the low-level mouse hook. Do not clear their
    /// state from GetAsyncKeyState: Windows can return zero when that query is denied
    /// for the foreground process, which is indistinguishable from a released button.
    pub fn async_state_may_clear_hooked_input(input: Input) -> bool {
        !matches!(input, Input::Mouse(3 | 4))
    }
"""
    new_helper = """    /// Use the installed low-level/raw-input hook as the authoritative state source.
    /// GetAsyncKeyState is only a fallback when no hook is available: it can report zero
    /// for a pressed key while another process (for example, Roblox) owns the foreground.
    pub fn read_input_state(hooked: bool, hook_down: bool, fallback: impl FnOnce() -> bool) -> bool {
        if hooked { hook_down } else { fallback() }
    }
"""
    engine = replace_once(engine, old_helper, new_helper, "authoritative hook-state helper")

    old_reader = """                let hooked_down = hook::DOWN[index].load(Relaxed);
                if hooked_down && hook::remapped_down(index) {
                    return true;
                }
                // Unit tests deliver hook events directly and cannot mirror the OS key-state table.
                // Keep OS reconciliation in release builds, where GetAsyncKeyState reflects hardware state.
                #[cfg(not(test))]
                if hooked_down
                    && hook::async_state_may_clear_hooked_input(input)
                    && unsafe { GetAsyncKeyState(input.vk()) } >= 0
                {
                    hook::DOWN[index].store(false, Relaxed);
                    return false;
                }
                return hooked_down;
"""
    new_reader = """                let hooked_down = hook::DOWN[index].load(Relaxed) || hook::remapped_down(index);
                return hook::read_input_state(
                    hooked,
                    hooked_down,
                    || (unsafe { GetAsyncKeyState(input.vk()) }) < 0,
                );
"""
    engine = replace_once(engine, old_reader, new_reader, "Windows input-state reconciliation")

    old_test = """        #[test]
        fn xbutton_macro_triggers_trust_the_low_level_hook_state() {
            assert!(!async_state_may_clear_hooked_input(Input::named("Mouse4").unwrap()));
            assert!(!async_state_may_clear_hooked_input(Input::named("Mouse5").unwrap()));
            assert!(async_state_may_clear_hooked_input(Input::named("A").unwrap()));
        }
"""
    new_test = """        #[test]
        fn installed_hook_state_wins_over_a_false_async_key_state() {
            // A foreground game may make GetAsyncKeyState report "up" while the hook
            // has already received the physical key-down event. The hook must win.
            assert!(read_input_state(true, true, || false));
            assert!(!read_input_state(true, false, || true));
        }

        #[test]
        fn async_key_state_is_used_only_when_no_hook_is_available() {
            assert!(read_input_state(false, false, || true));
            assert!(!read_input_state(false, true, || false));
        }
"""
    engine = replace_once(engine, old_test, new_test, "hook-authoritative regression tests")

    required = [
        "pub fn read_input_state(hooked: bool, hook_down: bool, fallback: impl FnOnce() -> bool)",
        "hook::read_input_state(",
        "installed_hook_state_wins_over_a_false_async_key_state",
        "async_key_state_is_used_only_when_no_hook_is_available",
    ]
    missing = [item for item in required if item not in engine]
    if missing:
        raise SystemExit("Hook-state fix verification failed: missing " + ", ".join(missing))
    if "async_state_may_clear_hooked_input" in engine:
        raise SystemExit("Old hook-clearing policy remains in the engine.")

    engine_path.write_text(engine, encoding="utf-8", newline="\n")
    print("Applied authoritative Windows hook-state handling and release-regression tests.")


if __name__ == "__main__":
    main()
