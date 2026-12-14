-- Npcs in Motion: walker (local script, attached by the global script).
--
-- States:
--   waiting   short delay before the first trip, or resting at home between trips
--   walking   Travel package toward a standing spot next to a point of interest
--   visiting  at the spot, facing it, holding a still Wander for a while
--   homing    walking back to the NPC's original spot
--   talking   the player is in dialogue with this NPC (OpenMW Dynamic Actors: no pause)
--   yielded   another mod (Daily Chores, Sit Down Please, Lua NPC Schedule) took the NPC
--
-- Two modes, set by the global script:
--   interior  destinations are points of interest the global script hands out
--   outdoor   destinations are random reachable spots within a leash of home; no doors,
--             no water; the NPC heads home and stops at dusk (or when told to wind down)

local self = require('openmw.self')
local core = require('openmw.core')
local nearby = require('openmw.nearby')
local types = require('openmw.types')
local util = require('openmw.util')
local I = require('openmw.interfaces')

local log = require('scripts.npcsinmotion.log').new('walker')

local T = {
    tick = 0.5,
    arriveDist = 70,
    visitMin = 20, visitMax = 75,
    restMin = 25, restMax = 90,
    moreVisitChance = 0.6,     -- after a visit: go on to another spot (else head home)
    stuckWindow = 5, stuckDist = 25, maxRepaths = 2,
    standOff = 55,             -- distance from the object's edge to stand at
    doorClear = 300,           -- outdoors: no destinations this close to a load door
    movedAway = 400,           -- yielded NPC moved this far by someone else: let it go for good
}

-- outdoor timings (strolls: shorter stops, longer rests)
local TO = {
    visitMin = 10, visitMax = 40,
    restMin = 30, restMax = 120,
    moreVisitChance = 0.5,
}

-- Short packages the engine pushes on top of ours (stepping out of a doorway the
-- player is using). They end by themselves, so they aren't a takeover.
local TRANSIENT = { AvoidDoor = true }

local S = {
    state = 'init',
    timer = 0,
    radius = nil,              -- service NPCs: max distance from home for destinations
    savedWander = nil,         -- the NPC's own Wander package, restored when we finish
    target = nil,              -- {index, center, spot}
    exclude = {},              -- poi indexes that failed for this NPC
    lastPos = nil, stuckT = 0, repaths = 0,
    beforeTalk = nil,
    trips = 0,
    mode = 'interior',
    leash = nil,               -- outdoor: max distance from home
    dayStart = 7, dayEnd = 20, -- outdoor: game hours
    windDown = nil,            -- outdoor: reason to go home and stop
    noSpot = 0,                -- outdoor: searches in a row that found nowhere to go
}

local acc = 0

local function name() return self.recordId end

local function outdoor() return S.mode == 'outdoor' end

-- timing value for the current mode
local function tv(key)
    if outdoor() and TO[key] ~= nil then return TO[key] end
    return T[key]
end

local function restTime() return tv('restMin') + math.random() * (tv('restMax') - tv('restMin')) end
local function visitTime() return tv('visitMin') + math.random() * (tv('visitMax') - tv('visitMin')) end

local function isDay()
    local h, a, b = (core.getGameTime() % (24 * 3600)) / 3600, S.dayStart, S.dayEnd
    if a < b then return h >= a and h < b end
    return h >= a or h < b      -- window wraps past midnight
end

local function anchor() return self.object.startingPosition or self.position end

local function bounds() return types.Actor.getPathfindingAgentBounds(self) end

local function setState(s, why)
    if S.state ~= s then log.debug(name(), S.state, '->', s, why or '') end
    if s == 'yielded' and S.state ~= 'yielded' then S.yieldPos = self.position end
    S.state = s
end

-- ------------------------------------------------------------------ AI helpers

local function activePkg()
    return I.AI.getActivePackage()
end

local function saveOwnWander()
    local pkg = activePkg()
    if pkg and pkg.type == 'Wander' then
        S.savedWander = { distance = pkg.distance, duration = pkg.duration, idle = pkg.idle, isRepeat = pkg.isRepeat }
        log.debug(name(), 'own wander saved: distance', pkg.distance, 'idle', pkg.idle and #pkg.idle or 'nil')
    end
end

local function idleTable(saved)
    -- Package.idle may come back as a list; startPackage wants idle2..idle9 keys
    if not saved then return nil end
    local t = {}
    for i = 2, 9 do
        local v = saved['idle' .. i] or saved[i - 1]
        if v then t['idle' .. i] = v end
    end
    return t
end

local function restoreOwnAI()
    I.AI.removePackages()
    local w = S.savedWander
    if w then
        local ok, err = pcall(I.AI.startPackage, {
            type = 'Wander', distance = w.distance or 0, duration = (w.duration or 0) * 3600,
            idle = idleTable(w.idle), isRepeat = w.isRepeat,
        })
        if not ok then log.warn(name(), 'could not restore wander:', err) end
    end
end

local function holdStill(seconds)
    I.AI.removePackages()
    I.AI.startPackage({ type = 'Wander', distance = 0, duration = seconds, isRepeat = false,
                        idle = { idle2 = 30, idle3 = 20, idle4 = 15, idle6 = 10, idle8 = 10, idle9 = 15 } })
end

local function travelTo(pos)
    I.AI.startPackage({ type = 'Travel', destPosition = pos, cancelOther = true })
    S.lastPos, S.stuckT = self.position, 0
end

-- ------------------------------------------------------------------ eligibility / other mods

local function stackIsPlain()
    local n, ok = 0, true
    I.AI.forEachPackage(function(p)
        n = n + 1
        if p.type ~= 'Wander' then ok = false end
    end)
    return ok and n <= 1
end

-- Another mod is using this NPC right now?
local function otherModBusy()
    local p = I.PiousNPCs      -- Daily Chores worker
    if p and p.isBusy then
        local ok, busy = pcall(p.isBusy)
        if ok and busy then return 'Daily Chores' end
    end
    local s = I.NPCSchedule
    if s and s.isBusy then
        local ok, busy = pcall(s.isBusy)
        if ok and busy then return 'Lua NPC Schedule' end
    end
    return nil
end

-- During a visit we hold a short still Wander. Anything else on the stack means someone took over.
local function takenOver()
    local busy = otherModBusy()
    if busy then return busy end
    local pkg = activePkg()
    if pkg and TRANSIENT[pkg.type] then return nil end
    if pkg and pkg.type ~= 'Wander' then return 'AI package ' .. tostring(pkg.type) end
    if pkg and pkg.type == 'Wander' and (pkg.distance or 0) > 0 then return 'someone changed the wander' end
    return nil
end

-- While walking or homing our only package is Travel. Anything else (bar a door side-step)
-- was given by another mod or by a dialogue result script (AIFollow for an escort, say):
-- leave it alone and step aside.
local function foreignPkg()
    local pkg = activePkg()
    if pkg and pkg.type ~= 'Travel' and not TRANSIENT[pkg.type] then return pkg end
    return nil
end

local function yieldTo(pkg, why)
    core.sendGlobalEvent('NIM_Release', { actor = self.object })
    setState('yielded', why .. ' ' .. tostring(pkg.type))
end

-- ------------------------------------------------------------------ destinations

-- A reachable spot on the navmesh next to the object, as close to us as possible.
local function standingSpot(center, half)
    local r = math.max(half.x, half.y) + T.standOff
    local best, bestLen
    local ab = bounds()
    for k = 0, 7 do
        local a = k * math.pi / 4
        local probe = util.vector3(center.x + math.sin(a) * r, center.y + math.cos(a) * r, center.z - half.z)
        local nav = nearby.findNearestNavMeshPosition(probe, {
            agentBounds = ab, searchAreaHalfExtents = util.vector3(60, 60, 200) })
        if nav then
            local status, path = nearby.findPath(self.position, nav, { agentBounds = ab })
            if status == nearby.FIND_PATH_STATUS.Success and path and #path > 0 then
                local len, prev = 0, self.position
                for _, p in ipairs(path) do len = len + (p - prev):length(); prev = p end
                if not bestLen or len < bestLen then best, bestLen = nav, len end
            end
        end
    end
    return best
end

local function nearLoadDoor(pos)
    for _, d in ipairs(nearby.doors) do
        if types.Door.isTeleport(d) and (d.position - pos):length() < T.doorClear then return true end
    end
    return false
end

local function inWater(pos)
    local c = self.cell
    return c and c.hasWater and c.waterLevel and pos.z < c.waterLevel + 20
end

local function pathLength(path)
    local len, prev = 0, self.position
    for _, p in ipairs(path) do len = len + (p - prev):length(); prev = p end
    return len
end

-- A random spot within the leash that we can walk to without doors or swimming.
local function outdoorSpot()
    local ab = bounds()
    local home = anchor()
    local flags = nearby.NAVIGATOR_FLAGS.Walk
    for _ = 1, 10 do
        local p = nearby.findRandomPointAroundCircle(home, S.leash, { agentBounds = ab, includeFlags = flags })
        if p and (p - self.position):length() > 150 and (p - home):length() <= S.leash
            and not nearLoadDoor(p) and not inWater(p) then
            local status, path = nearby.findPath(self.position, p, { agentBounds = ab, includeFlags = flags })
            if status == nearby.FIND_PATH_STATUS.Success and path and #path > 0
                and pathLength(path) <= S.leash * 2 then
                return p
            end
        end
    end
    return nil
end

local goHome, finish

local function startOutdoorTrip()
    local spot = outdoorSpot()
    if not spot then
        S.noSpot = (S.noSpot or 0) + 1
        log.debug(name(), 'no reachable outdoor spot', S.noSpot)
        -- hemmed in (a jetty, a ledge): give the slot to someone else
        if S.noSpot >= 2 and (self.position - anchor()):length() <= T.arriveDist then
            return finish('no room to stroll', false)
        end
        return goHome('no outdoor spot')
    end
    S.noSpot = 0
    S.target = { spot = spot, kind = 'stroll', id = string.format('%.0f,%.0f', spot.x, spot.y) }
    S.repaths = 0
    travelTo(spot)
    S.trips = S.trips + 1
    setState('walking', 'stroll to ' .. S.target.id .. string.format(' (%.0f from home)', (spot - anchor()):length()))
end

local function requestTarget()
    if outdoor() then return startOutdoorTrip() end
    setState('choosing')
    core.sendGlobalEvent('NIM_RequestTarget', {
        actor = self.object, anchor = anchor(), radius = S.radius, exclude = S.exclude })
end

goHome = function(why)
    S.target = nil
    core.sendGlobalEvent('NIM_Release', { actor = self.object })
    if (self.position - anchor()):length() <= T.arriveDist then
        restoreOwnAI()
        core.sendGlobalEvent('NIM_Settle', { actor = self.object })
        if S.windDown then return finish(S.windDown, false) end
        S.timer = restTime()
        setState('waiting', why)
        return
    end
    travelTo(anchor())
    S.repaths = 0
    setState('homing', why)
end

local function onTarget(data)
    if S.state ~= 'choosing' then
        core.sendGlobalEvent('NIM_Release', { actor = self.object })
        return
    end
    if data.none then
        log.debug(name(), 'no free destination')
        return goHome('no destination')
    end
    local spot = standingSpot(data.center, data.half)
    if not spot then
        log.debug(name(), 'no reachable spot at', data.id)
        S.exclude[data.index] = true
        core.sendGlobalEvent('NIM_Release', { actor = self.object })
        return goHome('unreachable ' .. tostring(data.id))
    end
    S.target = { index = data.index, center = data.center, spot = spot, id = data.id, kind = data.kind }
    S.repaths = 0
    travelTo(spot)
    S.trips = S.trips + 1
    setState('walking', data.kind .. ' ' .. tostring(data.id))
end

-- ------------------------------------------------------------------ finishing

finish = function(reason, home)
    restoreOwnAI()
    core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = reason, home = home, outdoor = outdoor() })
    setState('done', reason)
end

-- outdoor: head home, then stop
local function windDown(reason)
    if S.windDown or S.state == 'done' then return end
    S.windDown = reason or 'wind down'
    log.debug(name(), 'winding down:', S.windDown)
    if S.state == 'yielded' then
        -- another mod has the NPC: just let go, without touching its AI
        core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = S.windDown .. ' (while yielded)',
            home = false, outdoor = outdoor() })
        setState('done', S.windDown)
        return
    end
    if S.state == 'walking' or S.state == 'visiting' or S.state == 'choosing' then
        goHome(S.windDown)
    elseif S.state == 'waiting' then
        goHome(S.windDown)
    end
    -- homing: finishes on arrival; talking/yielded: handled when they end
end

local function onWindDown(data)
    windDown(data and data.reason)
end

local function onStop(data)
    finish(data and data.reason or 'stopped', true)
end

-- ------------------------------------------------------------------ dialogue

local function onTalk()
    if S.state == 'talking' or S.state == 'done' then return end
    S.beforeTalk = S.state
    if S.state == 'walking' or S.state == 'homing' then I.AI.removePackages('Travel') end
    setState('talking')
end

local function onTalkEnd()
    if S.state ~= 'talking' then return end
    local prev = S.beforeTalk
    S.beforeTalk = nil
    if prev == 'walking' or prev == 'homing' then
        -- onTalk removed our Travel, so any package now came from the dialogue
        local pkg = activePkg()
        if pkg and not TRANSIENT[pkg.type] then return yieldTo(pkg, 'dialogue gave it a package:') end
    end
    if prev == 'walking' and S.target then
        travelTo(S.target.spot); setState('walking', 'after talk')
    elseif prev == 'homing' then
        travelTo(anchor()); setState('homing', 'after talk')
    elseif prev == 'yielded' then
        S.state = 'yielded'      -- keep the position it stepped aside at
    else
        -- the conversation stands in for the rest of the pause: move on shortly,
        -- rather than standing frozen for what was left of a long visit or rest
        S.timer = 2 + math.random() * 4
        setState(prev or 'waiting', 'after talk')
    end
end

-- ------------------------------------------------------------------ update

local function checkStuck(dest)
    local moved = (self.position - (S.lastPos or self.position)):length()
    if moved > T.stuckDist then
        S.lastPos, S.stuckT = self.position, 0
        return false
    end
    S.stuckT = S.stuckT + T.tick
    if S.stuckT < T.stuckWindow then return false end
    S.repaths = S.repaths + 1
    log.debug(name(), 'stuck, repath', S.repaths)
    if S.repaths > T.maxRepaths then return true end
    travelTo(dest)
    return false
end

local function step()
    local st = S.state
    if st == 'done' or st == 'talking' or st == 'choosing' then return end
    if types.Actor.isDead(self) then return finish('dead', false) end
    if outdoor() and not S.windDown and not isDay() then windDown('evening') end
    if S.state == 'done' then return end
    st = S.state
    -- told to wind down while talking or busy: head home now
    if S.windDown and (st == 'walking' or st == 'visiting') then return goHome(S.windDown) end

    if st == 'yielded' then
        if S.yieldPos and (self.position - S.yieldPos):length() > T.movedAway then
            -- Led somewhere else (an escort quest, another mod's errand): its spot may have
            -- changed for good, so don't walk it back. Let go without touching its AI.
            core.sendGlobalEvent('NIM_Done', { actor = self.object, home = false, outdoor = outdoor(),
                reason = 'moved elsewhere while another package had it' })
            setState('done', 'moved away')
            return
        end
        if not takenOver() and stackIsPlain() then
            log.info(name(), 'free again, resuming')
            goHome(S.windDown or 'resume after yield')
        end
        return
    end

    if st == 'waiting' then
        local busy = otherModBusy()
        if busy or not stackIsPlain() then
            -- Another mod took the NPC while it was at its own spot (often Daily Chores right
            -- after the player walks in). Give the slot back so the director can pick someone else.
            core.sendGlobalEvent('NIM_Release', { actor = self.object })
            S.state = 'done'
            core.sendGlobalEvent('NIM_Done', { actor = self.object, home = false, outdoor = outdoor(),
                reason = 'taken by ' .. (busy or 'another AI package') .. ' at its spot' })
            return
        end
        if S.windDown then return goHome(S.windDown) end
        S.timer = S.timer - T.tick
        if S.timer <= 0 then requestTarget() end
        return
    end

    if st == 'walking' then
        local pkg = activePkg()
        if pkg and TRANSIENT[pkg.type] then return end   -- the engine steps aside for a door; Travel resumes
        local other = foreignPkg()
        if other then return yieldTo(other, 'travel replaced by') end
        local d = (self.position - S.target.spot):length()
        if d <= T.arriveDist or not pkg then
            S.timer = visitTime()
            holdStill(S.timer + 5)
            if S.target.center then
                core.sendGlobalEvent('NIM_Face', { actor = self.object, toward = S.target.center })
            else
                -- outdoors: look off in some direction for a while
                local a = math.random() * 2 * math.pi
                core.sendGlobalEvent('NIM_Face', { actor = self.object,
                    toward = self.position + util.vector3(math.sin(a) * 200, math.cos(a) * 200, 0) })
            end
            setState('visiting', S.target.kind)
            return
        end
        if checkStuck(S.target.spot) then
            if S.target.index then S.exclude[S.target.index] = true end
            goHome('stuck on the way to ' .. tostring(S.target.id))
        end
        return
    end

    if st == 'visiting' then
        local who = takenOver()
        if who then
            core.sendGlobalEvent('NIM_Release', { actor = self.object })
            setState('yielded', who)
            return
        end
        S.timer = S.timer - T.tick
        if S.timer <= 0 then
            if math.random() < tv('moreVisitChance') then requestTarget() else goHome('visit over') end
        end
        return
    end

    if st == 'homing' then
        local pkg = activePkg()
        if pkg and TRANSIENT[pkg.type] then return end
        local other = foreignPkg()
        if other then return yieldTo(other, 'travel replaced by') end
        local d = (self.position - anchor()):length()
        if d <= T.arriveDist or not pkg then
            restoreOwnAI()
            core.sendGlobalEvent('NIM_Settle', { actor = self.object })
            if S.windDown then return finish(S.windDown, false) end
            S.timer = restTime()
            setState('waiting', 'home')
            return
        end
        if checkStuck(anchor()) then
            log.info(name(), 'stuck on the way home; waiting where it is')
            restoreOwnAI()
            if S.windDown then return finish(S.windDown .. ', stuck short of home', false) end
            S.timer = tv('restMax')
            setState('waiting', 'stuck homing')
        end
    end
end

local function onUpdate(dt)
    if dt <= 0 then return end
    acc = acc + dt
    if acc < T.tick then return end
    acc = 0
    local ok, err = pcall(step)
    if not ok then
        log.error(name(), 'error:', err)
        if S.state == 'yielded' then
            -- another mod has the NPC: let go without touching its AI or position
            core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'error (yielded)', home = false, outdoor = outdoor() })
            S.state = 'done'
        else
            finish('error', true)
        end
    end
end

-- ------------------------------------------------------------------ lifecycle

local function onInit(data)
    data = data or {}
    S.radius = data.radius
    if data.mode == 'outdoor' then
        S.mode = 'outdoor'
        S.leash = data.leash or 800
        S.dayStart, S.dayEnd = data.dayStart or S.dayStart, data.dayEnd or S.dayEnd
    end
    if not stackIsPlain() then
        log.info(name(), 'refused: AI stack is not a plain wander')
        core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'refused (AI stack)', home = false, outdoor = outdoor() })
        S.state = 'done'
        return
    end
    if outdoor() then
        -- outdoors only NPCs that stand still on their own; anyone with a wander already moves
        local pkg = activePkg()
        if pkg and (pkg.distance or 0) > 0 then
            log.debug(name(), 'refused: already wanders (distance ' .. tostring(pkg.distance) .. ')')
            core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'refused (already wanders)', home = false, outdoor = true })
            S.state = 'done'
            return
        end
    end
    local busy = otherModBusy()
    if busy then
        log.info(name(), 'refused: busy with', busy)
        core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'refused (' .. busy .. ')', home = false, outdoor = outdoor() })
        S.state = 'done'
        return
    end
    saveOwnWander()
    S.timer = data.delay or 5
    setState('waiting', 'start')
end

local function onInactive()
    if S.state == 'done' then return end
    if S.state == 'yielded' then
        -- another mod has the NPC: leave its AI and position alone
        core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'cell inactive (yielded)', home = false, outdoor = outdoor() })
        S.state = 'done'
        return
    end
    -- the player left: put everything back the way it was
    restoreOwnAI()
    core.sendGlobalEvent('NIM_Done', { actor = self.object, reason = 'cell inactive', home = true, outdoor = outdoor() })
    S.state = 'done'
end

local function onSave()
    return { S = S }
end

local function onLoad(data)
    if data and data.S then S = data.S end
    if S.state == 'done' then return end
    core.sendGlobalEvent('NIM_Register', { actor = self.object, outdoor = outdoor() })
    -- whatever we were doing, head home first after a load
    if S.state ~= 'yielded' then goHome('game loaded') end
end

-- ------------------------------------------------------------------ interface for other mods
-- Local scripts on the same NPC can use I.NpcsInMotion while this walker is attached
-- (no interface = the NPC isn't walking for us):
--   version         1
--   isBusy()        true while it is away from its spot or on its way somewhere
--   getState()      'waiting' | 'choosing' | 'walking' | 'visiting' | 'homing' | 'talking' | 'yielded' | 'done'
--   isOutdoor()     true for outdoor strolling
--   release(reason) walk back to its own spot, then stop (the script removes itself)

local function isBusy()
    local st = S.state
    if st == 'done' or st == 'yielded' then return false end
    if st == 'talking' then st = S.beforeTalk or 'waiting' end
    if st == 'waiting' then return (self.position - anchor()):length() > T.arriveDist end
    return true
end

local function onRelease(data)
    windDown(data and data.reason or 'released')
end

local function onReport()
    local where = S.target and (S.target.kind .. ' ' .. tostring(S.target.id)) or '-'
    local msg = string.format('%s [%s]: %s, target %s, trips %d, %.0f from home%s',
        name(), S.mode, S.state, where, S.trips, (self.position - anchor()):length(),
        S.windDown and (', winding down: ' .. S.windDown) or '')
    log.info(msg)
    local player = nearby.players[1]
    if player then player:sendEvent('NIM_Print', msg) end
end

return {
    interfaceName = 'NpcsInMotion',
    interface = {
        version = 1,
        isBusy = isBusy,
        getState = function() return S.state end,
        isOutdoor = outdoor,
        release = function(reason) windDown(reason or 'released') end,
    },
    engineHandlers = {
        onInit = onInit,
        onUpdate = onUpdate,
        onInactive = onInactive,
        onSave = onSave,
        onLoad = onLoad,
    },
    eventHandlers = {
        NIM_Target = onTarget,
        NIM_Stop = onStop,
        NIM_Talk = onTalk,
        NIM_TalkEnd = onTalkEnd,
        NIM_Report = onReport,
        NIM_WindDown = onWindDown,
        NpcsInMotion_Release = onRelease,
    },
}
