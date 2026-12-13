"""Living NPCs generator: read the load order, write the census and report.

    py -3.15 tools/generator/build.py --cfg "<profile>/openmw.cfg"

The cfg path can also be stored in tools/generator/paths.local.json as
{"openmw_cfg": "..."} (ignored by git).
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from dataclasses import asdict
from pathlib import Path

import census
import extract
import loadorder
import luaout
import npcs

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
GENERATED = ROOT / "LivingNPCs" / "scripts" / "livingnpcs" / "generated"
DEFAULT_FOCUS = ["Balmora", "Old Ebonheart"]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cfg", help="openmw.cfg of the profile to read")
    ap.add_argument("--out", default=str(ROOT / "output"), help="report folder")
    ap.add_argument("--focus", nargs="*", default=DEFAULT_FOCUS, help="settlements to list in full")
    args = ap.parse_args()

    cfg = args.cfg
    if not cfg:
        local = HERE / "paths.local.json"
        if local.is_file():
            cfg = json.loads(local.read_text(encoding="utf-8")).get("openmw_cfg")
    if not cfg:
        ap.error("no --cfg given and no paths.local.json")
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    timings = {}
    t0 = time.perf_counter()
    lo = loadorder.load(Path(cfg))
    print(f"load order: {len(lo.content)} plugins from {lo.content_source}, "
          f"{len(lo.paths)} found, {len(lo.missing)} missing")
    for m in lo.missing[:20]:
        print("  missing:", m)
    timings["load order"] = time.perf_counter() - t0

    t = time.perf_counter()
    world = extract.load_world(lo.paths, with_land=False, log=lambda *_: None)
    timings["world (cells, refs, scripts)"] = time.perf_counter() - t
    print(f"world: {len(world.cells)} cells")

    t = time.perf_counter()
    ext = extract.extract(world)
    timings["towns and doors (NGLA extract)"] = time.perf_counter() - t
    print(f"locations: {len(ext['locations'])}")

    t = time.perf_counter()
    rec = npcs.load(lo.paths)
    timings["NPC, class, script, dialogue records"] = time.perf_counter() - t

    t = time.perf_counter()
    entries = census.build(world, ext, rec)
    timings["census + classification"] = time.perf_counter() - t
    timings["total"] = time.perf_counter() - t0

    report = [
        f"cfg: {lo.cfg}",
        f"content: {len(lo.content)} plugins from {lo.content_source}; {len(lo.missing)} missing",
        "",
        "== timings (seconds) ==",
        *(f"{v:8.1f}  {k}" for k, v in timings.items()),
        "",
        *census.summarize(entries, rec, args.focus),
    ]
    if lo.missing:
        report += ["", "== missing content files ==", *lo.missing]
    (out / "report.txt").write_text("\n".join(report), encoding="utf-8")
    (out / "census.json").write_text(json.dumps([asdict(e) for e in entries], indent=0), encoding="utf-8")

    # Spike S2 test set: scheduled residents of Balmora, one per interior.
    picks, seen = [], set()
    for e in sorted(entries, key=lambda e: (e.cell, e.id)):
        if e.role == "resident" and (e.settlement or "").lower() == "balmora" and e.cell not in seen:
            seen.add(e.cell)
            picks.append({"file": e.file, "index": e.index, "id": e.id, "cell": e.cell,
                          "pos": list(e.pos), "rotZ": e.rot_z, "name": rec.npcs[e.id].name})
        if len(picks) >= 8:
            break
    luaout.write(GENERATED / "spike_s2.lua", picks,
                 "Spike S2: NPCs in Balmora interiors, for the placement test (luag: I.LivingNPCs.spike...)")
    print(f"wrote {out / 'report.txt'} and census.json in {timings['total']:.1f} s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
