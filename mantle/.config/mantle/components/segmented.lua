-- A radio drawn as one control: a bar of equal segments, whose plate slides to the chosen one.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")

---@class SegmentedOpts
---@field slot string A `hover` prefix unique to this control; each segment appends its value.
---@field options any[]|Signal The values, in bar order.
---@field value Signal The chosen value; one outside `options` hides the plate.
---@field labels? table<any, string> The text of each value.
---@field format? fun(value: any): string The text of a value, where no fixed table holds it. Default `tostring`.
---@field on_select fun(value: any)
---@field width? Length
---@field hug? boolean Segments as wide as their words, for tabs of unlike names. With `width`, the last takes what they leave. Default equal shares of `width`.
---@field height? integer Default `theme.control.md`.
---@field font_size? integer Default `theme.font.sm`.
---@field background? Color Default `theme.FILL`; `theme.WELL` on a card.
---@field visible? boolean|Bound

local INSET = theme.spacing.xs

---@param opts SegmentedOpts
return function(opts)
    local labels = opts.labels
    local format = labels and function(value) return labels[value] end or opts.format or tostring
    local filled = opts.width or not opts.hug and "fill" or nil
    local function segment(value, last)
        local chosen = util.is(opts.value, value)
        local hovered = hover(opts.slot .. "-" .. tostring(value))
        return rect {
            width = (not opts.hug or last and filled) and "fill" or nil,
            height = "fill",
            padding = opts.hug and { left = theme.spacing.sm + INSET / 2, right = theme.spacing.sm + INSET / 2 } or nil,
            geometry = opts.hug and geometry(opts.slot .. "-at-" .. tostring(value)) or nil,
            hover = hovered,
            on_click = util.on_left(function() opts.on_select(value) end),
            children = { cell(format(value), computed({ chosen, hovered }, function(on, hot)
                return on and theme.ACCENT or hot and theme.FG or theme.DIM
            end), opts.font_size or theme.font.sm, {
                bold = chosen, width = "fill", align = "center", align_v = "center", animate = { foreground = theme.motion.hover },
            }),
                -- An unseen bold copy holds the width, so turning bold pushes no neighbour.
                opts.hug and cell(format(value), theme.CLEAR, opts.font_size or theme.font.sm, { bold = true }) or nil },
        }
    end

    local place = computed({ opts.options, opts.value }, function(values, value)
        for index, option in ipairs(values) do
            if option == value then return { at = index - 1, count = #values } end
        end
        return { at = 0, count = math.max(1, #values), none = true }
    end)
    -- The segments fill the bar, each up to the middle of the gap beside it; only the plate keeps the inset.
    -- Percentages of the bar and one gap, so each segment's share holds its own gap and nothing is measured.
    local plate = row {
        width = "fill",
        height = "fill",
        padding = { left = INSET, top = INSET, bottom = INSET },
        children = {
            rect {
                width = place:map(function(now) return util.percent(now.at / now.count) end),
                animate = { width = theme.motion.plate },
            },
            rect {
                width = place:map(function(now) return util.percent(1 / now.count) end),
                height = "fill",
                padding = { right = INSET },
                opacity = place:map(function(now) return now.none and 0 or 1 end),
                children = { rect {
                    width = "fill", height = "fill", radius = theme.radius.sm, background = theme.ACCENT_LIGHT,
                } },
            },
        },
    }
    local bar = opts.hug and geometry(opts.slot .. "-bar") or nil
    if bar then
        local at = computed({ bar, opts.value }, function(box, value)
            local own = geometry(opts.slot .. "-at-" .. tostring(value)):get()
            return { x = own.x - box.x + INSET / 2, width = math.max(0, own.width - INSET) }
        end)
        plate = rect {
            -- Hidden until it is measured, or it would fly in from the corner.
            visible = at:map(function(now) return now.width > 0 end),
            margin = { top = INSET, bottom = INSET },
            translate = at:map(function(now) return { x = now.x } end),
            width = at:map(function(now) return now.width end),
            height = "fill",
            radius = theme.radius.sm,
            background = theme.ACCENT_LIGHT,
            animate = { translate = theme.motion.plate, width = theme.motion.plate },
        }
    end
    return rect {
        geometry = bar,
        width = filled,
        height = opts.height or theme.control.md,
        align_v = "center",
        visible = opts.visible,
        radius = theme.radius.md,
        background = opts.background or theme.FILL,
        children = {
            plate,
            row {
                width = filled and "fill", height = "fill", homogeneous = not opts.hug,
                padding = { left = INSET / 2, right = INSET / 2 },
                children = util.lift(opts.options, function(values)
                    return util.map(values, function(value) return segment(value, value == values[#values]) end)
                end),
            },
        },
    }
end
