#!/usr/bin/env python3
"""Apply the reviewed Tempo 1.10 source patch and set its release metadata."""
from __future__ import annotations

import base64
import gzip
import json
import re
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

VERSION = "1.10.0"
DISPLAY = "1.10"
ROOT = Path(__file__).resolve().parent


def read(path: Path) -> str:
    if not path.is_file():
        raise SystemExit(f"Required Tempo 1.10 file is missing: {path}")
    return path.read_text(encoding="utf-8")


def write(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8", newline="\n")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: tempo-1.10.py <extracted Tempo project directory>")
    project = Path(sys.argv[1]).resolve()
    if not (project / "Cargo.toml").is_file() or not (project / "src/gui.rs").is_file():
        raise SystemExit(f"Not a Tempo source project: {project}")

    # The Windows build pack has CRLF in these Rust files while the Unix source pack has LF.
    # Normalize both before applying the same reviewed patch on every platform.
    for relative in ("src/engine.rs", "src/macros.rs"):
        path = project / relative
        content = path.read_bytes()
        if b"\r\n" in content:
            path.write_bytes(content.replace(b"\r\n", b"\n"))

    encoded = read(ROOT / "tempo-1.10.patch.gz.b64").strip()
    archive = base64.b64decode(encoded, validate=True)
    try:
        patch = gzip.decompress(archive)
    except (gzip.BadGzipFile, EOFError, zlib.error):
        # Recover a valid raw DEFLATE payload if only the gzip checksum trailer is stale.
        if len(archive) < 18 or archive[:2] != bytes((31, 139)):
            raise SystemExit("Tempo 1.10 patch archive has an invalid gzip header.")
        flags = archive[3]
        offset = 10
        if flags & 4:
            extra_length = int.from_bytes(archive[offset:offset + 2], "little")
            offset += 2 + extra_length
        for flag in (8, 16):
            if flags & flag:
                end = archive.index(bytes((0,)), offset)
                offset = end + 1
        if flags & 2:
            offset += 2
        try:
            inflater = zlib.decompressobj(-zlib.MAX_WBITS)
            patch = inflater.decompress(archive[offset:-8]) + inflater.flush()
        except zlib.error as error:
            raise SystemExit(f"Tempo 1.10 patch DEFLATE data is damaged: {error}")
        # The gzip trailer can be stale even when the raw DEFLATE stream is complete.
        # Never accept a truncated stream: require the DEFLATE end marker, then let
        # git apply --check validate the full patch before any source files are changed.
        if not inflater.eof:
            raise SystemExit("Tempo 1.10 patch archive is truncated: DEFLATE stream did not reach its end marker.")
        expected_size = int.from_bytes(archive[-4:], "little")
        if (len(patch) & 0xFFFFFFFF) != expected_size:
            print(
                "Gzip size trailer mismatch "
                f"(trailer={expected_size}, decoded={len(patch)}); "
                "DEFLATE stream ended cleanly, so validating the patch with git."
            )
        else:
            print("Recovered patch payload; original gzip checksum trailer was invalid.")
    with tempfile.NamedTemporaryFile(prefix="tempo-110-", suffix=".patch", delete=False) as handle:
        patch_path = Path(handle.name)
        handle.write(patch)
    try:
        relative_project = project.relative_to(ROOT).as_posix()
        command = ["git", "apply", "--check", "--whitespace=nowarn", "--directory", relative_project, str(patch_path)]
        normal_check = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
        apply_args = ["git", "apply", "--whitespace=nowarn", "--directory", relative_project, str(patch_path)]
        if normal_check.returncode != 0:
            # The bundled patch's hunk length headers may be stale. --recount
            # reconstructs those counts from the actual +/-/context lines.
            recount_check = subprocess.run(
                command[:2] + ["--recount"] + command[2:],
                cwd=ROOT,
                text=True,
                capture_output=True,
            )
            if recount_check.returncode != 0:
                lines = patch.decode("utf-8", errors="replace").splitlines()
                diagnostic = "\\n".join(
                    f"{index + 1}: {lines[index]}"
                    for index in range(max(0, 84), min(len(lines), 98))
                )
                raise SystemExit(
                    "Tempo 1.10 patch does not apply, even with corrected hunk counts. "
                    f"Standard check: {normal_check.stderr.strip()} "
                    f"Recount check: {recount_check.stderr.strip()} "
                    f"Patch excerpt:\\n{diagnostic}"
                )
            apply_args.insert(2, "--recount")
            print("Patch hunk counts were stale; validated the complete patch with git apply --recount.")
        subprocess.run(apply_args, cwd=ROOT, check=True)
    finally:
        patch_path.unlink(missing_ok=True)

    manifest_path = project / "Cargo.toml"
    manifest = read(manifest_path)
    updated = re.sub(r'(?m)^version\s*=\s*"[^"]+"\s*$', f'version = "{VERSION}"', manifest, count=1)
    if updated == manifest:
        raise SystemExit("Could not set the Tempo package version in Cargo.toml")
    write(manifest_path, updated)

    lock_path = project / "Cargo.lock"
    if lock_path.exists():
        lock = read(lock_path)
        updated = re.sub(
            r'(?ms)(\[\[package\]\]\nname = "zyroflow"\nversion = )"[^"]+"',
            rf'\g<1>"{VERSION}"',
            lock,
            count=1,
        )
        if updated == lock:
            raise SystemExit("Could not update the Tempo package entry in Cargo.lock")
        write(lock_path, updated)

    changelog_source_path = project / "src/changelog.rs"
    changelog_source = read(changelog_source_path)
    updated = re.sub(r'(?m)^pub const DISPLAY: &str = "[^"]+";$', f'pub const DISPLAY: &str = "{DISPLAY}";', changelog_source, count=1)
    if updated == changelog_source:
        raise SystemExit("Could not set the Tempo display version")
    write(changelog_source_path, updated)

    changelog_path = project / "changelog.json"
    history = json.loads(read(changelog_path))
    previous = [item for item in history.get("versions", []) if item.get("version") != VERSION]
    release = {
        "version": VERSION,
        "date": "2026-12-28",
        "changes": [
            "Fixed macro playback cancellation so a released trigger cannot run the next step after a wait.",
            "Added stable Discovery import tracking and duplicate protection for matching macro steps and timings.",
            "Kept .tempo and legacy .lore macro imports compatible.",
            "Removed the Discovery statistics hero while retaining its heading and subtitle.",
            "Added local automatic backups with manual backup and restore controls.",
            "Added Windows Input Mapper remaps that suppress original inputs and mirror press and release while Roblox is focused.",
        ],
    }
    history["versions"] = [release] + previous
    write(changelog_path, json.dumps(history, indent=2, ensure_ascii=False) + "\n")

    # Fail early if any core 1.10 feature did not land in the extracted source.
    checks = {
        "stable Discovery source ID": "pub source_id: Option<u64>",
        "automatic backup": "fn automatic_backup(saved: &Saved)",
        "manual restore": "fn restore_backup(&mut self, ctx: &egui::Context)",
        "Input Mapper": "Input Mapper",
        "stop-aware wait": "if !rest(Instant::now() + time, stop)",
    }
    combined = read(project / "src/macros.rs") + read(project / "src/gui.rs") + read(project / "src/engine.rs") + read(project / "src/discord.rs")
    missing = [label for label, fragment in checks.items() if fragment not in combined]
    if missing:
        raise SystemExit("Tempo 1.10 source verification failed: " + ", ".join(missing))

    print(f"Configured Tempo {DISPLAY} (semantic version {VERSION}) and applied the reviewed 1.10 feature patch.")


if __name__ == "__main__":
    main()
