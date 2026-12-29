-- A bar button: a glyph, or `content`, on a pill that lights under the pointer, clickable over the bar's
-- whole height. Buttons whose panel or window is open share one plate, which slides between them.
local theme = require("config.theme")
local util = require("lib.util")
local glyph = require("components.glyph")
local swap = require("components.swap")
local spinner = require("components.spinner")

local M = {}

local openable = {}

local function rect_of(slot, output) return geometry("bar-" .. slot .. "-" .. output) end

--- The rect the plate takes while `open` is true. Screens differ in width, so each has its own: bind what the
--- returned function gives for an output as the `geometry` of what the plate lights there.
---@param slot string
---@param open Signal<boolean>
---@param drawn_on? fun(output: string): Signal<boolean> Whether that screen has room for it.
---@return fun(output: string): Signal<Rect>
function M.place(slot, open, drawn_on)
    openable[#openable + 1] = { slot = slot, open = open, drawn_on = drawn_on }
    return function(output) return rect_of(slot, output) end
end

---@class BarButtonOpts
---@field slot string Its `hover` slot, which a tooltip hangs from.
---@field name string|Bound What a screen reader says.
---@field glyph? string|Bound A `config/icons.lua` glyph.
---@field filled? boolean|Signal<boolean>
---@field color? Color|Bound Default `theme.FG`.
---@field content? Node[] In place of `glyph`.
---@field on? table<string, fun(rect: Rect)> A handler per mouse button.
---@field on_wheel? fun(rect: Rect, notches: number)
---@field open? Signal<boolean> Its panel or window is on show.
---@field width? integer|Bound Eased, and cuts what does not fit. Default: its content, at least `theme.bar_button_width`.
---@field geometry? Signal
---@field visible? Signal<boolean> A glyph's button grows in and out.
---@field spinning? Signal<boolean> Turns the refresh glyph in its place.
---@field dot? Signal<boolean> A peach dot at its corner: something here waits for you.

--- With `open`, a function that makes the button for one output; else the button.
---@param opts BarButtonOpts
---@return Node|fun(output: string): Node
function M.new(opts)
    local hovered = hover(opts.slot)
    local place = opts.open and M.place(opts.slot, opts.open)
    -- The plate is the ground of an open one.
    local lit = place and computed({ hovered, opts.open }, function(hot, open) return hot and not open end) or hovered
    local color = opts.color or theme.FG
    local children = opts.content
    if not children then
        local axes = util.choose(opts.filled or false, theme.symbol_axes.filled, theme.symbol_axes.outline)
        local picture = swap(opts.glyph, function(shown)
            return glyph(shown, color, theme.icon.md, { align = "center", align_v = "center", font_variations = axes })
        end, { width = theme.icon.md, height = theme.icon.md, align_v = "center" })
        if opts.spinning then
            picture.visible = util.choose(opts.spinning, false, true)
        end
        children = { picture, opts.spinning and spinner(opts.spinning, theme.icon.md, color) or nil }
    end
    local face = {
        width = opts.width,
        min_width = not opts.width and theme.bar_button_width or nil,
        height = theme.bar_button_height,
        align_h = opts.content and opts.width and "start" or "center",
        align_v = "center",
        clip = opts.width and "rounded" or nil,
        padding = opts.content and { left = theme.spacing.xs + 1, right = theme.spacing.xs + 1 } or nil,
        spacing = theme.spacing.xs,
        radius = theme.bar_button_height / 2,
        background = util.choose(lit, theme.FILL_HOVER, theme.CLEAR),
        animate = { background = theme.motion.hover, width = theme.animation_ms },
        children = children,
    }
    local dot = opts.dot and rect {
        width = theme.spacing.sm,
        height = theme.spacing.sm,
        radius = theme.spacing.sm / 2,
        align_h = "end",
        margin = { top = 1, right = 1 },
        background = theme.PEACH,
        visible = opts.dot,
    }
    local grows = opts.glyph and opts.visible
    -- Out here: a `linger` made while a surface builds would rebuild it on each change.
    local kept = grows and util.linger(opts.visible, theme.animation_ms)
    local function build(output)
        local node = rect {
            height = "fill",
            align_v = "center",
            geometry = opts.geometry,
            hover = hovered,
            accessible_name = opts.name,
            visible = not grows and opts.visible or nil,
            on_wheel = opts.on_wheel,
            on_click = opts.on and function(rect_, mouse_button)
                local handler = opts.on[mouse_button]
                if handler then handler(rect_) end
            end or nil,
            children = { rect { align_v = "center", children = {
                row(util.with(face, "geometry", place and place(output))), dot,
            } } },
        }
        if not grows then return node end
        return rect {
            width = util.choose(opts.visible, theme.bar_button_width, 0),
            height = "fill",
            clip = "box",
            opacity = util.choose(opts.visible, 1, 0),
            visible = kept,
            animate = { width = theme.animation_ms, opacity = theme.animation_ms },
            children = { node },
        }
    end
    if place then return build end
    return build()
end

--- One output's plate, for the bottom of its bar's stack. Call it once every button is made.
---@param output string
function M.plate(output)
    local slots, order = {}, {}
    for index, item in ipairs(openable) do slots[index], order[item.slot] = item.slot, index end
    local open_slot = computed(util.map(openable, function(item)
        return item.drawn_on and computed({ item.open, item.drawn_on(output) }, function(open, drawn)
            return open and drawn
        end) or item.open
    end), function(...)
        for index, open in ipairs({ ... }) do
            if open then return slots[index] end
        end
        return ""
    end)
    local place = util.hold(open_slot:map(function(slot)
        local rect_ = slot ~= "" and rect_of(slot, output):get()
        return rect_ and rect_.width > 0 and rect_ or nil
    end), { x = 0, y = 0, width = 0, height = 0 })
    -- A capsule's own ground lies over it, so it takes a stronger colour to look the same in there. Between two
    -- capsules, and under the centre, nothing does.
    local bare, covered = theme.ACCENT_MEDIUM, theme.with_opacity(theme.ACCENT, 0.875)
    local function ground(slot) return slot == "media" and bare or covered end
    local plate = rect {
        id = "plate",
        width = place:map(function(rect_) return rect_.width end),
        height = place:map(function(rect_) return rect_.height end),
        translate = place:map(function(rect_) return { x = rect_.x, y = rect_.y } end),
        radius = theme.bar_button_height / 2,
        background = open_slot:map(ground),
        opacity = 1,
        animate = open_slot:map(function(slot)
            return {
                width = theme.motion.resize,
                translate = theme.motion.resize,
                background = {
                    duration = theme.motion.resize.duration,
                    run = order[slot] or 0,
                    keyframes = { bare, { value = bare, duration = 120 }, ground(slot) },
                },
                opacity = { duration = theme.animation_ms, from = 0 },
                exit = { duration = theme.animation_ms, opacity = 0 },
            }
        end),
    }
    -- A new one each time something opens, so it fades in under its button instead of flying there.
    return rect {
        width = "fill",
        height = "fill",
        hittable = false,
        children = computed({ open_slot, place }, function(slot, rect_)
            return slot ~= "" and rect_.width > 0 and { plate } or {}
        end),
    }
end

return M
