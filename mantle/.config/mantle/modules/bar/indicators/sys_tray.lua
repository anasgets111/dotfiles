local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local tooltip = require("components.tooltip")
local ui_state = require("lib.ui_state")
local tray_menu = require("modules.bar.panels.tray_menu")

local SLOT = "sys_tray"
local hovered_id = state("sys_tray_tooltip", "")

-- `name` is SNI `Title`, which senders fill with a widget id (`vesktop_status_icon_1`). Strip that
-- and ask `applications` for the installed name.
-- ponytail: a suffix match. An id shaped differently keeps whatever the sender wrote.
local function item_label(item, applications)
    local base = (item.name or ""):gsub("[_%-]?status[_%-]?icon[_%-]?%d*$", "")
    local entry = util.app_entry(applications, base) or util.app_entry(applications, item.name)
    return (entry and entry.name) or (base ~= "" and base) or "Tray item"
end

local last_id = util.hold(hovered_id)
-- The hovered item's two lines: its label, then the sender's own `ToolTip` without a first line that
-- repeats the label. Some send only the name ("Vesktop"), others live state ("DL speed: 0 B/s").
local lines = computed({ last_id, mantle.tray, mantle.applications }, function(id, tray, applications)
    local found = util.find(tray.items, function(item)
        return item.id == id
    end)
    local label = found and item_label(found, applications) or "Tray item"
    local said = (found and found.tooltip) or ""
    local first, others = said:match("^([^\n]*)\n?(.*)$")
    return { label, first:lower() == label:lower() and others or said }
end, { "Tray item" })

-- `needs_attention` uses the attention artwork when sent. Telegram instead rewrites `icon_name` to
-- `-attention-symbolic`, so fall back to the base pair rather than draw nothing.
local function artwork(item)
    if item.status == "needs_attention" and (item.attention_icon_name or item.attention_icon_path) then
        return item.attention_icon_name or item.attention_icon_path
    end
    return item.icon_name or item.icon_path
end

local ITEM_WIDTH = theme.bar_button_width

-- Hide `passive`: the spec treats it as no presentation, so disabling an application's tray icon
-- removes it.
local visible_items = mantle.tray:map(function(tray)
    return util.filter(tray.items, function(item) return item.status ~= "passive" end)
end, {})
local has_items = visible_items:map(function(items)
    return #items > 0
end)

local MOST = 6

local function slot_of(id) return SLOT .. "-" .. tostring(id) end

-- What a pointer over `item` does. Right opens a menu, left activates, middle is secondary activation.
-- `item_is_menu` makes a left click open the menu instead of becoming a no-op.
local function answers(item, output)
    local rest = 0
    local face = ui_state.bar_rect(slot_of(item.id), output)
    return {
        height = "fill",
        hover = hover(slot_of(item.id)),
        on_hover = util.track_hover(hovered_id, item.id),
        on_click = function(_, mouse_button)
            local is_right = mouse_button == "right"
            local rect_ = face:get()
            if item.menu ~= nil and (is_right or item.item_is_menu) then
                mantle.tray:menu_will_show(item.id, 0)
                tray_menu.open(item, rect_)
                return
            end
            local cx = math.floor(rect_.x + rect_.width / 2)
            local cy = math.floor(rect_.y + rect_.height)
            if is_right then
                mantle.tray:context_menu(item.id, cx, cy)
            elseif mouse_button == "left" then
                mantle.tray:activate(item.id, cx, cy)
            elseif mouse_button == "middle" then
                mantle.tray:secondary_activate(item.id, cx, cy)
            end
        end,
        -- The item decides what a notch means; ours uses the vertical axis, the only one
        -- `on_wheel` reports.
        on_wheel = function(_, notches)
            -- Touchpad fractions add up, as in `components/slider.lua`.
            local total = (rest * notches < 0 and 0 or rest) + notches
            local whole = math.modf(total + (total < 0 and -1e-4 or 1e-4))
            rest = total - whole
            -- Past `MOST` the icons fill the row, so only their wheel can move it.
            if whole ~= 0 and #visible_items:get() > MOST then
                scroll("sys_tray"):scroll_by(-whole * ITEM_WIDTH)
            elseif whole ~= 0 then
                mantle.tray:scroll(item.id, math.floor(whole), "vertical")
            end
        end,
    }
end

local function button(item, output)
    -- The sender's artwork, else the installed app's icon, else two letters. The app icon is a signal, not
    -- `mantle.applications:get()`, so LauncherEntry badge updates do not rebuild every tray icon.
    local icon_name = artwork(item) or util.app_icon({ app_id = item.name })
    local has_icon = util.lift(icon_name, function(name) return name ~= "" end)
    local node = answers(item, output)
    node.width = ITEM_WIDTH
    node.geometry = ui_state.bar_rect(slot_of(item.id), output)
    node.accessible_name = mantle.applications:map(function(applications)
        return item_label(item, applications)
    end, item_label(item, nil))
    node.children = {
        rect {
            width = "fill",
            height = theme.bar_button_height,
            align_v = "center",
            radius = theme.bar_button_height / 2,
            background = util.choose(node.hover, theme.FILL_HOVER, theme.CLEAR),
            animate = { background = theme.motion.hover },
        },
        icon {
            -- A name the theme lacks would leave a hole.
            name = { icon_name, "application-x-executable" },
            size = theme.icon.md,
            align_h = "center",
            align_v = "center",
            foreground = theme.FG,
            visible = has_icon,
        },
        cell(util.first_letters(item.name, 2), theme.FG, theme.font.sm, {
            align = "center",
            align_v = "center",
            visible = util.choose(has_icon, false, true),
        }),
    }
    return rect(node)
end

-- The room at the capsule's end answers for the icon beside it, while that one is not scrolled away.
local function beside(output, width, last)
    return rect {
        width = width,
        height = "fill",
        children = visible_items:map(function(items)
            if #items == 0 or #items > MOST then return {} end
            return { rect(util.with(answers(items[last and #items or 1], output), "width", "fill")) }
        end),
    }
end

-- No `width`: the row measures its fixed-width children and stops at `max_width`. Past `MOST` they scroll rather
-- than take the zone; the row does not shrink children, so it needs the cap.
local function items(output, reach)
    return row {
        height = "fill",
        hover = hover(SLOT),
        children = {
            beside(output, reach.left, false),
            list {
                max_width = MOST * ITEM_WIDTH,
                height = "fill",
                direction = "horizontal",
                align_v = "center",
                scroll = scroll("sys_tray"),
                animate = { scroll = theme.scroll_ease },
                items = visible_items,
                each = function(item) return button(item, output) end,
                key = function(item) return tostring(item.id) end,
            },
            beside(output, reach.right, true),
        },
    }
end

local tray_tooltip = tooltip({
    slot = SLOT,
    -- One card for every icon: gone between them, and on the last one while it fades.
    hovered = computed({ hover(SLOT), hovered_id, tray_menu.shown, visible_items }, function(inside, id, menu, listed)
        return inside and not menu and util.find(listed, function(item) return item.id == id end) ~= nil
    end),
    -- An icon that goes leaves its tooltip where it was.
    anchor_rect = util.hold(computed({ last_id, ui_state.pointer_output }, function(id, output)
        local rect_ = ui_state.bar_rect(slot_of(id), output):get()
        return rect_.width > 0 and rect_ or nil
    end), { x = 0, y = 0, width = 1, height = 1 }),
    lines = lines,
})

return { indicator = items, shown = has_items, tooltips = { tray_tooltip, tray_menu.popup } }
