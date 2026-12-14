# Npcs in Motion

An OpenMW Lua mod. NPCs who stand on one spot all day get up and move around, indoors and out.

OpenMW 0.51 or newer · Lua only · no plugin · no new records

Morrowind's NPC mods already cover schedules, chores, sitting, gestures and ambient chatter. Npcs in Motion fills one remaining gap: the shopkeeper, guild member or townsperson who stands on the exact same spot for the whole game. It isn't an NPC overhaul. It runs alongside other NPC mods and steps aside whenever one of them takes over an NPC.

## Download

- [GitHub releases](https://github.com/MVXK21/npcs-in-motion/releases)
- [Nexus Mods](https://www.nexusmods.com/morrowind/mods/61259) (same files)

## What it does

**Indoors.** When you enter an interior, some of the NPCs who would otherwise stand still walk to the bar, a table, the hearth, a shelf or an altar, stay a while, then move on or return to their spot. Two NPCs never head for the same spot, nobody parks in front of a door, and merchants, publicans and trainers stay near their counter. When you leave, everyone is put back.

**Outdoors.** During the day, NPCs near you who normally stand still stroll around their spot. They never open doors, enter interiors or go into water, and they stay within a set distance of their spot. In the evening (20:00 by default) they walk back to their usual spot and stay there until morning. Going indoors for the night is left to a mod like Lua NPC Schedule.

**Left alone:** guards and NPCs at posts, slaves, followers, travel-service NPCs, NPCs whose own scripts move or animate them, NPCs who already wander, and any NPC another mod is busy with.

## Installation

- **Mod Organizer 2:** install the release zip as a mod and enable `NpcsInMotion.omwscripts` in the plugin list (shown as `NpcsInMotion.omwscripts.esp` with the OpenMW Player plugin).
- **Manual:** extract the zip to a folder, add it as a data directory in the OpenMW launcher, and enable `NpcsInMotion.omwscripts` under Content Files.

Load order doesn't matter.

## Settings

In a loaded game: **Options > Scripts > Npcs in Motion**. Indoor and outdoor modes on/off, walkers per area, stroll distance, strolling hours, the share of NPCs who walk, whether to allow NPCs with unrecognized scripts, and debug logging.

## Works well with

Developed and tested alongside (OpenMW) Daily Chores, Sit Down Please, (OpenMW) Lua NPC Schedule, OpenMW Dynamic Actors, NPC Personality - Dynamic gestures, Animated Morrowind, Innkeeper, (OpenMW) Night Patrol and Idle Talk, in a load order with Tamriel Rebuilt. None are required.

## For modders

- Global: `I.NpcsInMotion.isWalker(actor)`, `release(actor, reason)`, `exclude(actorOrRecordId)`, `include`, `isExcluded`, `status()`.
- Local, on a walking NPC: `I.NpcsInMotion.isBusy()`, `getState()`, `isOutdoor()`, `release(reason)`.
- Or send the event `NpcsInMotion_Release` to the actor.

Npcs in Motion checks `I.PiousNPCs.isBusy` (Daily Chores) and `I.NPCSchedule.isBusy` (Lua NPC Schedule) before using an NPC.

## Repository layout

- `NpcsInMotion/`: the mod.
- `tools/generator/`: the offline scanner that builds the script lists in `NpcsInMotion/scripts/npcsinmotion/data/` from a load order (`interior_scripts.py`).
- `docs/`: the design notes and the Nexus description.
- `tools/package.py`: builds the release zip.

An earlier schedule-mod plan (Living NPCs), now on hold, is kept on the [`living-npcs-archive`](https://github.com/MVXK21/npcs-in-motion/tree/living-npcs-archive) branch.

## Bug reports

Turn on Debug logging, reproduce the issue, and open an issue with the lines starting with `[NpcsInMotion]` from `openmw.log`.

## Credits and license

MIT, see [LICENSE](LICENSE). Third-party material keeps its own terms: see [CREDITS.md](CREDITS.md). The guard/post exemption patterns come from (OpenMW) Lua NPC Schedule by Foxunder, which builds on Go Home! by johnnyhostile. That list (`EXEMPT_ID` in `global.lua`) carries Foxunder's condition that it may not be used in mods or files that are sold; the rest of the code is plain MIT. Npcs in Motion itself is free and not monetized.
