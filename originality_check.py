#!/usr/bin/env python3
"""Heuristic release gate for preserving notices and documenting source provenance.

This tool is a compliance aid, not a copyright detector or legal opinion.
A passing result does not prove independent authorship.
"""
from __future__ import annotations

import argparse
import hashlib
import re
import sys
import tomllib
from pathlib import Path

TEXT_SUFFIXES = {
    ".rs", ".toml", ".json", ".ron", ".md", ".txt", ".svg", ".html",
    ".css", ".js", ".ts", ".py", ".ps1", ".yml", ".yaml", ".xml",
}
ASSET_SUFFIXES = {
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".ico", ".ttf", ".otf",
    ".woff", ".woff2", ".mp3", ".wav", ".ogg", ".mp4",
}
SKIP_DIRS = {".git", "target", "node_modules", "dist", ".venv", "__pycache__"}
PROVENANCE_PATTERN = re.compile(
    r"\bLore(?:\s+v?\d+(?:\.\d+)*)?\b|Shohei Ohtaki|Motion Prompt\s*#?\s*(?:009|013)",
    re.IGNORECASE,
)


def read_utf8(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return ""


def iter_project_files(root: Path):
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        relative_parts = path.relative_to(root).parts
        if any(part in SKIP_DIRS for part in relative_parts):
            continue
        yield path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--repo-root", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    project = args.project.resolve()
    repo = args.repo_root.resolve()
    output = args.output.resolve()
    if not project.is_dir() or not repo.is_dir():
        print("Originality check failed: project or repository directory is missing.", file=sys.stderr)
        return 2

    readme = read_utf8(repo / "README.md")
    notices = read_utf8(repo / "THIRD-PARTY-NOTICES.md")
    roadmap = read_utf8(repo / "ORIGINALITY-ROADMAP.md")
    upstream_license = project / "LICENSE"
    license_text = read_utf8(upstream_license)

    checks = [
        ("Repository README identifies this as a modified derivative",
         "modified derivative" in readme.lower()),
        ("Third-party notice identifies Lore v1.1.0",
         "lore v1.1.0" in notices.lower()),
        ("Third-party notice preserves the no-sale / written-permission warning",
         "do not sell" in notices.lower() and "written permission" in notices.lower()),
        ("Originality roadmap says this is not a clean-room rewrite",
         "not yet a clean-room rewrite" in roadmap.lower()),
        ("Upstream LICENSE exists and is non-empty",
         upstream_license.is_file() and bool(license_text.strip())),
        ("Cargo.toml exists",
         (project / "Cargo.toml").is_file()),
    ]

    scanned_text_files = 0
    provenance_hits: list[str] = []
    assets: list[tuple[str, str]] = []
    for path in iter_project_files(project):
        relative = path.relative_to(project).as_posix()
        suffix = path.suffix.lower()
        if suffix in TEXT_SUFFIXES and path.stat().st_size <= 2_000_000:
            text = read_utf8(path)
            if text:
                scanned_text_files += 1
                for line_number, line in enumerate(text.splitlines(), start=1):
                    if PROVENANCE_PATTERN.search(line):
                        snippet = " ".join(line.strip().split())
                        if len(snippet) > 180:
                            snippet = snippet[:177] + "..."
                        provenance_hits.append(
                            f"- {relative}:{line_number} — {snippet}"
                        )
        if suffix in ASSET_SUFFIXES and path.stat().st_size <= 25_000_000:
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            assets.append((relative, digest))

    lock_path = project / "Cargo.lock"
    locked_packages: list[str] = []
    if lock_path.is_file():
        try:
            lock_data = tomllib.loads(read_utf8(lock_path))
            for package in lock_data.get("package", []):
                locked_packages.append(
                    f"{package.get('name', 'unknown')} {package.get('version', 'unknown')}"
                )
        except (tomllib.TOMLDecodeError, OSError):
            locked_packages.append("Cargo.lock exists but could not be parsed")

    license_files = []
    for path in iter_project_files(project):
        if path.name.upper().startswith(("LICENSE", "COPYING", "NOTICE", "PATENTS")):
            license_files.append(path.relative_to(project).as_posix())

    lines = [
        "# ZyroFlow originality and license review",
        "",
        "Automated pre-release report. This is a heuristic source-and-notice review, not legal advice.",
        "A passing result does not prove independent authorship, determine whether all code is licensed,",
        "or guarantee that no copyright claim will be made.",
        "",
        "## Required release checks",
        "",
    ]
    for label, passed in checks:
        lines.append(f"- [{'x' if passed else ' '}] {label}")
    lines.extend([
        "",
        f"Result: {'PASS' if all(passed for _, passed in checks) else 'BLOCKED'}",
        "",
        "## Scan summary",
        "",
        f"- Text files scanned: {scanned_text_files}",
        f"- Potential upstream / attribution references found: {len(provenance_hits)}",
        f"- Image, font, audio and video assets inventoried: {len(assets)}",
        f"- Cargo.lock packages listed: {len(locked_packages)}",
        "",
        "## Potential upstream / attribution references",
        "",
        "These are text matches for review; they are not a complete code-origin analysis.",
    ])
    lines.extend(provenance_hits[:250] if provenance_hits else ["- No matching text references found."])
    if len(provenance_hits) > 250:
        lines.append(f"- ... {len(provenance_hits) - 250} additional matches omitted.")

    lines.extend(["", "## License / notice files in the source tree", ""])
    lines.extend([f"- {item}" for item in license_files[:250]] if license_files
                 else ["- No license / notice files found by filename."])

    lines.extend([
        "",
        "## Locked Rust dependencies",
        "",
        "Cargo.lock identifies package names and versions, but it does not provide a complete license inventory.",
        "Review the license metadata and notices for direct and transitive dependencies before distribution.",
    ])
    lines.extend([f"- {item}" for item in locked_packages[:250]] if locked_packages
                 else ["- No parseable Cargo.lock package list found."])

    lines.extend([
        "",
        "## Binary asset inventory (SHA-256)",
        "",
        "Hashes identify the files reviewed; they do not establish who owns or may license an asset.",
    ])
    lines.extend([f"- {name} — {digest}" for name, digest in assets[:250]] if assets
                 else ["- No matching binary assets found."])

    lines.extend([
        "",
        "## Required human review",
        "",
        "- Confirm the upstream MIT license and all original copyright / attribution notices remain intact.",
        "- Confirm the upstream no-sale restriction is resolved in writing before any paid or commercial distribution.",
        "- Review every listed asset and every direct / transitive dependency for its actual license and permissions.",
        "- Do not describe this version as copyright-free, 100% original, or clean-room.",
        "- A true independent implementation requires replacing all derived expressive code and assets, followed by a code-origin review.",
        "",
    ])

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(lines), encoding="utf-8")
    for label, passed in checks:
        print(f"{'PASS' if passed else 'FAIL'}: {label}")
    print(f"Scanned {scanned_text_files} text files; found {len(provenance_hits)} potential attribution references.")
    print(f"Review report: {output}")
    return 0 if all(passed for _, passed in checks) else 1


if __name__ == "__main__":
    raise SystemExit(main())
