-- Npcs in Motion: player script (P0). Tells the global script when the player
-- enters or leaves an interior, tells walkers when they're talked to, and shows
-- status lines in the console.

local self = require('openmw.self')
local core = require('openmw.core')
local types = require('openmw.types')
local ui = require('openmw.ui')
local I = require('openmw.interfaces')

-- The settings group itself is registered by global.lua (global storage, so every
-- script can read it); the page that shows it is registered here.
I.Settings.registerPage {
    key = 'NpcsInMotion',
    l10n = 'NpcsInMotion',
    name = 'page_name',
    description = 'page_desc',
}

local lastCell, lastId = nil, nil
local talkingTo = nil

local function onUpdate()
    local cell = self.cell
    local name = cell and cell.name or nil
    local id = cell and cell.id or nil    -- compare ids: cell handles aren't guaranteed to be the same userdata
    if id ~= lastId then
        lastId = id
        if lastCell and not lastCell.isExterior then
            core.sendGlobalEvent('NIM_LeaveCell', { cellName = lastCell.name })
        end
        lastCell = cell
        if cell and not cell.isExterior and not cell:hasTag('QuasiExterior') then
            core.sendGlobalEvent('NIM_EnterCell', { player = self.object, cellName = name })
        end
    end
end

local function onUiModeChanged(data)
    if data.newMode == 'Dialogue' and data.arg and types.NPC.objectIsInstance(data.arg) then
        talkingTo = data.arg
        talkingTo:sendEvent('NIM_Talk', {})
    elseif talkingTo and data.newMode ~= 'Dialogue' and data.newMode ~= 'Barter'
        and data.newMode ~= 'Training' and data.newMode ~= 'SpellBuying' and data.newMode ~= 'Travel'
        and data.newMode ~= 'Enchanting' and data.newMode ~= 'SpellCreation' and data.newMode ~= 'MerchantRepair'
        and data.newMode ~= 'Companion' then
        if talkingTo:isValid() then talkingTo:sendEvent('NIM_TalkEnd', {}) end
        talkingTo = nil
    end
end

local function onPrint(text)
    ui.printToConsole('[NpcsInMotion] ' .. tostring(text), ui.CONSOLE_COLOR.Info)
end

return {
    engineHandlers = { onUpdate = onUpdate },
    eventHandlers = {
        UiModeChanged = onUiModeChanged,
        NIM_Print = onPrint,
    },
}
