-- The one open list of choices in the Settings window, over whatever button opened it. A child of the window,
-- so it needs no surface of its own.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")

local M = {}

local WIDTH = theme.tile_tall + theme.control.sm
local PADDING = theme.spacing.xs
local VISIBLE = 11

-- `{ title?, options, labels, value, at, x, y }`, kept through the fade. Functions cannot live in a state.
local menu = state("settings_menu", { options = {}, labels = {}, at = 1, x = 0, y = 0 })
local open = state("settings_menu_open", false)
local shown = util.linger(open, theme.motion.tooltip_close)
local on_select = function(_) end
local list_scroll = scroll("settings_menu")
local window = geometry("settings-window")
-- A click here leaves no control with the keyboard.
local search = focus_target("settings_search")

M.window = window

---@class SettingsMenu
---@field title? string
---@field options any[]
---@field format? fun(value: any): string
---@field value any The one ticked.
---@field on_select fun(value: any)
---@field align? "end" Its right edge on the button's.

---@param rect Rect The button's, as `on_click` gives it.
---@param opts SettingsMenu
function M.open(rect, opts)
    local frame = window:get()
    local height = math.min(#opts.options, VISIBLE) * theme.control.md + 2 * PADDING
        + (opts.title and theme.control.xs or 0)
    -- Under the button, else over it, else beside it, so the button and its value stay in sight.
    local x, y = rect.x - frame.x, rect.y + rect.height + PADDING - frame.y
    if opts.align == "end" then x = x + rect.width - WIDTH end
    if y + height + PADDING > frame.height then
        y = rect.y - PADDING - height - frame.y
        if y < PADDING then
            y = math.min(rect.y - frame.y, frame.height - height - PADDING)
            x = rect.x + rect.width + PADDING - frame.x
            if x + WIDTH + PADDING > frame.width then x = rect.x - PADDING - WIDTH - frame.x end
        end
    end
    local at = 1
    for index, value in ipairs(opts.options) do
        if value == opts.value then at = index end
    end
    on_select = opts.on_select
    menu:set({
        title = opts.title,
        options = opts.options,
        labels = util.map(opts.options, opts.format or tostring),
        value = opts.value,
        at = at,
        x = math.max(PADDING, math.min(x, frame.width - WIDTH - PADDING)),
        y = math.max(PADDING, y),
    })
    open:set(true)
    list_scroll:scroll_to((at - VISIBLE + 1) * theme.control.md)
end

--- Whether there was one to close.
function M.close()
    local was = open:get()
    open:set(false)
    return was
end

local function pick(value)
    open:set(false)
    on_select(value)
end

local STEPS = { Up = -1, Down = 1 }

--- Takes the arrows and Enter while open.
---@param name string
function M.key(name)
    local held = menu:get()
    if not open:get() then
        return false
    elseif name == "Return" or name == "KP_Enter" then
        pick(held.options[held.at])
    elseif STEPS[name] then
        local at = math.max(1, math.min(#held.options, held.at + STEPS[name]))
        menu:set(util.with(held, "at", at))
        list_scroll:reveal(at)
    end
    return true
end

local current = menu:map(function(held) return held.at end)

local function choice(item)
    local hot = util.is(current, item.index)
    local ink = item.chosen and theme.ACCENT or theme.FG
    return row {
        width = "fill",
        height = theme.control.md,
        padding = { left = theme.spacing.sm, right = theme.spacing.sm },
        radius = theme.radius.sm,
        align_v = "center",
        spacing = theme.spacing.sm,
        hover = hover("settings-menu-" .. item.index),
        on_hover = function(inside)
            if inside then menu:set(util.with(menu:get(), "at", item.index)) end
        end,
        background = util.choose(hot, theme.FILL_HOVER, theme.CLEAR),
        on_click = util.on_left(function()
            pick(item.value)
            search:request()
        end),
        children = {
            cell(item.label, ink, theme.font.sm, { width = "fill", align_v = "center" }),
            item.chosen and glyph(icons.check, ink, theme.icon.sm, { align_v = "center" }) or nil,
        },
    }
end

---@return Node
function M.node()
    return rect {
        width = "fill",
        height = "fill",
        visible = shown,
        hittable = open,
        cursor = "default",
        on_click = function()
            M.close()
            search:request()
        end,
        children = { column {
            width = WIDTH,
            margin = menu:map(function(held) return { left = held.x, top = held.y } end),
            padding = PADDING,
            radius = theme.radius.md,
            background = theme.POP,
            shadows = { { color = theme.with_opacity(theme.CRUST, 0.6), blur = theme.spacing.xl, offset = { x = 0, y = theme.spacing.sm } } },
            on_click = function() end,
            cursor = "default",
            opacity = util.choose(open, 1, 0),
            animate = { opacity = {
                duration = util.choose(open, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
            } },
            children = {
                rect {
                    width = "fill",
                    height = theme.control.xs,
                    padding = { left = theme.spacing.sm },
                    visible = menu:map(function(held) return held.title ~= nil end),
                    children = { cell(menu:map(function(held) return held.title or "" end), theme.DIM, theme.font.xs,
                        { align_v = "center" }) },
                },
                list {
                    width = "fill",
                    max_height = VISIBLE * theme.control.md,
                    scroll = list_scroll,
                    items = menu:map(function(held)
                        local items = {}
                        for index, value in ipairs(held.options) do
                            items[index] = {
                                index = index,
                                value = value,
                                label = held.labels[index],
                                chosen = value ==
                                    held.value
                            }
                        end
                        return items
                    end),
                    key = function(item) return item.index .. item.label .. tostring(item.chosen) end,
                    each = choice,
                },
            },
        } },
    }
end

return M
