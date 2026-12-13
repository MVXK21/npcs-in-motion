"""Find the load order: data directories and content files.

Adapted from NGLA's generator (read_cfg, resolve) and Living Morrowind's MO2
fallback (tools/build_landmass_map.py: mo2_load_order).

MO2's OpenMW Player plugin rewrites the profile's openmw.cfg on every refresh and
sometimes saves it with no content= lines. When that happens, the plugin order
comes from the profile's loadorder.txt (filtered by plugins.txt '*' marks).
"""
from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path

CONTENT_EXT = {".esm", ".esp", ".omwaddon", ".omwgame"}


@dataclass
class LoadOrder:
    cfg: Path
    data_dirs: list[Path]
    content: list[str]                 # plugin names in load order (no .omwscripts)
    content_source: str                # "openmw.cfg" or "loadorder.txt"
    paths: list[Path] = field(default_factory=list)
    missing: list[str] = field(default_factory=list)


def _unquote(v: str) -> str:
    v = v.strip()
    if v.startswith('"') and v.endswith('"'):
        v = v[1:-1].replace("&&", "&").replace('&"', '"')
    return v


def read_cfg(cfg: Path) -> tuple[list[Path], list[str]]:
    """data= directories (with ?userdata? resolved) and content= plugins, in order."""
    dirs, content = [], []
    userdata = cfg.parent
    for line in cfg.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line.startswith("data=") or line.startswith("data-local="):
            v = _unquote(line.split("=", 1)[1])
            if v.startswith("?userdata?"):
                v = str(userdata) + "/" + v[len("?userdata?"):]
            elif v.startswith("?"):
                continue
            dirs.append(Path(v))
        elif line.startswith("content="):
            name = line.split("=", 1)[1].strip()
            if Path(name).suffix.lower() in CONTENT_EXT:
                content.append(name)
    return dirs, content


def mo2_load_order(cfg: Path) -> list[str]:
    """Plugin order from the MO2 profile folder next to openmw.cfg."""
    folder = cfg.parent
    order_path = folder / "loadorder.txt"
    if not order_path.is_file():
        return []

    def lines(path: Path) -> list[str]:
        try:
            text = path.read_text(encoding="utf-8-sig", errors="replace")
        except OSError:
            return []
        return [l.strip() for l in text.splitlines() if l.strip() and not l.lstrip().startswith("#")]

    order = lines(order_path)
    enabled = {l[1:].strip().lower() for l in lines(folder / "plugins.txt") if l.startswith("*")}
    if enabled:
        order = [p for p in order if p.lower() in enabled]
    # MO2 lists .omwscripts as "<name>.omwscripts.esp"; those carry no records we need.
    return [p for p in order if not p.lower().endswith(".omwscripts.esp")
            and Path(p).suffix.lower() in CONTENT_EXT]


def resolve(names: list[str], dirs: list[Path]) -> tuple[list[Path], list[str]]:
    """Find each content file; like the engine, later data dirs win."""
    index: dict[str, Path] = {}
    for d in dirs:
        try:
            for e in d.iterdir():
                if e.is_file():
                    index[e.name.lower()] = e
        except OSError:
            continue
    found, missing = [], []
    for n in names:
        p = index.get(n.lower())
        if p is None:
            missing.append(n)
        else:
            found.append(p)
    return found, missing


def load(cfg: Path) -> LoadOrder:
    dirs, content = read_cfg(cfg)
    source = "openmw.cfg"
    if not content:
        content = mo2_load_order(cfg)
        source = "loadorder.txt"
    lo = LoadOrder(cfg, dirs, content, source)
    lo.paths, lo.missing = resolve(content, dirs)
    return lo
