"""NPC census and first-pass classification.

Every NPC placed in the merged world gets one entry: where it stands, which
settlement it belongs to, and either a schedule role or the reasons it is left
alone. The rules here are the M0 baseline and get refined in M1 (Lua NPC
Schedule's hand lists, patch files).
"""
from __future__ import annotations

import re
from collections import defaultdict
from dataclasses import dataclass, field

import extract
import npcs as npclib

# Record-id / class patterns for guards and other NPCs that must keep their posts.
# From Lua NPC Schedule's EXEMPT_PATTERNS / EXEMPT_CLASSES (data originally from Go Home!).
EXEMPT_ID_PATTERNS = re.compile(
    r"guard|ordinator|archer|dreamer_|firemoth_|slave|armiger|imperial templar|sharpshooter|"
    r"watchman|red_watch|detd_|roht_", re.I)
EXEMPT_CLASSES = {"guard", "slave"}
EXEMPT_CLASS_PATTERN = re.compile(r"guard|ordinator|slave", re.I)


@dataclass
class Entry:
    file: str              # content file that owns the reference (for core.getFormId)
    index: int             # reference index inside that file
    id: str                # NPC record id
    cell: str              # interior name, or "" for exteriors
    grid: tuple[int, int] | None
    pos: tuple[float, float, float]
    rot_z: float
    settlement: str | None
    role: str | None = None                       # shopkeeper | resident | street
    reasons: list[str] = field(default_factory=list)  # why it is excluded (empty = scheduled)
    tags: list[str] = field(default_factory=list)     # notes that don't exclude (quest-aware lines)


def _settlements(ext: dict) -> tuple[dict[str, str], set[str]]:
    """Interior cell (lowercase) -> settlement name, and the set of settlement
    names (lowercase) that count as towns."""
    by_cell: dict[str, str] = {}
    towns: set[str] = set()
    for loc in ext["locations"]:
        if not loc.town_interior:
            continue
        town = extract.prefix(loc.name)
        towns.add(town.lower())
        for c in loc.cells:
            by_cell.setdefault(c.lower(), town)
    return by_cell, towns


def build(world: extract.World, ext: dict, rec: npclib.Records, log=print) -> list[Entry]:
    interior_town, towns = _settlements(ext)
    town_names = {t.lower(): t for t in interior_town.values()}
    quest_actors, quest_readers = npclib.quest_dialogue_actors(rec)
    referenced = npclib.script_referenced_actors(rec)
    risky_cache: dict[str, list[str]] = {}

    entries: list[Entry] = []
    for key, cell in world.cells.items():
        refs = world.refs.get(key, {})
        is_int = key[0] == "int"
        for (owner, idx), ref in refs.items():
            npc = rec.npcs.get(ref.id)
            if npc is None or owner < 0:
                continue
            if is_int:
                settlement = interior_town.get(key[1])
            else:
                p = extract.prefix(cell.name).lower() if cell.name else ""
                settlement = town_names.get(p) if p in towns else None
            e = Entry(world.files[owner], idx, npc.id, cell.name if is_int else "",
                      None if is_int else (key[1], key[2]),
                      tuple(round(v, 1) for v in ref.pos), round(ref.rot[2], 4), settlement)

            r = e.reasons
            if is_int and extract.is_dev_cell(cell.name):
                r.append("dev/test cell")
            if npc.essential:
                r.append("essential")
            if EXEMPT_ID_PATTERNS.search(npc.id):
                r.append("guard/post (id)")
            elif npc.cls in EXEMPT_CLASSES or EXEMPT_CLASS_PATTERN.search(npc.cls):
                r.append("guard/post (class)")
            if npc.travel:
                r.append("travel service")
            if npc.id in quest_actors:
                r.append(f"quest dialogue ({quest_actors[npc.id]})")
            elif npc.id in quest_readers:
                e.tags.append(f"quest-aware lines ({quest_readers[npc.id]})")
            if npc.id in referenced:
                r.append(f"commanded by scripts ({len(referenced[npc.id])})")
            if npc.script:
                if npc.script not in risky_cache:
                    risky_cache[npc.script] = npclib.risky_script(rec.scripts.get(npc.script, ""))
                risky = risky_cache[npc.script]
                if risky:
                    r.append(f"own script: {npc.script} ({', '.join(risky[:4])})")
            if settlement is None:
                r.append("outside settlements")

            if not r:
                if not is_int:
                    e.role = "street"
                elif npc.barter or npc.services & ~npclib.BARTER_MASK:
                    e.role = "shopkeeper"
                else:
                    e.role = "resident"
            entries.append(e)
    log(f"  census: {len(entries)} placed NPCs, {sum(1 for e in entries if e.role)} scheduled")
    return entries


def summarize(entries: list[Entry], rec: npclib.Records, focus: list[str]) -> list[str]:
    """Report lines: totals, reasons, roles, settlements, and every NPC in the focus towns."""
    lines = []
    sched = [e for e in entries if e.role]
    lines.append(f"placed NPCs: {len(entries)}")
    lines.append(f"scheduled:   {len(sched)}  ({100 * len(sched) / max(1, len(entries)):.0f}%)")
    roles = defaultdict(int)
    for e in sched:
        roles[e.role] += 1
    lines.append("roles: " + ", ".join(f"{k} {v}" for k, v in sorted(roles.items())))

    reason_count = defaultdict(int)
    for e in entries:
        for r in e.reasons:
            reason_count[re.sub(r"\s*\(.*|:.*", "", r)] += 1
    lines.append("")
    lines.append("== exclusion reasons (an NPC can have several) ==")
    for k, v in sorted(reason_count.items(), key=lambda kv: -kv[1]):
        lines.append(f"{v:7}  {k}")

    in_town = [e for e in entries if e.settlement]
    only = defaultdict(int)
    for e in in_town:
        if len(e.reasons) == 1:
            only[re.sub(r"\s*\(.*|:.*", "", e.reasons[0])] += 1
    lines.append("")
    lines.append("== in-town NPCs excluded by exactly one reason (what each rule alone costs) ==")
    for k, v in sorted(only.items(), key=lambda kv: -kv[1]):
        lines.append(f"{v:7}  {k}")

    per_town = defaultdict(lambda: [0, 0])
    for e in in_town:
        per_town[e.settlement][0] += 1
        if e.role:
            per_town[e.settlement][1] += 1
    lines.append("")
    lines.append(f"== settlements: {len(per_town)} (top 40 by NPC count: placed / scheduled) ==")
    for t, (n, s) in sorted(per_town.items(), key=lambda kv: -kv[1][0])[:40]:
        lines.append(f"{n:5} / {s:<5} {t}")

    for town in focus:
        lines.append("")
        lines.append(f"== {town}: every NPC ==")
        rows = sorted((e for e in entries if (e.settlement or "").lower() == town.lower()),
                      key=lambda e: (e.cell, e.id))
        for e in rows:
            npc = rec.npcs[e.id]
            where = e.cell or f"exterior {e.grid}"
            what = e.role or "EXCLUDED: " + "; ".join(e.reasons)
            if e.tags:
                what += "  [" + "; ".join(e.tags) + "]"
            lines.append(f"  {npc.name or e.id:28.28} {rec.classes.get(npc.cls, npc.cls):16.16} "
                         f"{where:40.40} {what}")
    return lines
