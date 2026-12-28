#!/usr/bin/env python3
"""Synchronize Tempo translation keys to the canonical Rust-exported UI strings."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

PLACEHOLDERS = re.compile(r"\{([^}]+)\}")


def placeholder_names(value: str) -> list[str]:
    return sorted(PLACEHOLDERS.findall(value))


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: sync-locales.py <assets/lang directory> <Rust text export>", file=sys.stderr)
        return 2

    locale_dir = Path(sys.argv[1]).resolve()
    export_path = Path(sys.argv[2]).resolve()
    if not locale_dir.is_dir():
        raise SystemExit(f"Missing locale directory: {locale_dir}")
    if not export_path.is_file():
        raise SystemExit(f"Missing canonical Rust text export: {export_path}")

    with export_path.open("r", encoding="utf-8-sig") as stream:
        exported = json.load(stream)
    if not isinstance(exported, list) or len(exported) <= 200 or "Paste a macro" not in exported:
        raise SystemExit("The Rust translator export is incomplete; refusing to alter locale files.")
    if any(not isinstance(text, str) for text in exported):
        raise SystemExit("The Rust translator export contains a non-string entry.")

    canonical = sorted(set(exported))
    canonical_set = set(canonical)
    added = removed = repaired = 0
    locale_files = sorted(locale_dir.glob("*.json"))
    if not locale_files:
        raise SystemExit(f"No locale JSON files found in {locale_dir}")

    for path in locale_files:
        with path.open("r", encoding="utf-8-sig") as stream:
            original = json.load(stream)
        if not isinstance(original, dict):
            raise SystemExit(f"Locale catalog is not a JSON object: {path.name}")

        # Preserve existing translations, drop only keys not used by the Rust UI,
        # and add English fallbacks for new strings. Rebuild in stable key order.
        current: dict[str, str] = {}
        for key in canonical:
            value = original.get(key)
            if key not in original:
                added += 1
                value = key
            elif not isinstance(value, str) or not value.strip() or placeholder_names(value) != placeholder_names(key):
                repaired += 1
                value = key
            current[key] = value
        removed += len(set(original) - canonical_set)

        # Confirm every platform writes precisely the same key set before Rust tests run.
        if set(current) != canonical_set:
            raise SystemExit(f"Locale synchronization did not produce the canonical key set for {path.name}")
        with path.open("w", encoding="utf-8", newline="\n") as stream:
            json.dump(current, stream, ensure_ascii=False, indent=2)
            stream.write("\n")

    print(
        f"Synchronized {len(locale_files)} locale catalogs against {len(canonical)} canonical Rust UI strings; "
        f"added {added} fallback(s), removed {removed} obsolete key(s), repaired {repaired} translation(s)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
