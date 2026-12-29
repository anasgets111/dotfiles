local theme = require("config.theme")
local cell = require("components.cell")
local reveal = require("components.reveal")
local util = require("lib.util")

---@class InputOpts
---@field field Node The `textfield` node.
---@field error? Signal Error text, eased in below the field. Empty means no error. Needs `slot`.
---@field slot? string
---@field invalid? Signal<boolean> The red state alone, for a message shown elsewhere.
---@field visible? boolean|Bound
---@field active? Signal<boolean> When the field shows its ring; without it, always, since most fields here take the keyboard as they appear.
---@field height? integer Default one row.

---@param opts InputOpts
return function(opts)
    local field, error = opts.field, opts.error
    field.width = field.width or "fill"
    field.align_v = field.align_v or "center"
    field.font_size = field.font_size or theme.font.sm
    field.foreground = field.foreground or theme.FG
    field.placeholder_color = field.placeholder_color or theme.DIM
    field.focus_ring = false
    local bad = opts.invalid or error and util.shown_when(error, function(message) return message ~= "" end) or false
    local box = rect {
        width = "fill",
        height = opts.height or theme.control.lg,
        visible = not error and opts.visible or nil,
        background = util.choose(bad, theme.RED_FILL, theme.WELL),
        radius = theme.radius.md,
        ring = computed({ bad, opts.active or true }, function(wrong, lit)
            -- Inside the edge, where no fold or list cuts it.
            return {
                width = lit and theme.border_width_medium or 0,
                offset = -theme.border_width_medium,
                color = wrong and theme.RED or theme.ACCENT,
            }
        end),
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        animate = { background = theme.motion.hover },
        children = { field },
    }
    if not error then return box end
    -- Held, so it folds away with its words.
    return reveal(box, cell(util.hold(error), theme.RED, theme.font.xs, { width = "fill", wrap = "word", max_lines = 2 }),
        bad --[[@as Signal<boolean>]], { slot = assert(opts.slot, "input error needs a slot"), visible = opts.visible })
end
