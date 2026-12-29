local theme = require("config.theme")
local cell = require("components.cell")
local button = require("modules.bar.button")
local tooltip = require("components.tooltip")

local SLOT = "keyboard_layout"

-- "EN" from the engine's short name, else the first two letters of the layout's display name.
local function layout_short(keyboard)
    local short = keyboard.active_layout_short or keyboard.active_layout:gsub("[^%a]", ""):sub(1, 2)
    return (short or "?"):upper()
end

local function next_layout()
    local keyboard = mantle.keyboard:get()
    if keyboard == nil or keyboard.layout_count < 2 then
        return
    end
    mantle.keyboard:switch_layout((keyboard.active_layout_index + 1) % keyboard.layout_count)
end

local caps = mantle.keyboard:map(function(keyboard) return keyboard.caps_lock end, false)

return {
    indicator = button.new {
        slot = SLOT,
        name = "Keyboard layout",
        content = { cell(mantle.keyboard:map(layout_short, "?"), theme.FG, theme.font.sm, { align_v = "center" }) },
        dot = caps,
        on = { left = next_layout, right = next_layout },
        -- One configured layout has nothing to switch to.
        visible = mantle.keyboard:map(function(keyboard) return keyboard.layout_count >= 2 end, false),
    },
    tooltips = { tooltip {
        slot = SLOT,
        text = mantle.keyboard:map(function(keyboard)
            return keyboard.active_layout ~= "" and keyboard.active_layout or "Unknown layout"
        end, ""),
        detail = caps:map(function(on) return (on and "Caps Lock is on\n" or "") .. "Click to change" end),
    } },
}
