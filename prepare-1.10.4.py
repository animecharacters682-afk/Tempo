#!/usr/bin/env python3
"""Prepare the Tempo 1.10.4 release metadata after the maintained 1.10.3 patch set."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

OLD = "1.10.3"
NEW = "1.10.4"


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 0 and new in source:
        return source
    if count != 1:
        raise SystemExit(f"Expected one {label} anchor, found {count}; refusing an unsafe version update.")
    return source.replace(old, new, 1)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: prepare-1.10.4.py <Tempo project directory>")
    project = Path(sys.argv[1]).resolve()
    cargo_path = project / "Cargo.toml"
    lock_path = project / "Cargo.lock"
    changelog_path = project / "changelog.json"
    rust_changelog_path = project / "src" / "changelog.rs"

    for path in (cargo_path, changelog_path, rust_changelog_path):
        if not path.is_file():
            raise SystemExit(f"Required release metadata file is missing: {path}")

    cargo = cargo_path.read_text(encoding="utf-8")
    cargo = replace_once(cargo, f'version = "{OLD}"', f'version = "{NEW}"', "Cargo.toml package version")
    cargo_path.write_text(cargo, encoding="utf-8", newline="\n")

    # The compact source archive intentionally omits Cargo.lock. If a lockfile is
    # present, keep its root package in sync; otherwise Cargo generates it at build time.
    if lock_path.is_file():
        lock = lock_path.read_text(encoding="utf-8")
        pattern = re.compile(r'(\[\[package\]\]\nname = "zyroflow"\nversion = ")' + re.escape(OLD) + r'(")')
        lock, count = pattern.subn(r'\g<1>' + NEW + r'\g<2>', lock)
        if count != 1:
            raise SystemExit(f"Expected exactly one zyroflow package version in Cargo.lock; found {count}.")
        lock_path.write_text(lock, encoding="utf-8", newline="\n")
    else:
        print("Cargo.lock is not bundled; Cargo will generate it from Tempo 1.10.4 at build time.")

    rust_changelog = rust_changelog_path.read_text(encoding="utf-8")
    rust_changelog = replace_once(
        rust_changelog,
        f'pub const DISPLAY: &str = "{OLD}";',
        f'pub const DISPLAY: &str = "{NEW}";',
        "Rust About/display version",
    )
    rust_changelog_path.write_text(rust_changelog, encoding="utf-8", newline="\n")

    changelog = json.loads(changelog_path.read_text(encoding="utf-8"))
    versions = changelog.get("versions")
    if not isinstance(versions, list):
        raise SystemExit("The shared changelog has an invalid versions list.")
    # Earlier compatibility patches can rewrite the copied changelog. Install the
    # release entry here, after all those patches, so the binary and bundled notes match.
    versions = [item for item in versions if not isinstance(item, dict) or item.get("version") != NEW]
    versions.insert(0, {
        "version": NEW,
        "date": "2026-12-31",
        "changes": [
            "Fixes Windows macro triggers that were cleared by a false GetAsyncKeyState result even while the installed keyboard or mouse hook reported the physical press."
        ]
    })
    changelog["versions"] = versions
    changelog_path.write_text(
        json.dumps(changelog, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
        newline="\n",
    )

    # Parse back the exact bytes written so a bad encoding/newline cannot enter the build.
    json.loads(changelog_path.read_text(encoding="utf-8"))
    print("Prepared Tempo 1.10.4 Cargo, lockfile, UI display and changelog metadata.")


if __name__ == "__main__":
    main()
