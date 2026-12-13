"""NPC records, classes, factions, scripts and dialogue: what the classifier needs.

One pass over the load order, merging records the way the engine does
(later files replace earlier records with the same id; DELE removes them).
"""
from __future__ import annotations

import re
import struct
from dataclasses import dataclass, field
from pathlib import Path

import esm

# AIDT service flags (ESM3)
SERVICE_BITS = {
    "Weapon": 0x00001, "Armor": 0x00002, "Clothing": 0x00004, "Books": 0x00008,
    "Ingredients": 0x00010, "Picks": 0x00020, "Probes": 0x00040, "Lights": 0x00080,
    "Apparatus": 0x00100, "RepairItems": 0x00200, "Misc": 0x00400, "Spells": 0x00800,
    "MagicItems": 0x01000, "Potions": 0x02000, "Training": 0x04000, "Spellmaking": 0x08000,
    "Enchanting": 0x10000, "Repair": 0x20000,
}
BARTER_MASK = 0x3FFF & ~0x0800          # item trading (everything up to Potions except Spells)

FLAG_FEMALE, FLAG_ESSENTIAL, FLAG_RESPAWN, FLAG_AUTOCALC = 0x01, 0x02, 0x04, 0x10

DIAL_TOPIC, DIAL_VOICE, DIAL_GREETING, DIAL_PERSUASION, DIAL_JOURNAL = 0, 1, 2, 3, 4


@dataclass
class Npc:
    id: str
    name: str = ""
    race: str = ""
    cls: str = ""
    faction: str = ""
    rank: int = 0
    level: int = 1
    flags: int = 0
    services: int = 0
    script: str = ""
    travel: bool = False
    wander_dist: int | None = None     # AI_W distance (None = no wander package)
    source: str = ""                   # plugin that last defined the record

    @property
    def female(self) -> bool:
        return bool(self.flags & FLAG_FEMALE)

    @property
    def essential(self) -> bool:
        return bool(self.flags & FLAG_ESSENTIAL)

    @property
    def barter(self) -> bool:
        return bool(self.services & BARTER_MASK)

    def service_names(self) -> list[str]:
        return [n for n, b in SERVICE_BITS.items() if self.services & b]


@dataclass
class Info:
    dial: str
    dial_type: int
    actor: str            # ONAM, lowercase ("" = any actor)
    journal_cond: bool    # an SCVR condition of type '4' (journal)
    result: str           # BNAM result script


@dataclass
class Records:
    npcs: dict[str, Npc] = field(default_factory=dict)
    classes: dict[str, str] = field(default_factory=dict)     # id -> display name
    factions: dict[str, str] = field(default_factory=dict)
    scripts: dict[str, str] = field(default_factory=dict)     # id -> source text
    infos: dict[tuple[str, str], Info] = field(default_factory=dict)  # (dial id, info id)


def _parse_npc(rec: esm.Record, source: str) -> Npc | None:
    n = rec.first("NAME")
    if not n:
        return None
    npc = Npc(esm.cstr(n).lower(), source=source)
    for name, d in rec.subs:
        if name == "FNAM":
            npc.name = esm.cstr(d)
        elif name == "RNAM":
            npc.race = esm.cstr(d).lower()
        elif name == "CNAM":
            npc.cls = esm.cstr(d).lower()
        elif name == "ANAM":
            npc.faction = esm.cstr(d).lower()
        elif name == "SCRI":
            npc.script = esm.cstr(d).lower()
        elif name == "FLAG" and len(d) >= 4:
            npc.flags = struct.unpack_from("<I", d)[0]
        elif name == "NPDT":
            if len(d) == 52:
                npc.level = struct.unpack_from("<h", d)[0]
                npc.rank = d[46]
            elif len(d) >= 12:
                npc.level = struct.unpack_from("<h", d)[0]
                npc.rank = d[4]
        elif name == "AIDT" and len(d) >= 12:
            npc.services = struct.unpack_from("<I", d, 8)[0]
        elif name == "AI_W" and len(d) >= 2:
            npc.wander_dist = struct.unpack_from("<h", d)[0]
        elif name == "DODT":
            npc.travel = True
    return npc


def load(paths: list[Path], log=print) -> Records:
    r = Records()
    wanted = {"NPC_", "CLAS", "FACT", "SCPT", "DIAL", "INFO"}
    for path in paths:
        dial, dial_type = "", -1
        for rec in esm.iter_records(path, wanted):
            deleted = rec.first("DELE") is not None
            t = rec.type
            if t == "NPC_":
                npc = _parse_npc(rec, path.name)
                if npc:
                    if deleted:
                        r.npcs.pop(npc.id, None)
                    else:
                        r.npcs[npc.id] = npc
            elif t in ("CLAS", "FACT"):
                n, f = rec.first("NAME"), rec.first("FNAM")
                if n:
                    (r.classes if t == "CLAS" else r.factions)[esm.cstr(n).lower()] = esm.cstr(f) if f else ""
            elif t == "SCPT":
                hd, tx = rec.first("SCHD"), rec.first("SCTX")
                if hd:
                    sid = esm.cstr(hd[:32]).lower()
                    if deleted:
                        r.scripts.pop(sid, None)
                    else:
                        r.scripts[sid] = tx.decode(esm.ENCODING, "replace") if tx else ""
            elif t == "DIAL":
                n, data = rec.first("NAME"), rec.first("DATA")
                dial = esm.cstr(n).lower() if n else ""
                dial_type = data[0] if data else -1
            elif t == "INFO":
                iid = rec.first("INAM")
                if not iid or not dial:
                    continue
                key = (dial, esm.cstr(iid))
                if deleted:
                    r.infos.pop(key, None)
                    continue
                onam, bnam = rec.first("ONAM"), rec.first("BNAM")
                journal = any(n == "SCVR" and len(d) >= 2 and d[1:2] == b"4" for n, d in rec.subs)
                r.infos[key] = Info(dial, dial_type, esm.cstr(onam).lower() if onam else "", journal,
                                    bnam.decode(esm.ENCODING, "replace") if bnam else "")
    log(f"  records: {len(r.npcs)} NPCs, {len(r.classes)} classes, {len(r.factions)} factions, "
        f"{len(r.scripts)} scripts, {len(r.infos)} dialogue infos")
    return r


# ---------------------------------------------------------------- analysis helpers

_JOURNAL_CALL = re.compile(r"\b(journal|setjournalindex)\b", re.I)
# "Some NPC"->Command or SomeNPC->Command in scripts and result scripts
_ACTOR_REF = re.compile(r'(?:"([^"\r\n]+)"|\b([\w\']+))\s*->', re.I)
# Commands in an NPC's own script that move it, take it over, or tie it to quests
_RISKY_SELF = re.compile(
    r"\b(positioncell|position|setpos|moveworld|move|aitravel|aifollow|aiescort|aiwander|aiactivate|"
    r"startcombat|journal|setjournalindex|getjournalindex|disable|enable|forcegreeting)\b", re.I)


def quest_dialogue_actors(r: Records) -> tuple[dict[str, int], dict[str, int]]:
    """NPC-specific topic/greeting infos tied to the journal, per NPC id.

    Returns (writers, readers):
    - writers: infos whose result script writes the journal. The NPC moves a quest
      forward: a quest giver or participant. Excluded.
    - readers: infos that only have a journal condition. The NPC merely reacts to
      quest progress (flavor lines, mod greetings). Not excluded; tagged.
    Measured on Morrowind Modernized (2026-11-30): 4,304 writers, 1,583 reader-only."""
    writers: dict[str, int] = {}
    readers: dict[str, int] = {}
    for info in r.infos.values():
        if not info.actor or info.dial_type not in (DIAL_TOPIC, DIAL_GREETING):
            continue
        if _JOURNAL_CALL.search(info.result):
            writers[info.actor] = writers.get(info.actor, 0) + 1
        elif info.journal_cond:
            readers[info.actor] = readers.get(info.actor, 0) + 1
    return writers, readers


def script_referenced_actors(r: Records) -> dict[str, set[str]]:
    """Actor id -> scripts or dialogue results that command it by name (X->...)."""
    out: dict[str, set[str]] = {}

    def scan(text: str, where: str):
        for quoted, bare in _ACTOR_REF.findall(text):
            name = (quoted or bare).strip().lower()
            if name and name not in ("player", "self"):
                out.setdefault(name, set()).add(where)

    for sid, src in r.scripts.items():
        scan(src, "script:" + sid)
    for (dial, iid), info in r.infos.items():
        if info.result:
            scan(info.result, "dialogue:" + dial)
    return out


def risky_script(src: str) -> list[str]:
    """Commands in an NPC's own script that make scheduling it unsafe."""
    # strip comments
    code = "\n".join(l.split(";", 1)[0] for l in src.splitlines())
    return sorted({m.lower() for m in _RISKY_SELF.findall(code)})
