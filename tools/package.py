"""Build the release zip for Npcs in Motion.

Usage: python tools/package.py
Writes release/Npcs in Motion <version>.zip, with the mod files at the zip's root
(so Mod Organizer 2 installs it without asking). The version is read from global.lua.
"""
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MOD = ROOT / 'NpcsInMotion'


def version():
    src = (MOD / 'scripts' / 'npcsinmotion' / 'global.lua').read_text(encoding='utf-8')
    return re.search(r"local VERSION = '([^']+)'", src).group(1)


def main():
    files = [(MOD / 'NpcsInMotion.omwscripts', 'NpcsInMotion.omwscripts')]
    for sub in ('scripts', 'l10n'):
        for p in sorted((MOD / sub).rglob('*')):
            if p.is_file():
                files.append((p, p.relative_to(MOD).as_posix()))
    for name in ('README.md', 'LICENSE', 'CREDITS.md'):
        files.append((ROOT / name, name))

    out = ROOT / 'release' / f'Npcs in Motion {version()}.zip'
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for src, arc in files:
            z.write(src, arc)
    print(out)
    for _, arc in files:
        print('  ' + arc)


if __name__ == '__main__':
    main()
