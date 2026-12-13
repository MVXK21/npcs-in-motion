-- Living NPCs: player script (M0 skeleton). Shows global-script messages in the
-- console and on screen.

local ui = require('openmw.ui')

local function onPrint(text)
    ui.printToConsole('[LivingNPCs] ' .. tostring(text), ui.CONSOLE_COLOR.Info)
end

return {
    eventHandlers = {
        LivingNPCs_Print = onPrint,
    },
}
