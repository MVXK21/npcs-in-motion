-- Points of interest: which objects in an interior are worth walking up to.
-- Matched on lowercase record id (and model path as a fallback).

local M = {}

-- Checked first: anything matching these is never a point of interest.
-- Sitting furniture and beds belong to Sit Down Please; architecture and
-- clutter make poor destinations.
M.EXCLUDE = {
    'door', 'chair', 'stool', 'bench', 'bed', 'hammock', 'rug', 'carpet', 'mat_',
    'wall', 'floor', 'ceil', 'pillar', 'column', 'beam', 'stair', 'ramp', 'step',
    'window', 'light', 'lamp', 'candle', 'lantern', 'torch', 'banner', 'tapestry',
    'web', 'cobweb', 'crate', 'sack', 'basket', 'trapdoor', 'ladder', 'railing',
    'barrel_lid', 'blocker', 'collision', 'marker', 'invisible',
}

-- kind -> substrings. Order matters: the first kind that matches wins.
M.KINDS = {
    { kind = 'hearth', weight = 3, match = { 'fireplace', 'hearth', 'firepit', 'fire_pit', 'brazier', 'stove', 'oven', 'forge', 'cookpot', 'cauldron' } },
    { kind = 'bar',    weight = 3, match = { 'counter', 'bar_', '_bar' } },
    { kind = 'table',  weight = 3, match = { 'table', 'desk' } },
    { kind = 'shelf',  weight = 2, match = { 'shelf', 'shelves', 'bookcase', 'display', 'rack', 'cabinet', 'cupboard', 'closet', 'dresser', 'wardrobe' } },
    { kind = 'keg',    weight = 1, match = { 'keg', 'barrel', 'cask' } },
    { kind = 'altar',  weight = 2, match = { 'altar', 'shrine', 'statue' } },
}

local function anyIn(s, list)
    for _, p in ipairs(list) do
        if s:find(p, 1, true) then return true end
    end
    return false
end

-- Returns kind, weight for an object id/model, or nil.
function M.classify(id, model)
    id = (id or ''):lower()
    model = (model or ''):lower()
    if anyIn(id, M.EXCLUDE) then return nil end
    if id:find('barrel', 1, true) and not id:find('keg', 1, true) then
        -- barrels are fine as kegs, but "bar_" must not catch them
        return 'keg', 1
    end
    for _, k in ipairs(M.KINDS) do
        if anyIn(id, k.match) then return k.kind, k.weight end
    end
    if model ~= '' and not anyIn(model, M.EXCLUDE) then
        for _, k in ipairs(M.KINDS) do
            if anyIn(model, k.match) then return k.kind, k.weight end
        end
    end
    return nil
end

return M
