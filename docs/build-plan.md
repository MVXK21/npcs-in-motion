# Living NPCs: Build Plan (v4)

*Superseded: the Living NPCs schedule mod was put on hold on 2026-12-10 in favour of Npcs in Motion (`npcs-in-motion-plan.md`). The plans below to reuse Lua NPC Schedule's code never happened: the only thing taken from it is its list of guard/post exemption words, credited in `CREDITS.md`. Its Nexus permissions allow use with credit, forbid use in mods that are sold, and ask to be consulted before its files are modified with generative AI or forked.*

*Supersedes section 5 of `feasibility-and-plan.md`. History: v2 and v3 2026-11-30 (v3 after reviewing NGLA and Living Morrowind); v4 the same day.*

**Decision baseline:**
- Replace Lua NPC Schedule (NPCS) and reuse its code with credit. *(Not done; see the note above.)*
- Fork the generator from the user's NGLA Map and Tracking Overhaul (`D:\Modding\OpenMW Map Markers`).
- Reuse pieces of the user's Living Morrowind (`D:\Modding\Living Morrowind`).
- Defaults: merchants close after hours (a setting); exclude only known-dangerous scripted NPCs; plain state machine.
- **v4: road travelers move to a future, separate mod.** This mod keeps hooks so that mod can plug in (section 5).

**Scope:** every NPC except quest givers, guards and other excluded NPCs follows a daily schedule. They wander where they are, roam their town, visit shops and taverns, and go home or to an inn at night. Nothing runs away from the player. When a cell loads, its NPCs are placed where their schedule says they should be.

---

## 1. Sources we reuse

### NGLA (offline generator)
| Piece | Use |
|---|---|
| `esm.py`, `extract.py` `load_world` | Read and merge the full load order: cells, **every placed object** (base id, position, door destinations), LAND, LTEX, scripts, travel services |
| `extract.py` `extract` | Town detection, which buildings are in which town (`town_interior`), dev/test cell filter |
| `generated/interiors.lua` (`exits`, `route`) | Leaving multi-room interiors |
| `gates.py` | Doors that only exist at certain quest stages: never route NPCs through them |
| `landtex.py` + `render.py` `_road_paths` | Street network **within town bounds** for roaming (cobble/road textures) |
| Generator exe + "Custom Data" folder | Distribution model for our data pack |

### Living Morrowind
| Piece | Use |
|---|---|
| `mo2_load_order`, `landmass_autobuild.sync` | Fallback when OpenMW Player saves `openmw.cfg` with no `content=` lines |
| `landmass.py` | Region/settlement → landmass, for per-region on/off settings |
| `sent_serialize.lua` helpers | Readable race/class/faction names for the runtime classifier and debug output (Sentient Morrowind origin: credit BooskTheBold) |
| `lore/expertise.json` method | Skill + faction + class thresholds → schedule type for generic-class NPCs |
| Dev note | OpenMW Dynamic Actors keeps the world running during dialogue, so NPCs must be held while talking |

### Lua NPC Schedule
Runtime code to adapt *(planned only, never done; see the note above)*:
- Safe teleport, door sound/animation, lock/unlock.
- Shelter reservations and capacity, morning batching.
- `travel`, `isStuck`, `findEscape`, `handleStuck`, wander save/restore, dialogue pause.
- Line-of-sight checks.
- Weather detection.
- Exemption, quest-exception and per-mod data, and its patch-file format.

---

## 2. What we're building

| # | Component | Runs in | What it does |
|---|---|---|---|
| 1 | **Generator** (`tools/generator/`) | offline (Python) | Reads the load order (with the MO2 fallback) and writes `scripts/livingnpcs/generated/*.lua`: NPC census with form ids, roles, exclusions with reasons, settlements, building tags and capacity, home assignments, interior routes, quest-gated doors, town street graphs, a data version and a content list. Also writes a text report and a debug map image. |
| 2 | **Core & tooling** | all | `.omwscripts`, settings page, logging, debug commands (`why <npc>`, `where <npc>`), overlay. Warns when the data pack doesn't match the load order. Reset-all and uninstall-prep commands. |
| 3 | **Classifier (runtime part)** | global | Applies generator verdicts. The same rules cover NPCs the data pack doesn't know about. |
| 4 | **Schedule generator** | global (pure Lua) | (NPC, type, day) → day plan of blocks, seeded per NPC |
| 5 | **Director** | global | Owns scheduled NPCs. Places them on cell activation, orders door trips, never teleports in view, tracks only *displaced* NPCs in the save. Releases NPCs that another script moved. Accepts **visitor** NPCs owned by other mods. |
| 6 | **Actor driver** | local (per NPC) | Wander, walk the street graph, go through doors, idle. Stuck recovery, hold during dialogue, restore original AI. |
| 7 | **Player observer** | player | Line of sight, cell entry, dialogue state |
| 8 | **Weather override** | global | Shelter in storms |
| 9 | **Compatibility layer** | all | `I.LivingNPCs` (exempt, pause, query activity; settlements, inns with free beds, building tags; visitor registration). Patch files. NPC Personality handshake. Migration from NPCS. |

**No `.omwaddon`.** The mod adds no records and creates no objects, so nothing new is stored in saves beyond a small state table.

### Data flow
```
                 OFFLINE                                         IN GAME
openmw.cfg ─► Generator ─► generated/*.lua ─► Classifier ─► Schedule generator
(+ MO2 fallback) (NGLA fork)  census, towns,                       │ day plan
                              streets, routes,                     ▼
                              gates            Player observer ─► Director ─► Actor driver (per NPC)
                                               Weather ─────────►    ▲
                                               Other mods ─(I.LivingNPCs: query, exempt, visitors)
```

---

## 3. Spikes (settled in M0)

| Spike | Question | Fallback |
|---|---|---|
| **S2 – Placement** | Can the director get a usable handle for an NPC whose cell has never loaded (`world.getObjectByFormId` with generator form ids), teleport them, and keep them there through save/load? | Load that single cell's objects with `cell:getAll` when the player approaches the town (one interior at a time, spread over frames). Or NPCS's "disable at the door, enable inside when the player enters". |
| **S3 – NPC Personality** | Does its per-NPC script fight our AI packages? | Event handshake, or a compat patch |
| **S4 – Town streets** | Do the road/cobble lines cover town streets well enough for roaming? | Door-to-door links + pathgrid nodes + navmesh random points |
| **S5 – Quest-giver detection** | Does "NPC-specific info gated by journal/quest" catch quest givers without excluding too many? | NPCS hand lists + patch files |
| **S6 – Data-pack fit** | Does a full-NEMAS run (1,705 plugins) finish in reasonable time, and does the data pack load quickly in Lua? | Split data per landmass; lazy-load per settlement |

---

## 4. Process

### How we work
- **Repo:** this folder becomes a git repo. `LivingNPCs/` is the mod, linked into MO2. `tools/generator/` is the NGLA fork, credited in `CREDITS.md`.
- **Dev profile:** **Living NPCs Dev**, cloned from *Morrowind Modernized*, with NPCS and `go-home.omwaddon` disabled. Run NPCS's HARD_RESET first, in daytime and clear weather. Back up profile files before each change (`backup-before-<change>-<date>`).
- **Loop:**
  1. Run the generator.
  2. Read the report and debug map.
  3. You play, using `reloadlua` for script changes.
  4. I read `openmw.log` and our debug log, then fix.
- **Tests:** Python tests for the generator. Plain-Lua tests for the schedule generator and classifier. Playtest checklists for in-engine behavior.
- **Test saves:** Seyda Neen, Balmora (day and night), Vivec Foreign Quarter, Old Ebonheart (TR), one SHotN town, one PC town.
- **Performance:** F10 Lua profiler in the largest cities at every milestone. Budget < 0.5 ms/frame.

### Milestones

**M0 – Foundations (≈1 week)**
- Repo, MO2 mod, dev profile, NPCS migration, test saves.
- Generator fork with MO2 fallback, NPC record parsing, census, town street export, report, debug map.
- Spikes S2–S6.
- *Exit:* the generator runs on the full dev load order, the report and map look right for Balmora and one TR town, and the placement approach is confirmed.

**M1 – Balmora vertical slice (≈2 weeks)**
- Classifier, director, actor driver, fixed simple schedules.
- Indoor NPCs leave homes and shops. Street roaming, one shop and one tavern visit, home at night. Dialogue hold.
- *Exit:* 24 game hours in Balmora with no stuck NPCs, no teleport in view, no quest NPC moved, within budget. **Go/no-go point.**

**M2 – Real schedules (≈2 weeks)**
- Schedule types (merchant, laborer, noble, priest, commoner, vagrant), weekday variety, shop hours, evening taverns, weather.

**M3 – Scale-out (≈1.5–2 weeks)**
- Tuning across Vvardenfell, TR, SHotN and PC. Patch files, NPC Personality handshake, `I.LivingNPCs` with visitor support.
- Performance in Vivec, Old Ebonheart and Windhelm.

**M4 – Hardening & release (≈1–2 weeks)**
- Quest playthrough slice. Mid-game install and uninstall tests. Docs and credits.
- Generator exe if this goes public.

**Total: roughly 8–10 weeks part-time.**

---

## 5. Hooks for the future traveler mod
Built now, cheap:
1. **Visitors:** the director accepts NPCs owned by another mod. Arriving travelers use taverns, inn beds and capacity like residents.
2. **Queries:** `I.LivingNPCs` exposes settlements, inns with free beds, building tags and NPC activity.
3. **Road extraction** stays a self-contained generator module that the traveler project can extend to the whole map.
4. **Versioned data format,** so another mod can depend on it.

The traveler design work done so far stays in `feasibility-and-plan.md` §3.4 for that project. EKM Traveling Trader remains the profile's only road traveler for now.

---

## 6. Technical feasibility assessment (v4 scope)

**Verdict: feasible, with high confidence for the core and medium confidence for polish.** The engine provides every capability we need. Two existing mods in this profile already do the hardest mechanical parts in practice: NPCS does door trips and placement out of view, and NGLA reads the whole load order. What remains uncertain is quality at scale: stuck rate, performance in big cities, and quest safety. None of these are "can it be done" questions.

### Per component
| Component | Feasibility | Confidence | Evidence / reasoning | Main risk |
|---|---|---|---|---|
| Generator | Proven | High | NGLA already merges the full TR/PC/SHotN load order and reads every placed object. Adding NPC record fields is routine format work. | Run time on 1,705 plugins (S6); the MO2 cfg quirk (solved by the fallback) |
| Classifier | Feasible | Medium-high | Record fields, factions, services and scripts are all readable. 0.51 exposes dialogue conditions for quest detection. | Heuristic accuracy: excluding too many or too few (S5) |
| Schedule generator | Trivial technically | High | Pure Lua, no engine dependence | Design quality (making it *feel* alive), not feasibility |
| Director: placement | Feasible | Medium-high | NPCS teleports NPCs while the player is elsewhere and keeps object handles across saves. `world.getObjectByFormId` exists. | Whether NPCs in **never-loaded** cells have valid handles (S2). If not, we load single cells on demand, which is a bounded cost. |
| Director: door trips | Proven | High | NPCS does walk-to-door → teleport → walk-out, with sounds and line-of-sight rules | — |
| Actor driver: wander and roam | Proven | High | Built-in `Wander`/`Travel` packages + `nearby.findPath`; NPCS uses both | Stuck NPCs in cluttered towns (BCOM, TR redux mods). Recovery ladder exists in NPCS. |
| Dialogue hold | Proven | High | NPCS pauses on dialogue. `DialogueResponse` event and UI mode changes are available. | — |
| Weather | Proven | High | NPCS's 0.51 weather check | — |
| Compat interface | Feasible | High | Standard OpenMW `interfaceName` and events | Other mods' cooperation (NPC Personality) (S3) |
| Performance | Likely OK | Medium | Scripts tick only near the player. Timers instead of per-frame work. State kept only for displaced NPCs. | Engine AI and pathfinding cost with dozens of walking NPCs in Vivec or Old Ebonheart, on top of 281 other script mods. Measured from M1 on. |
| Save safety | Feasible | High | No records or objects added. Small state table. Reset command. | A save made mid-trip when the mod is removed. Mitigated by the uninstall-prep command. |

### Risks that remain, ranked
1. **Quests.** A quest expects an NPC somewhere and they're at the tavern. Mitigations:
   - Automatic exclusion from dialogue data.
   - NPCS's quest-exception lists.
   - Releasing any NPC another script moves.
   - "Return to anchor" during quest stages that reference the NPC.

   Residual risk: mods with unusual scripting. Patch files handle those as reported.
2. **Stuck or odd movement** in dense clutter. Mitigation: the recovery ladder ending in "teleport when unseen". It will happen occasionally; the goal is that it's never visible.
3. **Performance in the largest cities.** Mitigations: per-settlement caps on how many NPCs are out at once, and per-region toggles.
4. **Engine changes:** OpenMW updates can change Lua behavior. Mitigation: NPCS targets 0.50+ and has kept working on 0.51.

### What would make it infeasible (and how early we'd know)
- S2 fails *and* loading single cells on demand causes visible stutter → fall back to NPCS's disable/enable model. That's less flexible, but still delivers the feature. **Known in week 1.**
- M1 can't get Balmora clean within budget → rethink before scaling. **Known in about week 3.**

Neither is likely, given that NPCS already does a subset of this in the same profile.
