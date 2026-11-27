-- The full text behind the bar's red circle: the tooltip carries the first line, this scrolls the
-- traceback. A modal because those paths outgrow the panel host's 340px card.
local theme = require("config.theme")
local icons = require("config.icons")
local cell = require("components.cell")
local panel_card = require("components.panel_card")
local panel_header = require("components.panel_header")
local panel_action_icon = require("components.panel_action_icon")
local modal = require("components.modal")
local ui_state = require("lib.ui_state")
local error_log = require("lib.rescue")

local KIND = "rescue"

-- The error is fixed once a reload applies, so the card has nothing left to show.
mantle.rescue:on_change(function(rescue)
    if not (rescue and rescue.error_log ~= "") then
        ui_state.close_modal(KIND)
    end
end)

local header = panel_header {
    title = "Configuration error",
    subtitle = "Still painting the last scene that loaded",
    icon = icons.warning,
    accent = theme.RED,
    title_size = theme.font.xl,
    subtitle_size = theme.font.sm,
    trailing = {
        -- Nothing is selectable. `detach`: `wl-copy` owns the selection while it lives.
        panel_action_icon(icons.copy, function()
            process.detach("wl-copy", { error_log:get() })
        end, { slot = "rescue-copy" }),
    },
    close_slot = "rescue-close",
    on_close = function()
        ui_state.close_modal(KIND)
    end,
}

-- One entry per line, not one wrapped block: a traceback's indentation is its structure, and Lua
-- indents it with tabs, which a shaper advances by rather than aligning to.
local log_scroll = scroll("rescue_log")
local log = list {
    width = "fill",
    max_height = theme.rescue_log_height,
    scroll = log_scroll,
    animate = { scroll = theme.scroll_ease },
    items = error_log:map(function(text)
        local lines = {}
        local index = 0
        for line in text:gmatch("[^\n]+") do
            index = index + 1
            lines[index] = { id = tostring(index), text = (line:gsub("\t", "    ")) }
        end
        return lines
    end),
    key = function(entry)
        return entry.id
    end,
    each = function(entry)
        return cell(entry.text, theme.FG, theme.font.xs, { width = "fill", wrap = "word", max_lines = 4 })
    end,
}

return modal({
    kind = KIND,
    reset_on_close = { log_scroll },
    card = panel_card({
        header,
        panel_card({ log }, { width = "fill", outlined = true }),
    }, {
        width = theme.rescue_modal_width,
        tone = "dialog",
    }),
})
