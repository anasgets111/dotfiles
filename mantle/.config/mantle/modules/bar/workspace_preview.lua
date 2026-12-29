-- The card of windows, as live pictures or as names where the compositor gives none, under a hovered workspace or special workspace circle. It stays
-- while the pointer is on it, and a click on a picture focuses that window.
local theme = require("config.theme")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local panel_card = require("components.panel_card")
local window_tile = require("components.window_tile")

local SLOT = "workspace_preview"
local COLUMNS = 4
-- Gives the pointer time to cross from the circle to the card.
local HOLD_MS = 120

local M = {}

--- Set once the pointer moves over the expanded strip, which slides circles under a still one.
M.awake = state("workspace_strip_awake", false)

-- The hovered circle's hover slot, `"workspace-<id>"` or `"special-<name>"`, else `""`. Read from the
-- hover signals, since `on_hover` stays silent when the expanding strip slides a circle under a still pointer.
local pointed = mantle.workspaces:map(function(workspaces)
    for _, output in ipairs(workspaces.outputs) do
        for _, workspace in ipairs(output.workspaces) do
            local name = "workspace-" .. workspace.id
            if hover(name):get() then return name end
        end
    end
    for _, special in ipairs(workspaces.special or {}) do
        local name = "special-" .. special.name
        if hover(name):get() then return name end
    end
    return ""
end, "")
local dismissed = state("workspace_preview_dismissed", false)
local slot = util.hold(pointed)
local card_hover = hover(SLOT)
pointed:on_change(function(name)
    if name ~= "" then dismissed:set(false) end
end)

--- Closes the card until another circle is hovered.
function M.dismiss()
    dismissed:set(true)
end

---@type Signal<{ title: string, windows: WindowEntry[] }>
local content = computed({ slot, mantle.windows, mantle.workspaces }, function(name, open, workspaces)
    local special = name:match("^special%-(.+)")
    local id = name:match("^workspace%-(.+)")
    if special then
        -- Hyprland windows on a special workspace carry no `workspace_id`; only its latest one is named.
        local entry = util.find(workspaces.special or {}, function(item) return item.name == special end)
        local short = special:gsub("^special:?", "")
        return {
            title = short ~= "" and util.humanize(short) or "Special workspace",
            windows = util.filter(open.windows, function(window)
                return entry ~= nil and window.id == entry.window_id
            end),
        }
    end
    local title = ""
    for _, output in ipairs(workspaces.outputs) do
        for _, workspace in ipairs(output.workspaces) do
            if workspace.id == id then
                title = workspace.name or tostring(workspace.number)
            end
        end
    end
    return {
        title = title:match("^%d+$") and "Workspace " .. title or title,
        windows = util.filter(open.windows, function(window) return window.workspace_id == id end),
    }
end, { title = "", windows = {} })

local wanted = computed({ pointed, card_hover, M.awake }, function(name, on_card, awake)
    return on_card or name:match("^special%-") ~= nil or name ~= "" and awake
end)
local shown = computed({ delay(wanted, HOLD_MS), dismissed, content, state("workspace_drag_from", nil),
    ui_state.panel_open, ui_state.active_modal }, function(held, closed, card, dragging, panel_open, modal)
    return held == true and not closed and dragging == nil and not panel_open and modal == ""
        and #card.windows > 0
end)

--- Keeps the strip expanded under an open card, so its circle does not shrink away.
M.holds_strip = computed({ shown, slot }, function(open, name)
    return open and name:match("^workspace%-") ~= nil
end)

---@param window WindowEntry
---@param width Length
local function button(window, width)
    local hovered = hover("workspace-preview-" .. window.id)
    return {
        width = width,
        hover = hovered,
        radius = theme.radius.md,
        background = util.choose(hovered, theme.FILL, theme.CLEAR),
        animate = { background = theme.animation_fast_ms },
        on_click = util.on_left(function()
            M.dismiss()
            mantle.windows:focus(window.id)
        end),
    }
end

---@param window WindowEntry
local function picture_tile(window)
    return window_tile.new(window, button(window, theme.preview_tile_width))
end

---@param window WindowEntry
local function name_row(window)
    local props = button(window, "fill")
    props.height = theme.control.md
    props.align_v = "center"
    props.spacing = theme.spacing.sm
    props.padding = { left = theme.spacing.sm, right = theme.spacing.sm }
    props.accessible_name = window.title ~= "" and window.title or window.app_id
    props.children = {
        icon { name = util.app_icon(window, "application-x-executable"), size = theme.icon.lg, align_v = "center" },
        cell(props.accessible_name, theme.FG, theme.font.sm, { max_width = theme.title_width, align_v = "center" }),
    }
    return row(props)
end

local title = cell(content:map(function(card) return card.title end), theme.FG, theme.font.sm, { bold = true })
-- Over what the tiles hold, which sits inside them.
title.margin = { left = theme.spacing.sm }

local card = panel_card({
    title,
    list {
        items = computed({ content, mantle.workspaces }, function(card, workspaces)
            local pictured = window_tile.pictured(workspaces)
            return util.map(util.chunk(card.windows, pictured and COLUMNS or 1), function(windows)
                return { windows = windows, pictured = pictured }
            end)
        end, {}),
        key = function(line) return line.windows[1].id end,
        each = function(line)
            if not line.pictured then return name_row(line.windows[1]) end
            return row { children = util.map(line.windows, picture_tile) }
        end,
    },
}, {
    opacity = util.choose(shown, 1, 0),
    animate = {
        opacity = {
            duration = util.choose(shown, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
        }
    },
    background = theme.GLASS,
    compositor_blur = true,
    radius = theme.radius.md,
    padding = theme.spacing.sm,
})
card.hover = card_hover

M.popup = popup {
    id = SLOT,
    parent = "bar",
    -- `hover_rect` keeps the rect of the hover's start, before the strip expanded, so its circles use
    -- their live one. A collapsed circle has no width, and a popup refuses a zero anchor.
    anchor_rect = slot:map(function(name)
        local id = name:match("^workspace%-(.+)")
        local rect = (id and geometry("workspace-btn-" .. id) or hover_rect(name)):get()
        return { x = rect.x, y = 0, width = math.max(1, rect.width), height = theme.bar_height }
    end),
    visible = util.linger(shown, theme.motion.tooltip_close),
    grab = false,
    anchor = "bottom",
    gravity = "bottom",
    offset = { x = 0, y = theme.spacing.xs },
    child = card,
}

return M
