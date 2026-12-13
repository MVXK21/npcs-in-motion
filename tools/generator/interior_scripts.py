"""Interior Wander: list NPC scripts that make an NPC unsafe to walk around.

Lua can't read mwscript source at runtime, so this reads every NPC script in
the load order and writes the risky ones to
InteriorWander/scripts/interiorwander/data/risky_scripts.lua.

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
OUT = HERE.parent.parent / "InteriorWander" / "scripts" / "interiorwander" / "data" / "risky_scripts.lua"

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
    bad = {s: risky(rec.scripts.get(s, "")) for s in used}
    bad = {s: h for s, h in bad.items() if h}
    luaout.write(OUT, {s: ",".join(h) for s, h in sorted(bad.items())},
                 f"NPC scripts that move/turn/animate/re-task their NPC: {len(bad)} of {len(used)} in use.\n"
                 f"Built from {len(lo.paths)} plugins ({lo.cfg}).")
    print(f"{len(bad)} risky of {len(used)} NPC scripts -> {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
