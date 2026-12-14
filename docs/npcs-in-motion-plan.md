# Npcs in Motion: plan

*Written 2026-12-13. Replaces the Living NPCs schedule plan, now on hold (its docs and code are on the `living-npcs-archive` branch).*
*Renamed 2026-12-13 from "Interior Wander" to "Npcs in Motion", its Nexus name, once outdoor wandering was added. Events are now `NIM_*`, the interface is `I.NpcsInMotion`, and scripts are in `scripts/npcsinmotion/`.*
*Target: OpenMW 0.51, `D:\Modlists\Morrowind Modernized` (profile "Morrowind Modernized", 2,030 mods).*

## 1. Goal
When the player is in an interior, NPCs who would otherwise stand on one spot all day move around the cell with purpose:
- They walk to the bar, a table, the hearth, shelves and displays, the altar, another NPC.
- They stay there a while, then move on or go back to their own spot.

Nothing runs in cells the player isn't in. NPCs never leave their cell.

## 2. What this modlist already does indoors

| Mod | What it does indoors | Relationship to us |
|---|---|---|
| **Sit Down Please** 3.5.1 | NPCs walk to **nearby** chairs, stools and benches and sit. Occasionally they stand or change seats. Sleep in beds at night (with light dousing). Lectern presenters and audiences. Service-NPC business hours. Limited to verified cells by default ("Safety Gate") and to a local search radius. | **Complement.** We never sit anyone. Our walking brings NPCs near new furniture, and SDP takes it from there. Must not fight over the same NPC. |
| **Daily Chores** 2.12.3 | Per-cell chance rolls. Up to N NPCs per job walk to a nearby target and do a timed chore animation: sweeping, scrubbing, counter leaning/wiping, reading, praying, lute, smithing, alchemy, coin tricks and more. Then they return to their origin. | **Complement.** Exposes `I.PiousNPCs` (`isBusy`, `yield`, `handOver`). Only takes NPCs whose AI stack is a single Wander, so it skips NPCs that are walking for us. |
| **Lua NPC Schedule** | Outdoor NPCs go home or shelter at night and visit shops and temples by day. Inside, they wander near the door. | Exposes `I.NPCSchedule.isBusy`. We leave its NPCs alone while it's busy with them. |
| **Animated Morrowind** (+ patches) | Scripted NPCs with fixed animations and positions (`am_*` scripts) | Excluded: these have their own routines. |
| **OpenMW Dynamic Actors** | No pause during dialogue; NPC faces you and plays idles | We stop any walker the player talks to. |
| **NPC Personality** | Gestures, gaze, turning | To test: it may turn NPCs mid-walk. |
| Idle Talk, Condensed Unique NPC Greetings | Voice lines | No overlap |

**The gap:** NPCs moving around the *whole room*. Both SDP and Daily Chores work within a short radius of where the NPC already stands, and only when there's a chair or chore target there. An NPC standing in a corner with no furniture nearby still never moves.

## 3. Design

### Components (all runtime Lua, no generator, no plugin)
1. **Cell scan** (global, on entering an interior). Uses `cell:getAll` for statics, activators, containers and NPCs, because `nearby` doesn't list statics.
   - Builds **points of interest** from record ids and models: bar counters, tables, hearths and braziers, bookshelves, shelves and displays, kegs, altars and shrines, plus the other NPCs.
   - For each one, a standing spot on the navmesh in front of it, facing it.
   - Cached per cell for the session.
2. **Director** (global).
   - Picks which NPCs may move and how many at once (default about 1 in 3, at most 4–6 per cell), staggered.
   - Reserves standing spots so two NPCs don't head for the same one.
   - When the player leaves the cell, walkers go back to their **original spot** (`startingPosition` / `startingRotation`). No save state, and quests always find NPCs where they expect.
3. **Walker** (local script on chosen NPCs). A small state machine:
   - `idle` → pick a spot → `walking` (Travel + navmesh path) → `visiting` (face the point, short Wander with distance 0, 20–90 s) → repeat or return home.
   - Stuck recovery, adapted from Lua NPC Schedule: re-path, then pick another spot, then go home.
   - Restores the NPC's original Wander package.
4. **Eligibility.** Leave alone:
   - guards and ordinators, slaves, followers, NPCs in combat, dead or knocked-down NPCs;
   - NPCs with a non-Wander AI package;
   - NPCs busy with Daily Chores (`I.PiousNPCs.isBusy`, or the `dt_worker` script attached), Lua NPC Schedule (`I.NPCSchedule.isBusy`) or SDP (seated, sleeping, or moving under SDP's AI);
   - Animated Morrowind and other scripted NPCs, using Lua NPC Schedule's script whitelist;
   - NPCs on the user blocklist.

   **Service NPCs** (traders, publicans, trainers) only visit spots within a small radius of their post, so the player can always find them.
5. **Cooperation.**
   - While *visiting*, a walker holds a plain Wander, so Daily Chores and SDP can claim it there. If one of them takes the NPC, the walker steps aside and resumes later.
   - Exposes `I.NpcsInMotion` (`isBusy`, `pause`, `resume`) so others can do the same.
6. **Dialogue hold.** If the player talks to a walker, it stops and faces them. It resumes after the conversation.
7. **Settings:** enable; max walkers per cell; share of NPCs that move; visit time min/max; service-NPC radius; cell and NPC blocklists; debug log and overlay.

### Out of scope for v1
- Crossing load doors (e.g. a tavern's upstairs cell).
- Sitting and sleeping (SDP does these).
- Chore animations (Daily Chores does these).
- Exteriors.

## 4. What we reuse
- **Lua NPC Schedule** (Foxunder): only its guard/post exemption words (`EXEMPT_ID`), with credit. Walking, stuck handling, wander save/restore and dialogue handling were written for this mod. Npcs in Motion is free and never monetized. Its Nexus permissions allow use with credit, forbid use in mods that are sold, and ask to be consulted before its files are modified with generative AI or forked. See `CREDITS.md`.
- **This repo:** `log.lua`, the M0 skeleton and engine notes. The schedule generator stays parked.

## 5. Milestones (≈3–4 weeks part-time)

**P0 – Prototype (≈1 week).** One cell: Balmora, Eight Plates.
- Hard-coded points of interest, 2 walkers, walk/visit/return, dialogue hold.
- Checks: NPC Personality interference; whether SDP and Daily Chores keep their hands off walking NPCs; whether walkers return home when the player leaves.

**P1 – Real system (≈1–2 weeks).**
- Cell scan and point-of-interest catalog, director limits and reservations, eligibility, service-NPC radius.
- Cooperation with Daily Chores, SDP and Lua NPC Schedule. Stuck recovery. Settings page.

**P2 – Coverage and polish (≈1 week).**
- Test across tavern, shop, guild, temple, house and TR/PC/SHotN interiors.
- Tune the point-of-interest patterns for TR/OAAB furniture. Performance check in big interiors (Vivec cantons, guildhalls). Readme, credits.

## P0 status (2026-12-13)
Testing moved to Old Ebonheart (the user's current location). The prototype runs in **any** interior, so no cell is hard-coded.

Code is in `NpcsInMotion/`, linked into MO2 as `mods/Npcs in Motion (dev)` (a directory junction):
- `global.lua`: scan, recruit, reservations, facing, send-home.
- `walker.lua`: waiting/walking/visiting/homing/talking/yielded states, stuck repath, yields to Daily Chores, Lua NPC Schedule and foreign AI packages.
- `player.lua`: cell enter/leave, dialogue start/end, console output.
- `poi.lua`: point-of-interest patterns.

Console (`luag`): `I.NpcsInMotion.status()`, `I.NpcsInMotion.setMax(n)`, `I.NpcsInMotion.rescan()`. Log lines in openmw.log start with `[NpcsInMotion]`.

Not yet: settings page, SDP-specific busy detection (relies on AI-stack checks).

### Test 1 (2026-12-13, Old Ebonheart): nobody was recruited
Every cell logged "eligible: 0": Guild of Mages (+ basement), Salty Futtocks, Guild of Fighters, East Empire Company (+ offices).
- **Cause:** "skip every NPC with an mwscript". Tamriel Rebuilt puts a dialogue-filter script (`T_ScNpc_Mw_Map3`, `…Nolore`) on nearly every NPC. The NPCs seen moving were from other mods or their own wander.
- **Fix (0.1.1):** `tools/generator/interior_scripts.py` reads every NPC script in the load order. It lists only those that move, turn, animate or re-task the NPC itself (SetPos/Position/MoveWorld/SetAngle/Rotate/PlayGroup/LoopGroup/AI packages, not `X->` lines): 733 of 3,907. The list goes to `data/risky_scripts.lua`; all other scripts are allowed. Of the 46 NPCs skipped in test 1, 44 are now eligible.
- **Other changes:** refusals are replaced from a bench of eligible NPCs. Defaults raised to share 0.6, max 8 walkers per cell.
### Test 2 (2026-12-13, 0.1.1): working
The user saw many NPCs wandering. Log over ~17 min, 10 Old Ebonheart interiors:
- No errors.
- Eligible NPCs per cell, e.g.: EEC Offices 9/10, Fighters Guild 9/9, Moth and Tiger 7/7, Mages Guild 4/4. The guard posts had 0, as intended.
- 21 trips started (bar 7, table 9, shelf 4, hearth 1) and 17 visits reached.
- 1 stuck trip (to `furn_com_rm_bar_01`, Moth and Tiger). The stuck ladder sent the NPC home.
- Every walker was sent home when the player left a cell.

Fixed in 0.1.2:
- **Daily Chores claims NPCs right after cell entry** (13 yields). Those walkers kept their slot while yielded, so fewer NPCs walked. Now a walker taken over *at its own spot* gives the slot back, and the director picks the next NPC.
- **`AvoidDoor`** (the engine stepping an NPC out of a doorway) was treated as a takeover. It's now ignored as transient while walking, homing or visiting.

- **Rerun the list** when the load order changes: `python tools/generator/interior_scripts.py --cfg "<profile>/openmw.cfg"`.

### Outdoor mode (0.2.0-p1, 2026-12-13, not yet tested in game)
NPCs outside who normally stand still stroll around their spot during the day. They never go indoors.
- **Who:** every 3 s, the global script looks at active NPCs in exterior or quasi-exterior cells within 3,000 units of the player.
  - Same exemptions as indoors: guards and posts, risky mwscripts, the Daily Chores worker script.
  - Also skipped: travel-service NPCs, NPCs more than 300 units from their starting spot (moved by something else), and NPCs whose home is indoors.
  - The walker refuses any NPC whose own package is a Wander with distance > 0, because it already moves.
  - About 60% of eligible NPCs walk, at most 10 at once, starting no more than 2 per check. Each NPC is looked at again after 12 game hours.
  - Lua NPC Schedule leaves its script on NPCs after daytime shop visits. Outdoors, that script alone doesn't exclude an NPC; the walker checks `I.NPCSchedule.isBusy` at runtime instead.
- **Where to:**
  - Destinations are random navmesh points (`findRandomPointAroundCircle`) within a leash of 500–1,200 units of home. Service NPCs get a 400-unit leash.
  - Paths are found with the Walk flag only, so there are no doors or swimming. Each path must be at most twice the leash.
  - Points within 300 units of a load door or under water are rejected.
  - At a destination the NPC stops for 10–40 s and looks around. It then strolls on (50%) or goes home to rest for 30–120 s.
- **Winding down:** between 20:00 and 07:00, or when the player is more than 4,800 units away, the walker heads home on foot and then stops. When its cells unload, it is put back on its spot as before.
- **Console:**
  - `I.NpcsInMotion.setOutdoor(false)` turns outdoor mode off.
  - `status()` now lists outdoor walkers too.

### Test 3 (2026-12-13, 0.2.0-p1): outdoor mode working
The user saw it working in several places. Log over ~11 min, in Old Ebonheart (town and docks), Balmora and Seyda Neen:
- No errors. (An earlier launch froze during engine startup, before any mod scripts ran; the next launch was fine.)
- 26 NPCs were started.
  - 9 refused because they already wander on their own, which is expected.
  - 6 were service NPCs on the 400 leash, including the EKM traveling trader.
- 23 strolls started and 21 reached their spot. None got stuck.
- 11 wound down because the player was far away. 5 were put back when their cells unloaded.
- Skipped: about 26 "away from its spot", among them `pm_npcoe_*` and NPCs moved by schedule mods. Also guards and posts, 4 risky scripts and 3 travel-service NPCs.
- Not tested yet: dusk wind-down at 20:00, `I.NPCSchedule` yields outdoors, and talking to an outdoor walker.

Fixed in 0.2.1:
- **No room to stroll.** `tr_m3_ahtimbar` (Old Ebonheart docks) found no reachable spot 3 times and kept his slot. Now a walker that fails twice in a row while at home finishes and frees the slot. It's looked at again after 12 game hours.

### 0.3.0 release prep (2026-12-13, not yet tested in game)
- **Settings page** (Options > Scripts > Npcs in Motion):
  - The group `SettingsNpcsInMotion` is registered by `global.lua` in global storage, so every script can read it. `player.lua` registers the page. Labels are in `l10n/NpcsInMotion/en.yaml`.
  - Settings: indoor on/off; indoor walkers per cell (8); outdoor on/off; outdoor walkers (10); stroll distance (1,200; the minimum is 40% of it; merchants get ≤400); stroll hours (7–20, may wrap past midnight); share who walk (60%); allow unrecognized scripts (off); debug logging (off).
  - Turning indoor off releases the current walkers. The console helpers `setMax` and `setOutdoor` now write the settings.
- **Quiet logs:** errors and warnings always print. Info and debug lines print only with "Debug logging" on. One startup line always prints.
- **Unrecognized scripts:**
  - The generator now also writes `data/safe_scripts.lua` (3,173 scripts read and found harmless). There are 733 risky ones; 1 script had no source.
  - At runtime, a script in neither list is "unrecognized": the NPC is skipped unless the setting allows it. Even then, the movement name patterns still apply.
  - The list headers no longer contain local paths.
- **Interface for other mods:**
  - Global `I.NpcsInMotion` (version 2): `isWalker(actor)`, `release(actor, reason)` (walks home, then stops), `exclude(actorOrRecordId)` (saved with the game) / `include` / `isExcluded`, plus the console helpers.
  - The walker's local interface on the NPC (version 1, present only while walking): `isBusy()`, `getState()`, `isOutdoor()`, `release(reason)`.
  - Event: `NpcsInMotion_Release` {reason}, sent to the actor.
- **Yielded walkers:** a walker another mod has taken over now detaches without touching that mod's AI packages or position, whether it is released or its cell unloads. Before, it removed every AI package and teleported the NPC home.
- **Test checklist:**
  - The page appears and the values stick across a restart.
  - Indoor off sends walkers home.
  - A low outdoor cap is respected.
  - The log is quiet with debug off.
  - An NPC with a script not in either list is skipped (`debugLog` on shows "unrecognized").
  - Calling `I.NpcsInMotion.release(...)` from `luag` makes a walker go home.

## 6. Risks
| Risk | Mitigation |
|---|---|
| Navmesh gaps in cluttered rooms (behind counters, narrow stairs) | Spots must be on the navmesh and reachable by `findPath` from the NPC. Stuck ladder ends in "go home". |
| Ping-pong with SDP / Daily Chores over one NPC | Clear "busy" checks both ways. Never claim an NPC another mod owns. Test early (P0). |
| NPCs blocking doors or crowding the player | No spots near load doors. Keep spots off the player's path. Cap walkers per cell. |
| NPC Personality turning walkers | Test in P0. Handshake or animation check if needed. |
