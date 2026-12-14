-- Logging for Npcs in Motion. Lines go to openmw.log with a "[NpcsInMotion]" prefix,
-- so they can be found with: findstr /C:"[NpcsInMotion]" openmw.log
--
-- Errors and warnings always print. Info and debug lines print only while the
-- "Debug logging" setting is on, so a normal game doesn't fill openmw.log.
-- The setting lives in global storage, which every script context can read.

local storage = require('openmw.storage')

local M = {}

M.GROUP = 'SettingsNpcsInMotion'   -- settings group / storage section (see global.lua)

local section = nil
local function debugOn()
    if not section then
        local ok, s = pcall(storage.globalSection, M.GROUP)
        if not ok then return false end
        section = s
    end
    local ok, v = pcall(section.get, section, 'debugLog')
    return ok and v == true
end

local function out(level, tag, ...)
    if (level == 'info' or level == 'debug') and not debugOn() then return end
    local parts = {}
    for i = 1, select('#', ...) do
        parts[#parts + 1] = tostring((select(i, ...)))
    end
    print(string.format('[NpcsInMotion] %-5s %s: %s', level:upper(), tag, table.concat(parts, ' ')))
end

function M.new(tag)
    return {
        error  = function(...) out('error', tag, ...) end,
        warn   = function(...) out('warn', tag, ...) end,
        notice = function(...) out('notice', tag, ...) end,   -- always printed (startup line)
        info   = function(...) out('info', tag, ...) end,
        debug  = function(...) out('debug', tag, ...) end,
    }
end

return M
