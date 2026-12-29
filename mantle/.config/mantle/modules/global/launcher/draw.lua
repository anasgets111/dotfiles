-- How each thing in the launcher looks: an app tile, a line, the best match, a window and a wallpaper. The plate
-- of the selected one slides under them, so none paints its own.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local power = require("lib.power")
local wallpaper = require("lib.wallpaper")
local cell = require("components.cell")
local glyph = require("components.glyph")
local toggle = require("components.toggle")
local countdown = require("components.countdown")
local panel_row = require("components.panel_row")
local action_button = require("components.action_button")
local capture_icon = require("components.capture_icon")
local window_tile = require("components.window_tile")

---@class LauncherHands What the launcher does with a click.
---@field selected Signal<string> The selected item's id.
---@field armed Signal<string> The item that counts down or asks, or `""`.
---@field asking Signal<boolean> It asks first: an update is running, or something refused it.
---@field seconds Signal<integer>
---@field total integer
---@field run fun(item: table)
---@field select fun(id: string)
---@field more fun(item: table)
---@field say fun(words: string)
---@field disarm fun()
---@field typing fun() Gives the typing back to the search, which a click takes it from.
---@field point fun(item: table, inside: boolean) The pointer over a wallpaper.

local ROW_ICON = theme.icon.lg + theme.spacing.xs

local KINDS = { action = "Action", panel = "On the bar", page = "Settings" }

---The dim words beside a name.
local function note_of(item)
    if item.plain then return nil end
    local action = item.action
    return action and KINDS[action.kind] or item.note
end

local function picture_of(item, box, size)
    local node
    local action = item.action
    if item.app or item.window then
        node = icon {
            name = item.app and (item.app.icon or "application-x-executable") or util.app_icon(item.window, "application-x-executable"),
            size = box,
            align_v = "center",
        }
    elseif item.mark then
        local wide = utf8.len(item.mark) > 1
        node = cell(item.mark, size > theme.icon.lg and theme.FG or theme.DIM,
            size > theme.icon.lg and (wide and theme.font.xl or theme.font.xxl) or wide and theme.font.sm or
            theme.font.md,
            { bold = true, width = "fill", align = "center", align_v = "center" })
    elseif action and action.capture then
        node = capture_icon(action.capture[1], action.capture[2], size)
    else
        node = glyph(item.icon or action and action.icon, theme.FG, size, { align_v = "center" })
    end
    return rect { width = box, height = box, align_v = "center", children = { node } }
end

---@param hands LauncherHands
local function control_of(item, hands)
    local action = item.action
    if not action then
        return nil
    elseif action.on then
        return toggle(action.on, function(on)
            -- Enter opens a panel's row, so only its switch turns it on.
            if action.toggle then
                hands.select(item.id)
                action.toggle()
                hands.say(action.name .. (on and " is on" or " is off"))
            else
                hands.run(item)
            end
            hands.typing()
        end, "launcher-toggle-" .. action.id, { words = action.state })
    elseif action.swatch then
        return rect { width = theme.icon.sm, height = theme.icon.sm, radius = theme.icon.sm / 2, align_v = "center", background = action.swatch }
    end
end

---@param hands LauncherHands
local function clicks(item, hands)
    return function(_, button)
        if button == "left" then
            hands.run(item)
        elseif button == "right" and item.app then
            hands.more(item)
        end
        hands.typing()
    end
end

-- "Updating, 4 of 24. Restart anyway?", before any countdown, or what refused it.
local function question(item, hands, hero)
    local height = hero and theme.top_result_height or theme.control.lg
    local title, detail = power.question(item.name)
    return row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = {
            row {
                width = "fill",
                height = height,
                align_v = "center",
                radius = theme.radius.md,
                padding = { left = theme.spacing.md, right = theme.spacing.md },
                spacing = theme.spacing.lg,
                background = theme.RED_FILL,
                -- A line has no room for the icon beside two buttons.
                children = util.concat(hero and { picture_of(item, theme.launcher_icon, theme.icon.xxl) }, { column { width = "fill", align_v = "center", children = {
                    cell(title, theme.FG, hero and theme.font.xl or theme.font.sm,
                        { bold = true, width = "fill" }),
                    cell(detail, theme.DIM, hero and theme.font.sm or theme.font.xs, { width = "fill" }),
                } } }),
            },
            action_button(item.name, function()
                hands.run(item)
                hands.typing()
            end, "launcher-anyway", { tone = "danger", height = height }),
            action_button("Cancel", function()
                hands.disarm()
                hands.typing()
            end, "launcher-anyway-cancel", { height = height }),
        },
    }
end

-- `node`, or what it turns into while the action waits.
local function arming(item, hands, node, hero)
    if not (item.action and item.action.power) then
        return { node }
    end
    return computed({ hands.armed, hands.asking }, function(armed, asking)
        if armed ~= item.id then
            return { node }
        elseif asking then
            return { question(item, hands, hero) }
        end
        return { countdown {
            slot = "launcher-countdown",
            icon = item.action.icon,
            label = item.action.danger .. " in",
            seconds = hands.seconds,
            total = hands.total,
            size = hero and "hero" or "row",
            on_now = function()
                hands.run(item)
                hands.typing()
            end,
            on_cancel = function()
                hands.disarm()
                hands.typing()
            end,
        } }
    end)
end

local M = {}

---@param hands LauncherHands
function M.tile(item, place, hands)
    local hovered = hover("launcher-" .. item.id)
    return column {
        hover = hovered,
        width = "fill",
        height = "fill",
        radius = theme.radius.md,
        background = util.choose(hovered, theme.FILL, theme.CLEAR),
        animate = { background = theme.motion.hover },
        -- One height for every name, so the pictures line up: midway between one line and two.
        padding = { top = math.floor((place.height - theme.launcher_icon - theme.spacing.sm - 1.5 * 1.2 * theme.font.sm) / 2), left = theme.spacing.xs, right = theme.spacing.xs },
        spacing = theme.spacing.sm,
        on_click = clicks(item, hands),
        children = {
            icon { name = item.app.icon or "application-x-executable", size = theme.launcher_icon, align_h = "center" },
            cell(item.name, theme.FG, theme.font.sm, { width = "fill", align = "center", wrap = "word", max_lines = 2, line_height = 1.2 }),
        },
    }
end

---@param hands LauncherHands
function M.row(item, _, hands)
    local action, note, control = item.action, note_of(item), control_of(item, hands)
    local node = panel_row {
        title = item.name,
        -- Beside the name only a window's app; what kind of thing it is stands at the right, where nothing else does.
        note = item.place and note,
        leading = picture_of(item, ROW_ICON, item.app and ROW_ICON or theme.icon.lg),
        value = action and action.value or item.place or not control and note or nil,
        trailing = control,
        slot = "launcher-" .. item.id,
        on_activate = function() end,
    }
    node.on_click = clicks(item, hands)
    -- Its place already reaches past the text, and so does what it turns into.
    node.margin = nil
    return rect { width = "fill", children = arming(item, hands, node) }
end

---@param hands LauncherHands
function M.top(item, _, hands)
    local hovered = hover("launcher-" .. item.id)
    local action = item.action
    local lines = { cell(util.name(item.name), theme.FG, theme.font.xl, { bold = true, width = "fill" }) }
    local note = note_of(item)
    if note then lines[2] = cell(note, theme.DIM, theme.font.sm, { width = "fill" }) end
    return rect {
        width = "fill",
        children = arming(item, hands, row {
            hover = hovered,
            width = "fill",
            height = theme.top_result_height,
            align_v = "center",
            radius = theme.radius.md,
            background = util.choose(hovered, theme.FILL, theme.CLEAR),
            animate = { background = theme.motion.hover },
            padding = { left = theme.spacing.md, right = theme.spacing.md },
            spacing = theme.spacing.lg,
            on_click = clicks(item, hands),
            children = {
                picture_of(item, theme.launcher_icon, item.app and theme.launcher_icon or theme.icon.xxl),
                column { width = "fill", align_v = "center", children = lines },
                (action and action.value or item.place) and cell(action and action.value or item.place, theme.DIM, theme.font.sm, { align_v = "center" })
                or control_of(item, hands),
            },
        }, true),
    }
end

-- A window without its picture.
---@param hands LauncherHands
function M.card(item, _, hands)
    local hovered = hover("launcher-" .. item.id)
    local lines = { cell(util.name(item.name), theme.FG, theme.font.sm, { width = "fill" }) }
    if item.where then lines[2] = cell(util.name(item.where), theme.DIM, theme.font.sm, { width = "fill" }) end
    return row {
        hover = hovered,
        width = "fill",
        height = "fill",
        align_v = "center",
        radius = theme.radius.md,
        -- The plate is its ground while it is selected.
        background = computed({ hovered, hands.selected }, function(hot, id)
            return id == item.id and theme.CLEAR or hot and theme.FILL_HOVER or theme.FILL
        end),
        animate = { background = theme.motion.plate },
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.md,
        on_click = clicks(item, hands),
        children = {
            picture_of(item, theme.control.md, theme.control.md),
            column { width = "fill", align_v = "center", children = lines },
        },
    }
end

---@param hands LauncherHands
function M.window(item, place, hands)
    local hovered = hover("launcher-" .. item.id)
    local frame = theme.spacing.sm
    return column {
        hover = hovered,
        width = "fill",
        height = "fill",
        radius = theme.radius.md + theme.spacing.xs,
        background = util.choose(hovered, theme.FILL, theme.CLEAR),
        animate = { background = theme.motion.hover },
        padding = frame,
        on_click = clicks(item, hands),
        children = {
            window_tile.picture(item.window, math.floor((place.width - 2 * frame) / 1.6 + 0.5)),
            row {
                width = "fill",
                margin = { top = frame },
                spacing = theme.spacing.sm,
                children = {
                    icon { name = util.app_icon(item.window, "application-x-executable"), size = theme.icon.sm, align_v = "center" },
                    cell(util.name(item.name), theme.FG, theme.font.sm, { width = "fill" }),
                },
            },
            rect {
                width = "fill",
                padding = { left = theme.icon.sm + theme.spacing.sm },
                children = { cell(util.name(item.where or ""), theme.DIM, theme.font.sm, { width = "fill" }) },
            },
        },
    }
end

-- The name lies on the picture, whatever its colours.
local NAME_GROUND = {
    gradient = "linear",
    stops = { { 0, theme.CLEAR }, { 1, "#000000e6" } },
}

-- Round a picture, in the gap to the next.
function M.picture_ring(color)
    return { width = 3, offset = -6, color = color }
end

---@param hands LauncherHands
function M.picture(item, _, hands)
    local hovered = hover("launcher-" .. item.id)
    local named = computed({ hovered, hands.selected }, function(hot, id) return hot or id == item.id end)
    return rect {
        hover = hovered,
        width = "fill",
        height = "fill",
        radius = theme.radius.md + theme.spacing.xs,
        -- The plate rings the selected one, and this would lie over it.
        ring = computed({ hovered, hands.selected }, function(hot, id)
            return M.picture_ring(hot and id ~= item.id and theme.FILL_HOVER or theme.CLEAR)
        end),
        padding = theme.spacing.sm,
        on_hover = function(inside) hands.point(item, inside) end,
        on_click = clicks(item, hands),
        children = { rect {
            width = "fill",
            height = "fill",
            radius = theme.radius.sm,
            clip = "rounded",
            background = theme.FILL,
            -- A dark picture ends somewhere.
            ring = { width = theme.border_width, offset = -theme.border_width, color = theme.with_opacity("#ffffff", 0.08) },
            children = {
                image { source = item.path, fit = "cover", async = true, width = "fill", height = "fill" },
                rect {
                    width = "fill",
                    align_v = "end",
                    padding = { top = theme.spacing.xl, left = theme.spacing.md, right = theme.spacing.md, bottom = theme.spacing.sm },
                    background = NAME_GROUND,
                    opacity = util.choose(named, 1, 0),
                    animate = { opacity = theme.motion.hover },
                    children = { cell(item.name, "#ffffff", theme.font.xs, { bold = true, width = "fill" }) },
                },
                rect {
                    align_h = "end",
                    margin = theme.spacing.sm,
                    visible = util.is(wallpaper.current, item.path),
                    width = theme.control.xs,
                    height = theme.control.xs,
                    radius = theme.control.xs / 2,
                    background = "#ffffff",
                    children = { glyph(icons.check, "#000000", theme.icon.sm, { width = "fill", align = "center", align_v = "center" }) },
                },
            },
        } },
    }
end

return M
