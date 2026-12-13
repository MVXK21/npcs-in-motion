-- Living NPCs: global script (M0 skeleton + spike S2).
--
-- Spike S2 asks: can we get a handle on an NPC whose cell has never been loaded,
-- move it, and have it stay moved through save/load?
-- Run from the in-game console:  luag   then   I.LivingNPCs.spike.help()

local core = require('openmw.core')
local types = require('openmw.types')
local util = require('openmw.util')
local world = require('openmw.world')

local log = require('scripts.livingnpcs.log').new('global')

local VERSION = '0.0.1-m0'

-- ------------------------------------------------------------------ spike S2

local okData, spikeData = pcall(require, 'scripts.livingnpcs.generated.spike_s2')
if not okData then spikeData = nil end

local spikeState = { moved = {} }   -- index -> true while summoned (saved with the game)

local function say(...)
    local parts = {}
    for i = 1, select('#', ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local text = table.concat(parts, ' ')
    log.info('[S2]', text)
    local player = world.players[1]
    if player then player:sendEvent('LivingNPCs_Print', text) end
end

local function entry(i)
    if not spikeData then
        say('no generated/spike_s2.lua: run the generator first')
        return nil
    end
    local e = spikeData[i]
    if not e then say('no test NPC #' .. tostring(i) .. ' (1..' .. #spikeData .. ')') end
    return e
end

local function lookup(e)
    local formId = core.getFormId(e.file, e.index)
    local obj = world.getObjectByFormId(formId)
    local valid = obj and obj:isValid() or false
    return obj, valid, formId
end

local function describe(obj, valid)
    if not valid then return 'INVALID handle' end
    local cell = obj.cell and (obj.cell.name ~= '' and obj.cell.name or 'exterior') or 'nil'
    return string.format('valid, record=%s cell=%s enabled=%s', obj.recordId, cell, tostring(obj.enabled))
end

local spike = {}

function spike.help()
    say('S2 test NPCs (Balmora interiors). Commands, in luag:')
    say('  I.LivingNPCs.spike.list()       handle check for every test NPC, no loading')
    say('  I.LivingNPCs.spike.load(i)      load NPC i\'s home cell (getAll) and time it')
    say('  I.LivingNPCs.spike.summon(i)    teleport NPC i next to you')
    say('  I.LivingNPCs.spike.home(i)      send NPC i back to its original spot')
    say('  I.LivingNPCs.spike.status()     where every test NPC is now')
end

function spike.list()
    if not spikeData then return entry(1) end
    for i, e in ipairs(spikeData) do
        local obj, valid, formId = lookup(e)
        say(string.format('#%d %s (%s) in "%s" formId=%s: %s', i, e.name, e.id, e.cell, formId, describe(obj, valid)))
    end
end

function spike.load(i)
    local e = entry(i)
    if not e then return end
    local t0 = core.getRealTime()
    local cell = world.getCellByName(e.cell)
    local all = cell:getAll(types.NPC)
    local ms = (core.getRealTime() - t0) * 1000
    local obj, valid = lookup(e)
    say(string.format('#%d loaded "%s": %d NPCs in %.1f ms; handle now %s', i, e.cell, #all, ms, describe(obj, valid)))
end

function spike.summon(i)
    local e = entry(i)
    if not e then return end
    local obj, valid = lookup(e)
    if not valid then
        say('#' .. i .. ' handle invalid, loading its cell first')
        spike.load(i)
        obj, valid = lookup(e)
        if not valid then return say('#' .. i .. ' still invalid after loading: S2 needs the fallback') end
    end
    local player = world.players[1]
    local fwd = player.rotation * util.vector3(0, 1, 0)
    local dest = player.position + fwd * 150
    obj:teleport(player.cell, dest, { onGround = true })
    spikeState.moved[i] = true
    say('#' .. i .. ' ' .. e.name .. ' summoned next to you. Save, reload, and run status() to check it stayed.')
end

function spike.home(i)
    local e = entry(i)
    if not e then return end
    local obj, valid = lookup(e)
    if not valid then return say('#' .. i .. ' handle invalid') end
    local rot = util.transform.rotateZ(e.rotZ)
    obj:teleport(e.cell, util.vector3(e.pos[1], e.pos[2], e.pos[3]), { rotation = rot })
    spikeState.moved[i] = nil
    say('#' .. i .. ' ' .. e.name .. ' sent home to "' .. e.cell .. '"')
end

function spike.status()
    if not spikeData then return entry(1) end
    for i, e in ipairs(spikeData) do
        local obj, valid = lookup(e)
        local flag = spikeState.moved[i] and ' (summoned)' or ''
        say(string.format('#%d %s%s: %s', i, e.name, flag, describe(obj, valid)))
    end
end

-- ------------------------------------------------------------------ engine

local function onInit()
    log.info('Living NPCs', VERSION, 'started; spike data:', spikeData and (#spikeData .. ' NPCs') or 'missing')
end

local function onSave()
    return { version = VERSION, spike = spikeState }
end

local function onLoad(data)
    if data and data.spike then spikeState = data.spike end
    local n = 0
    for _ in pairs(spikeState.moved) do n = n + 1 end
    log.info('Living NPCs', VERSION, 'loaded; summoned test NPCs in save:', n)
end

return {
    interfaceName = 'LivingNPCs',
    interface = {
        version = 0,
        spike = spike,
    },
    engineHandlers = {
        onInit = onInit,
        onSave = onSave,
        onLoad = onLoad,
    },
}
