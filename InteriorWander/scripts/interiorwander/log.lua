-- Logging for Interior Wander. Lines go to openmw.log with a "[InteriorWander]" prefix,
-- so they can be found with: findstr /C:"[InteriorWander]" openmw.log

local M = {}

local LEVELS = { error = 1, warn = 2, info = 3, debug = 4 }
local current = LEVELS.debug   -- M0: verbose; becomes a setting later

local function out(level, tag, ...)
    if LEVELS[level] > current then return end
    local parts = {}
    for i = 1, select('#', ...) do
        parts[#parts + 1] = tostring((select(i, ...)))
    end
    print(string.format('[InteriorWander] %-5s %s: %s', level:upper(), tag, table.concat(parts, ' ')))
end

function M.new(tag)
    return {
        error = function(...) out('error', tag, ...) end,
        warn  = function(...) out('warn', tag, ...) end,
        info  = function(...) out('info', tag, ...) end,
        debug = function(...) out('debug', tag, ...) end,
    }
end

function M.setLevel(name)
    current = LEVELS[name] or current
end

return M
