# Living NPCs: Feasibility Report, Assessment & Plan

*Target: OpenMW 0.51.0 (commit f4bec41), NEMAS 5.1.4, "Morrowind Modernized" profile*
*Written 2026-11-30*

*Superseded: the Living NPCs schedule mod was put on hold on 2026-12-10 in favour of Npcs in Motion (`npcs-in-motion-plan.md`). The plans below to reuse Lua NPC Schedule's code never happened: the only thing taken from it is its list of guard/post exemption words, credited in `CREDITS.md`. Its Nexus permissions allow use with credit, forbid use in mods that are sold, and ask to be consulted before its files are modified with generative AI or forked.*

---

## 1. Verdict

**Feasible.** Everything in the design can be built with OpenMW 0.51's Lua API plus one small content file (`.omwaddon`). Nothing needs engine changes. The parts differ a lot in difficulty:

| Feature | Feasibility | Difficulty | Notes |
|---|---|---|---|
| NPCs wander around their current spot | Yes | Easy | Built-in `Wander` AI package |
| NPCs roam around their town | Yes | Medium | `Travel` package + navmesh `findPath`; exterior cell crossing works |
| NPCs visit shops/taverns (enter interiors) | Yes | Medium–Hard | No "use door" AI exists: walk to the door, then teleport through it. An existing mod already does this. |
| Go home / to an inn at night | Yes | Medium | The hard part is deciding *where* home is, not moving there |
| Frozen when the player is away | Yes | Free | The engine already only runs actors in active cells. When a cell loads, NPCs are placed where their schedule says they should be. |
| Exclude quest givers & guards | Yes | Medium | Heuristics. 0.51 added read access to dialogue info conditions, so quest NPCs can be detected from data. |
| Generated road travelers | Yes | Hard | No road data exists in the game files. Needs spawn/despawn management and save-bloat control. |
| Basic dialogue for travelers | Yes | Easy | Needs an `.omwaddon`: Lua **cannot** create dialogue |

**Biggest risks, in order:**
1. Breaking quests by moving NPCs away from where quest text or mwscripts expect them.
2. NPCs getting stuck on navmesh gaps in heavily cluttered cities (BCOM, TR towns).
3. Performance. This profile already runs **281 `.omwscripts`** across 1,705 content files.
4. Conflicts with the NPC-behavior mods already in the profile (section 4).

---

## 2. What the engine gives us (verified in the 0.51 install)

Source: `C:\OpenMWBackup\OpenMW 0.51.0\resources\lua_api\openmw\*.lua` and `resources\vfs\scripts\omw\ai.lua`.

### AI control (`interfaces.AI`, local scripts)
- `startPackage{type=...}` supports **Wander** (distance, duration, idle weights), **Travel** (destPosition), **Follow**, **Escort**, **Combat** and **Pursue**.
- `getActivePackage`, `filterPackages`, `removePackages` and `forEachPackage` let us read and clear the AI stack. We can save an NPC's original package and restore it later.
- **Gap:** no package goes through a load door. Cross-cell movement = walk to door → global script calls `npc:teleport(destCell, destPos)` (+ `types.Door.activateDoor` for the sound and animation). `types.Door.isTeleport/destCell/destPosition` provide the door links.

### Navigation (`openmw.nearby`)
- `findPath(from, to, {includeFlags=Walk+OpenDoor+UsePathgrid…})`, `findRandomPointAroundCircle`, `castNavigationRay` and `findNearestNavMeshPosition`.
- The navmesh only exists around the player, so long trips need our own waypoint graph. The navmesh handles only the local legs.
- `Cell.pathGrid` exposes each cell's ESM pathgrid (useful for road and town graphs).

### World / objects (global scripts)
- `world.createObject(recordId)` + `:teleport()` spawn NPCs at runtime. Dynamically created NPCs **don't respawn** and **persist in the save**, so we must remove them ourselves.
- `world.createRecord(types.NPC.createRecordDraft{...})` can create **new NPC records** (race, class, head, hair, services, etc.). Each record also persists in the save, so we reuse a pool instead of creating one per spawn.
- `cell:getAll(types.NPC / types.Door)`, `world.activeActors`, `world.getCellByName/getExteriorCell`, `world.cells`.
- Local scripts only tick in active cells. Actors outside `actors processing range` (max 7168 units) are not processed. **This gives the "frozen when the player isn't around" behavior at no cost.**

### Time
- `core.getGameTime()` / `world.getGameTime()` and `getGameTimeScale` drive schedule blocks.

### Dialogue (`core.dialogue`), **read-only**
- Topic, greeting, journal, voice and persuasion records are readable, including per-info `filterActorId`, `filterActorClass`, `resultScript`, and (new in 0.51, Feature #8076) the full condition lists.
- Lets us detect NPCs with **NPC-specific dialogue tied to journal conditions or quest result scripts**. That is the most reliable "quest giver" signal available.
- 0.51 also adds a `DialogueResponse` event (Feature #8966) for reacting to conversations.
- **Cannot add topics or greetings from Lua.** The new `openmw.content` load-context API (0.51, Feature #8987) also cannot create NPC or dialogue records. Traveler dialogue therefore lives in a small `.omwaddon`.

---

## 3. Design

### 3.1 Core idea: a deterministic schedule, carried out only near the player
Every scheduled NPC has a schedule that is a **pure function of (NPC, day, hour)**. It returns "where should I be and what am I doing" (home, workplace, a tavern, wandering district X, etc.).

- **Away from the player:** nothing runs. When a cell becomes active, the global script asks each NPC's schedule where they belong. NPCs that belong somewhere else are quietly teleported there before the player can see them. No background simulation, no bookkeeping, nothing to drift.
- **Near the player:** a local script carries out the current block with real AI: wander, walk across town, walk to a door and go through it. It changes activity at block boundaries.
- **Never teleport in view.** In-view transitions always use doors or walking. Instant moves happen only in cells the player can't see.

### 3.2 NPC classification (computed once and cached in global storage)
| Class | Rule (initial heuristics) | Behavior |
|---|---|---|
| **Excluded** | guard/ordinator/legion classes and factions; essential; has an mwscript (configurable); has actor-specific dialogue with journal conditions or quest result scripts; travel-service NPCs; followers; creatures | Untouched |
| **Shopkeeper / service** | barter or services offered, placed in an interior | Works in own shop during business hours (default 08–20). Evening at a tavern, night at home or upstairs. Optional "always open" setting. |
| **Resident** | placed in an interior that has beds and no services | Home at night, out in town or at shops by day |
| **Street NPC** | placed in an exterior inside a settlement | Gets a home or an inn assigned. Roams town, visits shops and taverns. |
| **Wilderness / camp** | exterior, outside any settlement | Wander only (v1) |

### 3.3 Location database
Built by crawling at runtime, a few cells per frame, then cached. This keeps it independent of the modlist, which matters with TR, SHotN and PC.
- **Settlements:** clusters of exterior cells containing load doors and NPCs. Named from the cell names (`Balmora`, `Old Ebonheart`…).
- **Interior tags** from door links: *tavern* (publican class, or "Tradehouse/Inn/Cornerclub/Tavern" in the name), *shop* (merchant inside), *temple*, *guildhall*, *home* (beds + resident NPCs).
- **Home assignment:** residents keep their own cell. Street NPCs get a home with spare capacity, falling back to the nearest inn. Capacity is tracked, as in the existing NPC Schedule mod.
- **Town waypoint graph:** each town's exterior doors, plazas and pathgrid nodes. Used for "walk across town".

### 3.4 Road travelers *(moved to a future separate mod in build plan v4; kept here for that project)*
- **Base records** in `LivingNPCs.omwaddon`: ~60–100 traveler NPCs (pilgrims, traders, sellswords, laborers, couriers) with custom classes such as `LNPC_Pilgrim` and `LNPC_Trader`. Vanilla generic topics (latest rumors, little secret, etc.) already apply by race, class and faction. We add a short set of traveler greetings and a "destination" topic.
- **Variety:** Lua randomizes outfit and inventory on spawn. A *small, reused* pool of `createRecord` variants (head/hair/race) avoids one record per spawn.
- **Road graph:** Morrowind has no road data. Build it offline from (a) exterior pathgrids, (b) **road landscape textures in LAND records** (roads are painted with specific LTEX textures, including TR's), and (c) signpost positions. Ship it as a Lua data table, with a fallback for unknown roads.
- **Lifecycle:** keep 0–N travelers alive near the player. Spawn out of sight on a road edge inside the active grid and give them a destination town. Navmesh handles the local legs, and the road graph handles the next waypoint. Despawn (`:remove()`) when they leave range or reach town. Hard cap on live count, and clean up on load so saves don't bloat.
- **Hazards:** Repopulated Creatures and Ecology Lua put hostile creatures on the roads. Travelers need combat/flee behavior and corpse cleanup.

### 3.5 Performance budget
- Timers instead of per-frame `onUpdate`: re-evaluate every 1–5 s, with spread-out phases.
- Local script only on NPCs that are in an active cell **and** scheduled. Attach on activate, detach on deactivate.
- Path requests throttled per frame.
- Target: < 0.5 ms/frame of Lua in Vivec/Old Ebonheart, measured with the F10 Lua profiler.

---

## 4. Conflicts in the "Morrowind Modernized" profile

| Mod | Overlap | Action |
|---|---|---|
| **(OpenMW) Lua NPC Schedule** (+ `go-home.omwaddon`) | **Direct.** Sends exterior NPCs home at 23:00 and to shelter in bad weather. Optional daytime shop/temple visits. | **Decided (2026-11-30): replace it.** Disable it in the dev profile. The plan was to reuse its code and data with credit (door transitions, stuck recovery, safe-place capacity, exemption and quest-exception lists, MOD_DATABASE); only the exemption words were ever used. Its Nexus permissions allow use with credit, forbid use in mods that are sold, and ask to be consulted before its files are modified with generative AI or forked. *Go Home!* (johnnyhostile) is MIT: reused parts must keep its copyright and license notice. See `CREDITS.md`. |
| (OpenMW) Night Patrol | Guards escort the *player* at night | Compatible: we exclude guards. Keep. |
| Sorry We're Closed | Merchants refuse service at night | Complementary. With our shop hours it is mostly redundant, but harmless. |
| OpenMW NPC Personality – Dynamic gestures | Large local script on every NPC (turning, gaze, gestures) | **Test early.** May fight our AI packages. Likely needs an interface or event handshake ("I'm walking, don't turn me"). |
| Innkeeper | Inn behavior | Read its scripts in Phase 2. Possible bed/room overlap. |
| Protective Guards / Factions addon | Guard reactions | Compatible. |
| EKM Traveling Trader | Scripted ESP NPC with her own route | Excluded automatically (has an mwscript). |
| Living Morrowind (LLM chat) | Dialogue for any NPC | Compatible. Travelers become extra conversation partners. Possibly expose their "destination" to it. |
| Behaviour Tree Lua 2nd Edition | Library | **Optional dependency.** Could drive per-NPC behavior trees instead of a hand-rolled state machine. |
| Repopulated Creatures, Ecology | Hostiles on roads | Traveler combat/flee handling needed |
| BCOM, Cluttered BCOM, TR city redux mods | Dense clutter | Navmesh stuck risk. Need stuck detection + "teleport when unseen" fallback. |

---

## 5. Plan

> **Superseded by [`build-plan.md`](build-plan.md) (currently v4: travelers deferred to a future mod).** Kept for history.

### Phase 0 – Setup (½ day)
- Clone the MO2 profile → `Living NPCs Dev`. Disable Lua NPC Schedule + go-home.
- Repo layout: `LivingNPCs/` (data folder registered in MO2), `scripts/livingnpcs/{global,npc,player,shared,data}/`, `LivingNPCs.omwscripts`, `LivingNPCs.omwaddon`, `tools/` (offline Python extractors), `docs/`.
- Debug kit: console commands (`lnpc who`, `lnpc why <npc>`, `lnpc goto-block`), on-screen overlay, log levels, settings page.
- Test saves: Seyda Neen, Balmora, Vivec Foreign Quarter, one TR town (e.g. Old Ebonheart), one road.

### Phase 1 – Prototype in Balmora (1–2 weeks)
- Classification + exclusion with a "why" explanation for each NPC.
- Day blocks: wander locally → walk to another part of town → return.
- One interior transition: walk into the Council Club / Eight Plates and back out.
- Measure performance and stuck rate. Check for conflicts with NPC Personality.
- **Exit criteria:** an hour of game time in Balmora with no stuck NPCs, no in-view teleports, no quest NPC moved.

### Phase 2 – Location database + home assignment (1–2 weeks)
- Runtime crawler, settlement clustering, interior tagging, capacity, cache invalidation when the load order changes.
- Night routine: home or inn. Morning departure in staggered batches.

### Phase 3 – Full schedule engine (2–3 weeks)
- Archetypes (merchant, laborer, noble, priest, commoner, vagrant) → weekly block templates with randomness seeded per NPC.
- Catch-up placement on cell activation. Weather override (shelter during ash storms and blizzards).
- Stuck recovery ladder: re-path → alternate door → wait until unseen → teleport.

### Phase 4 – Safety & compatibility (1–2 weeks)
- Quest-giver detection from `core.dialogue` conditions. Excluded-ID lists for known scripted NPCs.
- "Return to anchor" option: during a quest stage that references the NPC, keep them at their original spot.
- Interface for other mods (`I.LivingNPCs.exempt(npc)`, `pause(npc)`), handshake with NPC Personality, settings menu.

### Phase 5 – Scale-out (1–2 weeks)
- Vvardenfell → TR → SHotN → PC. Performance passes in the largest cities. Per-region toggles.

### Phase 6 – Road travelers (3–4 weeks)
- `tools/extract_roads.py`: parse the load order's LAND/LTEX + exterior pathgrids → road graph data file.
- Traveler base records + dialogue in the `.omwaddon` (OpenMW-CS).
- Spawner/despawner, routing, inns as rest stops, combat/flee, save hygiene.

### Phase 7 – Polish & release
- Compat patches, docs, a config surface for modlist curators.

**Rough total: 3–4 months part-time** for the full vision. Phase 1 will show whether the schedule half works within ~2 weeks.

---

## 6. Open questions for you
1. Should merchants leave their shops after hours (realistic, but no trading at night), or stay open?
2. Exclude every NPC with an mwscript (safe, but excludes many), or only known-dangerous ones?
3. Is this for your modlist only, or a public release? Public release raises the bar on modlist-agnostic data, settings and compat.
4. ~~OK to treat Lua NPC Schedule as *replaced*?~~ **Yes, replaced.** *(Later dropped; see the note at the top.)*

## 7. Decisions log
- **2026-11-30:** Replace Lua NPC Schedule rather than run alongside it. Reuse code and data from it and from *Go Home!* (MIT) with credit. The mod therefore must not be monetized. *(Superseded: see the note at the top.)*
