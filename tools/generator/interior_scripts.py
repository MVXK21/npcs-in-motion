"""Npcs in Motion: list NPC scripts that make an NPC unsafe to walk around.

Lua can't read mwscript source at runtime, so this reads every NPC script in
the load order and writes two lists to NpcsInMotion/scripts/npcsinmotion/data/:
- risky_scripts.lua: script id -> the risky commands it uses;
- safe_scripts.lua: script ids that were read and found harmless.
A script in neither list (from a mod not in this load order, or whose source
wasn't found) is "unrecognized"; the mod skips those NPCs unless the player
allows them in the settings.

Risky = a statement on the NPC itself (no "X->" prefix) that moves, turns,
animates or re-tasks it: SetPos, Position(Cell), MoveWorld, SetAngle, Rotate,
PlayGroup/LoopGroup, AI packages. Journal checks, ForceGreeting and
Disable/Enable are harmless for movement inside one cell, so they don't count.

    python tools/generator/interior_scripts.py --cfg "<profile>/openmw.cfg"
"""
from __future__ import annotations

import argparse
import re
import sys
from collections import Counter
from pathlib import Path

import loadorder
import luaout
import npcs

HERE = Path(__file__).resolve().parent
DATA = HERE.parent.parent / "NpcsInMotion" / "scripts" / "npcsinmotion" / "data"
OUT = DATA / "risky_scripts.lua"
OUT_SAFE = DATA / "safe_scripts.lua"

CMD = re.compile(
    r"^\s*(setpos|position|positioncell|moveworld|move|setangle|rotate|rotateworld|playgroup|loopgroup|"
    r"aitravel|aiwander|aifollow|aiescort|aiactivate|setatstart)\b", re.I)


def risky(src: str) -> list[str]:
    hits = set()
    for line in src.splitlines():
        m = CMD.match(line.split(";", 1)[0])
        if m:
            hits.add(m.group(1).lower())
    return sorted(hits)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cfg", required=True)
    args = ap.parse_args()
    lo = loadorder.load(Path(args.cfg))
    print(f"{len(lo.paths)} plugins from {lo.content_source}, {len(lo.missing)} missing")
    rec = npcs.load(lo.paths)
    used = Counter(n.script for n in rec.npcs.values() if n.script)
    found = {s for s in used if s in rec.scripts}
    hits = {s: risky(rec.scripts[s]) for s in found}
    bad = {s: h for s, h in hits.items() if h}
    safe = sorted(s for s, h in hits.items() if not h)
    # no local paths in the header: these files ship with the mod
    luaout.write(OUT, {s: ",".join(h) for s, h in sorted(bad.items())},
                 f"NPC scripts that move/turn/animate/re-task their NPC: {len(bad)} of {len(used)} in use.\n"
                 f"Built from a load order of {len(lo.paths)} plugins.")
    luaout.write(OUT_SAFE, {s: True for s in safe},
                 f"NPC scripts read and found harmless for walking: {len(safe)} of {len(used)} in use.\n"
                 f"Built from a load order of {len(lo.paths)} plugins.")
    print(f"{len(bad)} risky, {len(safe)} safe, {len(used) - len(found)} without source, of {len(used)} NPC scripts -> {DATA}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
