-- The one floating list of choices, such as an output or a player. It hangs from what opened it, over
-- everything, and goes away on a choice, an outside click, Escape or its opener. `menu.popup` is its surface.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local glyph = require("components.glyph")

local M = {}

local open = state("menu_open", false)
local anchor = state("menu_anchor", { x = 0, y = 0, width = 1, height = 1 })
-- Bumped on each opening, since `current` holds functions, which a state cannot.
local turn = state("menu_turn", 0)

---@class MenuOption
---@field label string
---@field icon? string A glyph before the label.
---@field detail? string Dim words at the right edge.
---@field active? boolean
---@field run fun()

---@type { id: string, title?: string, options: MenuOption[] }?
local current = nil

M.is_open = open

function M.close()
    open:set(false)
end

--- Opens under `rect`, the opener's own from `on_click`, or closes when `opts.id` is already open.
---@param rect Rect
---@param opts { id: string, title?: string, options: MenuOption[] }
function M.toggle(rect, opts)
    if open:get() and current and current.id == opts.id then
        return M.close()
    end
    current = opts
    anchor:set({ x = rect.x, y = rect.y, width = rect.width, height = rect.height })
    turn:set(turn:get() + 1)
    open:set(true)
end

ui_state.panel_open:on_change(M.close)
ui_state.panel_kind:on_change(M.close)

local function option_row(option, index)
    local hovered = hover("menu-option-" .. index)
    local ink = option.active and theme.ACCENT or theme.FG
    return row {
        width = "fill",
        height = theme.control.md,
        padding = { left = theme.spacing.sm, right = theme.spacing.sm },
        spacing = theme.spacing.sm,
        align_v = "center",
        radius = theme.radius.sm,
        hover = hovered,
        background = util.choose(hovered, theme.FILL_HOVER, theme.CLEAR),
        animate = { background = theme.motion.hover },
        accessible_name = option.label,
        on_click = util.on_left(function()
            M.close()
            if not option.active then option.run() end
        end),
        children = util.filter({
            option.icon and glyph(option.icon, ink, theme.icon.lg, { align_v = "center" }) or false,
            cell(option.label, ink, theme.font.sm, { width = "fill", align_v = "center" }),
            -- "Built-in" beside "Built-in mic" says nothing.
            option.detail and not option.label:find(option.detail, 1, true)
            and cell(option.detail, theme.DIM, theme.font.xs, { align_v = "center" }) or false,
            option.active and glyph(icons.check, ink, theme.icon.sm, { align_v = "center" }) or false,
        }, function(child) return child end),
    }
end

-- A reload keeps the state but not `current`.
local shown = open:map(function(on) return on and current ~= nil end)

M.popup = popup {
    id = "menu",
    parent = "bar",
    anchor_rect = anchor,
    anchor = "bottom_right",
    gravity = "bottom_left",
    offset = { x = 0, y = theme.spacing.xs },
    visible = util.linger(shown, theme.motion.tooltip_close),
    on_dismiss = M.close,
    on_escape = M.close,
    width = anchor:map(function(rect) return math.max(rect.width, theme.menu_width) end),
    child = column {
        width = "fill",
        padding = theme.spacing.xs,
        radius = theme.radius.md,
        background = theme.POP,
        opacity = util.choose(shown, 1, 0),
        animate = { opacity = {
            duration = util.choose(shown, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
        } },
        children = turn:map(function()
            if not current then return {} end
            local rows = {}
            for index, option in ipairs(current.options) do rows[index] = option_row(option, index) end
            if current.title then
                table.insert(rows, 1, rect {
                    padding = {
                        left = theme.spacing.sm, right = theme.spacing.sm, top = theme.spacing.xs, bottom = theme.spacing.xs,
                    },
                    children = { cell(current.title, theme.DIM, theme.font.xs) },
                })
            end
            return rows
        end),
    },
}

return M
