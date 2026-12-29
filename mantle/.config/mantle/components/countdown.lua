-- What runs by itself in a few seconds: red that drains, a click to run it now, and Cancel. The caller owns
-- the clock and must stop it on Escape and when the panel closes.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local action_button = require("components.action_button")

local DRAIN = { width = { duration = 1000, easing = "linear", from = "100%" } }

---@class CountdownOpts
---@field slot string Also names the hover of the red part.
---@field icon string|Bound
---@field label string|Bound The words before the number, such as "Restarting in".
---@field seconds Signal<integer> What is left.
---@field total integer
---@field on_now fun()
---@field on_cancel fun()
---@field size? "tall"|"hero"|"row" "tall" is as tall as the tiles it stands in for, "hero" as a search's best match, "row" keeps the icon and the words of the `panel_row` it stands in for. Default one row.
---@field visible? boolean|Bound

---@param opts CountdownOpts
return function(opts)
    local tall, hero = opts.size == "tall", opts.size == "hero"
    local height = hero and theme.top_result_height or tall and theme.tile_height or theme.control.lg
    local size = hero and theme.font.xl or tall and theme.font.md or theme.font.sm
    local words = computed({ opts.label, opts.seconds }, function(label, seconds) return label .. " " .. seconds end)
    return row {
        width = "fill",
        spacing = theme.spacing.sm,
        visible = opts.visible,
        children = {
            rect {
                width = "fill",
                height = height,
                radius = theme.radius.md,
                clip = "rounded",
                background = theme.with_opacity(theme.RED, 0.18),
                hover = hover(opts.slot),
                on_click = util.on_left(opts.on_now),
                children = {
                    -- Heads for where this second ends, so it never stands still.
                    rect {
                        width = opts.seconds:map(function(seconds) return util.percent((seconds - 1) / opts.total) end),
                        height = "fill",
                        background = theme.with_opacity(theme.RED, 0.3),
                        animate = DRAIN,
                    },
                    row {
                        width = "fill",
                        height = "fill",
                        align_v = "center",
                        padding = { left = tall and theme.spacing.lg or theme.spacing.md, right = theme.spacing.md },
                        spacing = hero and theme.spacing.lg or tall and theme.spacing.md or theme.spacing.sm,
                        children = {
                            glyph(opts.icon, theme.RED, hero and theme.icon.xxl or theme.icon.lg,
                                { align_v = "center", width = hero and theme.launcher_icon or opts.size == "row" and theme.icon.lg + theme.spacing.xs or nil }),
                            cell(words, theme.FG, size, { bold = true, width = "fill", align_v = "center" }),
                        },
                    },
                },
            },
            action_button("Cancel", opts.on_cancel, opts.slot .. "-cancel", { height = height }),
        },
    }
end
