# M0 status

*Started 2026-11-30.*

## Done
- **Repo:** git repo in this folder (identity MVXK21, nothing committed yet). Layout: `LivingNPCs/` is the mod, `tools/generator/` the generator, `docs/`, `output/` (git-ignored reports).
- **Generator fork:** `esm.py`, `extract.py` and `gates.py` are copied unchanged from NGLA. New modules:
  - `loadorder.py`: openmw.cfg + Living Morrowind's MO2 fallback.
  - `npcs.py`: NPC_, CLAS, FACT, SCPT, DIAL and INFO records.
  - `census.py`: census + first-pass classification.
  - `luaout.py`: Lua data writer.
  - `build.py`: the command line.
- **Mod skeleton:** `LivingNPCs.omwscripts`, a global script with the `I.LivingNPCs` interface, a player script, and logging (`[LivingNPCs]` lines in openmw.log).

## Spike results

### S6 – data-pack fit: answered
- The full *Morrowind Modernized* load order (1,424 plugins, 0 missing, 41,661 cells) runs in **28 s**:
  - 21 s reading the world
  - 4 s reading records
  - 2 s census
- 21,223 NPC records; **25,906 placed NPCs**; 156 settlements.
- Data-pack size for Lua is checked once the full census is written as Lua (M1).

### S5 – quest-giver detection: first pass
| Rule | Count |
|---|---|
| NPC-specific topic/greeting infos whose result script **writes** the journal ("quest dialogue": excluded) | 4,304 NPC ids |
| Infos that only have a journal **condition** ("quest-aware": tagged, not excluded) | 1,583 NPC ids |

The condition-only infos are mostly reactive flavor: TR, PC, follower mods (Sabrina, Dras, Ineone) and greeting mods. Treating them as quest givers excluded ~500 extra NPCs.

**Result:** 11,329 NPCs live in settlements, and **4,629 (41%) of them get a schedule**: 2,848 residents, 1,029 shopkeepers, 752 street NPCs.

In-town NPCs excluded by **only one** rule:

| Rule | NPCs |
|---|---|
| guard/post | 1,354 (real guards and ordinators across TR/PC/SHotN; slaves) |
| quest dialogue | 942 |
| own script | 825 (TR/PC slave and guard scripts, couriers, and Animated Morrowind's `am_*` day/night scripts; these NPCs already have their own routines) |
| commanded by other scripts | 457 |
| travel service | 123 |

To review in M1:
- Whether "commanded by scripts" is too broad.
- Lua NPC Schedule's hand lists: SCRIPT_WHITELIST, EXEMPT_IDS, QUEST_EXCEPTIONS.
- Releasing quest NPCs once their quests finish (later milestone).

### S2 – placement: test ready, needs an in-game run
Test set: `generated/spike_s2.lua`, 8 Balmora residents, one per house. In game: console → `luag` → `I.LivingNPCs.spike.help()`.

Steps:
1. Load a save on a Balmora street (not inside any house). Run `I.LivingNPCs.spike.list()`. Are the handles valid before their houses ever load?
2. `I.LivingNPCs.spike.summon(1)`. Does the NPC appear next to you? If the handle was invalid, it loads the cell first and prints how many ms that took.
3. Save, quit to the main menu, load that save. Run `I.LivingNPCs.spike.status()`. Is the NPC still beside you?
4. Walk into NPC 1's house. They should be absent.
5. `I.LivingNPCs.spike.home(1)` sends them back. Optionally try `I.LivingNPCs.spike.load(3)` for another timing.

### S3 – NPC Personality: needs moving NPCs (first M1 build)
### S4 – town streets: road export not written yet (rest of M0)

## Still to do in M0
- Road export limited to town bounds + debug map (S4).
- Dev profile + migration from Lua NPC Schedule (needs the user; see steps given in chat).
- The generator currently runs with NGLA's venv Python. Give this project its own venv (`numpy`, `pillow`).
