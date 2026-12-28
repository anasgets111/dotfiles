-- A radio drawn as one control: an outlined bar whose segments are the options, the chosen one
-- filled. Eight loose tiles read as eight buttons; one bar reads as one setting with eight positions.
-- The bar's rounded clip cuts the end segments, so segments themselves are square.
local theme = require("config.theme")
local util = require("lib.util")
local switch = require("components.switch")

---@class SegmentedOpts
---@field slot string A `hover` prefix unique to this control; each segment appends its value.
---@field options any[]|Signal The values, in bar order.
---@field value Signal The chosen value.
---@field labels? table<any, string> The text of each value.
---@field format? fun(value: any): string The text of a value, where no fixed table holds it. Default `tostring`.
---@field swatch? boolean The values are colours, each drawn as a chip instead of text.
---@field on_select fun(value: any)
---@field width? Length
---@field height? integer Default `theme.control.md`.
---@field font_size? integer Default `theme.font.xs`.
---@field tone? "subtle"
---@field visible? boolean|Bound

---@param opts SegmentedOpts
return function(opts)
    local labels = opts.labels
    local format = labels and function(value) return labels[value] end or opts.format or tostring
    local function segment(value)
        local chosen = util.is(opts.value, value)
        local node, label = switch(chosen, opts.slot .. "-" .. tostring(value), function()
            opts.on_select(value)
        end, {
            width = "fill",
            height = "fill",
            border = false,
            rest = theme.CLEAR,
        })
        if opts.swatch then
            -- The chosen chip fills its segment; the rest sit inset.
            node.padding = util.choose(chosen, 0, theme.spacing.xs)
            node.animate.padding = theme.animation_fast_ms
            node.children = { rect {
                width = "fill",
                height = "fill",
                radius = util.choose(chosen, 0, theme.radius.sm),
                animate = { radius = theme.animation_fast_ms },
                background = value,
            } }
        else
            node.children = { label(format(value), opts.font_size or theme.font.xs) }
        end
        return rect(node)
    end

    -- Hairlines between segments, none at the ends: the bar's ring closes those.
    local children = util.lift(opts.options, function(values)
        local out = {}
        for index, value in ipairs(values) do
            if index > 1 then
                out[#out + 1] = rect { width = theme.border_width, height = "fill", background = theme.GLASS_BORDER }
            end
            out[#out + 1] = segment(value)
        end
        return out
    end)
    return row {
        width = opts.width or "fill",
        height = opts.height or theme.control.md,
        align_v = "center",
        visible = opts.visible,
        radius = theme.radius.md,
        clip = "rounded",
        background = opts.tone == "subtle" and theme.GLASS_CONTROL_SUBTLE or theme.GLASS_CONTENT,
        border_width = theme.border_width,
        border_color = opts.tone == "subtle" and theme.BORDER_SUBTLE or theme.GLASS_BORDER,
        children = children,
    }
end
