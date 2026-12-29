-- A tray icon's DBusMenu, a floating menu under the icon. `mantle.tray` carries the whole tree from one
-- `GetLayout(0, -1)` at registration, so a submenu needs no `tray:menu_will_show` round trip. That
-- command stays for applications that populate menus lazily.
--
-- Submenus expand in place, since a popup per submenu would be a surface per level.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local cell = require("components.cell")
local glyph = require("components.glyph")
local ui_state = require("lib.ui_state")

-- Every tray item shares this menu. `expanded` is a set of open submenu paths, so descendants stay open when
-- an ancestor collapses.
local shown = state("tray_menu_open", false)
local anchor = state("tray_menu_anchor", { x = 0, y = 0, width = 1, height = 1 })
local item_id = state("tray_menu_item", "")
local expanded = state("tray_menu_expanded", {})

local function menu_of(tray, id)
    local item = util.find(tray.items, function(item) return item.id == id end)
    return item and item.menu
end

-- Depth-first, so `list` gets one row shape that carries its indent and a collision-free tree path.
-- Duplicate sibling ids (such as `id = 0` separators) get an occurrence suffix; unique ids stay stable.
local function flatten(entries, depth, parent_path, open, out)
    local has_icons = false
    for _, entry in ipairs(entries or {}) do
        has_icons = has_icons or (entry.icon_name ~= nil and entry.icon_name ~= "")
    end
    local key_of = util.unique_keys()
    for _, entry in ipairs(entries or {}) do
        local path = key_of(parent_path .. "/" .. tostring(entry.id))
        out[#out + 1] = { entry = entry, depth = depth, path = path, has_icons = has_icons, open = open[path] == true }
        if #entry.children > 0 and open[path] then
            flatten(entry.children, depth + 1, path, open, out)
        end
    end
end

local rows = computed({ mantle.tray, item_id, expanded }, function(tray, id, open)
    local out = {}
    flatten(menu_of(tray, id), 0, "", open, out)
    return out
end, {})

-- A submenu marker outranks a check mark; off and indeterminate toggles draw nothing.
local function marker(entry, open)
    if #entry.children > 0 then
        return open and icons.chevron_down or icons.chevron_right
    end
    if entry.toggle_state ~= 1 then
        return ""
    end
    return entry.toggle_type == "radio" and icons.record_start or icons.check
end

-- DBusMenu marks a mnemonic with `_`, so `"_Quit"` arrives with the underscore. This panel takes no
-- keyboard focus, and an accelerator that does nothing is worse than none, so the marker goes.
-- Underline it once the key works. `__` escapes a real underscore.
local function strip_mnemonics(label)
    return ((label or ""):gsub("__", "\0"):gsub("_", ""):gsub("%z", "_"))
end

local function close()
    shown:set(false)
end

local function activate(entry, path)
    if #entry.children > 0 then
        local open = expanded:get()
        local opening = not open[path]
        expanded:set(util.with(open, path, opening or nil))
        if opening then
            mantle.tray:menu_will_show(item_id:get(), entry.id)
        end
        return
    end
    -- Disabled entries are drawn so the application's layout survives, and a click on one does
    -- nothing rather than closing the menu.
    if entry.enabled then
        mantle.tray:activate_menu_item(item_id:get(), entry.id)
        close()
    end
end

local SEPARATOR_HEIGHT = theme.spacing.sm + theme.border_width

local function row_for(row_entry)
    local entry = row_entry.entry
    local pad = theme.spacing.sm + row_entry.depth * theme.spacing.md
    if entry.menu_type == "separator" then
        return rect {
            width = "fill",
            height = SEPARATOR_HEIGHT,
            children = { rect {
                width = "fill", height = theme.border_width, align_v = "center",
                margin = { left = pad, right = theme.spacing.sm }, background = theme.LINE,
            } },
        }
    end
    local hovered = hover("tray-menu-" .. row_entry.path)
    local children = {}
    if row_entry.has_icons then
        children[#children + 1] = rect {
            width = theme.icon.sm,
            height = theme.icon.sm,
            align_v = "center",
            children = { entry.icon_name and entry.icon_name ~= "" and icon {
                name = entry.icon_name,
                size = theme.icon.sm,
                foreground = theme.FG,
            } or nil },
        }
    end
    children[#children + 1] = cell(strip_mnemonics(entry.label), theme.FG, theme.font.sm, {
        align_v = "center",
        max_width = theme.tray_menu_width,
    })
    local trailing = marker(entry, row_entry.open)
    if trailing ~= "" then
        children[#children + 1] = rect { width = "fill" }
        children[#children + 1] = glyph(trailing, #entry.children > 0 and theme.DIM or theme.ACCENT, theme.icon.sm, {
            align_v = "center", font_variations = theme.symbol_axes.filled,
        })
    end
    return row {
        width = "fill",
        height = theme.control.md,
        radius = theme.radius.sm,
        hover = hovered,
        background = util.choose(hovered, entry.enabled and theme.FILL_HOVER or theme.CLEAR, theme.CLEAR),
        opacity = entry.enabled and 1 or theme.opacity.disabled,
        on_click = util.on_left(function() activate(entry, row_entry.path) end),
        spacing = theme.spacing.sm,
        padding = { left = pad, right = theme.spacing.sm },
        children = children,
    }
end

local body = item_id:map(function(id)
    return { list {
        id = "tray-menu-" .. tostring(id),
        width = "fill",
        spacing = 0,
        max_height = rows:map(function(list)
            return util.fit_height(list, theme.tray_menu_height, 0, function(row_entry)
                return row_entry.entry.menu_type == "separator" and SEPARATOR_HEIGHT or theme.control.md
            end)
        end),
        scroll = scroll("tray_menu"),
        animate = { scroll = theme.scroll_ease },
        items = rows,
        each = row_for,
        key = function(row_entry)
            return row_entry.path
        end,
    } }
end)

-- An app that quits takes its menu along, and one thing is open at a time.
mantle.tray:on_change(function(tray)
    if shown:get() and not menu_of(tray, item_id:get()) then close() end
end)
ui_state.panel_open:on_change(function(open) if open then close() end end)
ui_state.active_modal:on_change(function(kind) if kind ~= "" then close() end end)

-- `item`'s menu, under its icon. The same icon again closes it: the engine drops that press after the grab
-- ends on it.
local function open(item, rect_)
    ui_state.close_panel()
    item_id:set(item.id)
    expanded:set({})
    scroll("tray_menu"):scroll_to(0)
    anchor:set(rect_)
    shown:set(true)
end

local card = column {
    min_width = theme.tray_menu_min_width,
    padding = theme.spacing.xs,
    radius = theme.radius.md,
    background = theme.POP,
    opacity = util.choose(shown, 1, 0),
    animate = { opacity = {
        duration = util.choose(shown, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
    } },
    children = body,
}

return {
    open = open,
    shown = shown,
    popup = popup {
        id = "tray_menu",
        parent = "bar",
        anchor_rect = anchor,
        visible = util.linger(shown, theme.motion.tooltip_close),
        anchor = "bottom_right",
        gravity = "bottom_left",
        offset = { x = 0, y = theme.spacing.xs },
        on_dismiss = close,
        on_escape = close,
        child = card,
    },
}
