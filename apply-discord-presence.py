#!/usr/bin/env python3
"""Apply Tempo's Discord Rich Presence and Roblox experience detection patch."""
from __future__ import annotations

import base64
import gzip
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def replace_once(source: str, old: str, new: str, label: str) -> str:
    count = source.count(old)
    if count == 0 and source.count(new) == 1:
        return source
    if count != 1:
        raise SystemExit(f"Expected one {label} anchor, found {count}; refusing an unsafe partial edit.")
    return source.replace(old, new, 1)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: apply-discord-presence.py <extracted Tempo project directory>")
    project = Path(sys.argv[1]).resolve()
    discord_path = project / "src/discord.rs"
    gui_path = project / "src/gui.rs"
    if not (project / "Cargo.toml").is_file() or not discord_path.is_file() or not gui_path.is_file():
        raise SystemExit(f"Not a Tempo source project: {project}")

    encoded = (ROOT / "discord-presence.rs.gz.b64").read_text(encoding="ascii").strip()
    try:
        discord_source = gzip.decompress(base64.b64decode(encoded, validate=True)).decode("utf-8")
    except Exception as exc:
        raise SystemExit(f"The bundled Discord Rich Presence source is corrupt: {exc}")
    required = [
        "ZYROFLOW_DISCORD_APP_ID",
        '"details": state',
        '"state": "Made by ZyroRBX"',
        '"large_image": "tempo_logo"',
        '"label": "Download Tempo"',
        '"label": "Join Zyro Central"',
        "! Joining game",
        "Time to disconnect replication data",
        "https://apis.roblox.com/universes/v1/places/",
        "https://games.roblox.com/v1/games?universeIds=",
    ]
    missing = [fragment for fragment in required if fragment not in discord_source]
    if missing:
        raise SystemExit("Discord Rich Presence source is incomplete: " + ", ".join(missing))
    discord_path.write_text(discord_source, encoding="utf-8", newline="\n")

    gui = gui_path.read_text(encoding="utf-8")
    gui = replace_once(
        gui,
        """        let on = self.saved.macros.iter().filter(|m| m.enabled).count();
        self.discord.show(self.saved.discord.then_some((on, self.saved.macros.len())));""",
        """        self.discord.show(self.saved.discord);""",
        "Discord activity status wiring",
    )
    gui = replace_once(
        gui,
        '''            let rect = line(ui, card, 2, tr!("Discord status"), tr!("Shows Tempo on your Discord profile, with how many macros are on."), 76.0);''',
        '''            let rect = line(ui, card, 2, tr!("Discord status"), tr!("Shows Tempo and the Roblox experience you're playing on your Discord profile."), 76.0);''',
        "Discord status setting description",
    )
    gui_path.write_text(gui, encoding="utf-8", newline="\n")

    final_discord = discord_path.read_text(encoding="utf-8")
    final_gui = gui_path.read_text(encoding="utf-8")
    checks = {
        "experience name line": '"details": state',
        "creator attribution line": '"state": "Made by ZyroRBX"',
        "Tempo artwork": '"large_image": "tempo_logo"',
        "creator artwork tooltip": '"large_text": "Made by ZyroRBX"',
        "Download button": '"label": "Download Tempo"',
        "Zyro Central button": '"label": "Join Zyro Central"',
        "Roblox log detection": "fn joining_place_id(line: &str)",
        "Discord setting wiring": "self.discord.show(self.saved.discord);",
        "setting copy": "the Roblox experience you're playing",
        "log reader closure": "if !is_player { return None; }",
    }
    joined = final_discord + final_gui
    failed = [name for name, fragment in checks.items() if fragment not in joined]
    if failed:
        raise SystemExit("Discord Rich Presence verification failed: " + ", ".join(failed))
    print("Applied Discord Rich Presence with Roblox experience detection and verified the source anchors.")


if __name__ == "__main__":
    main()
