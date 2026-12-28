local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local tooltip = require("components.tooltip")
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

-- One slot per item, the icon plus `spacing.sm`; equal slots keep the row even under fallback
-- letters.
local ITEM_WIDTH = theme.icon.md + theme.spacing.sm

-- Hide `passive`: the spec treats it as no presentation, so disabling an application's tray icon
-- removes it.
local visible_items = mantle.tray:map(function(tray)
    return util.filter(tray.items, function(item) return item.status ~= "passive" end)
end, {})
local has_items = visible_items:map(function(items)
    return #items > 0
end)

-- No `width`: the row measures its fixed-width children and stops at `max_width`. Six items fit and
-- more scroll rather than take the zone; the row does not shrink children, so it needs the cap.
local items = list {
    max_width = 6 * ITEM_WIDTH,
    -- Full height: a content-height row hangs the card 8px above every other tooltip's, and gives
    -- the pointer a shorter target.
    height = "fill",
    direction = "horizontal",
    align_v = "center",
    scroll = scroll("sys_tray"),
    animate = { scroll = theme.scroll_ease },
    visible = has_items,
    items = visible_items,
    each = function(item)
        local direct = artwork(item)
        local lookup_key = not direct and (item.name or item.id) or nil
        -- Bind fallback icon lookup reactively instead of calling `mantle.applications:get()`
        -- in `each`, so LauncherEntry badge updates do not rebuild every tray icon.
        local icon_name = direct or util.app_icon({ app_id = lookup_key })
        local has_icon = not direct and icon_name:map(function(name) return name ~= "" end) or nil
        -- Without `align_h`, artwork sits at the square's left edge and the first icon lands
        -- under the pill's corner radius.
        local faces = {
            icon {
                name = icon_name,
                size = theme.icon.md,
                align_h = "center",
                align_v = "center",
                foreground = theme.FG,
                visible = has_icon,
            },
        }
        if has_icon then
            -- Two 9px `DIM` letters beside 22px glyphs read as a rendering fault, so match the icon weight.
            faces[2] = cell(util.first_letters(lookup_key or "?", 2), theme.FG, theme.font.sm, {
                align = "center",
                align_v = "center",
                visible = has_icon:map(function(found) return not found end),
            })
        end
        local rest = 0
        -- Right opens a menu, left activates, middle is secondary activation. `item_is_menu` makes
        -- a left click open the menu instead of becoming a no-op.
        return rect {
            width = ITEM_WIDTH,
            height = "fill",
            align_v = "center",
            hover = hover(SLOT .. "-" .. tostring(item.id)),
            on_hover = util.track_hover(hovered_id, item.id),
            accessible_name = mantle.applications:map(function(applications)
                return item_label(item, applications)
            end, item_label(item, nil)),
            on_click = function(rect_, mouse_button)
                local is_right = mouse_button == "right"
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
                -- Past six the icons fill the row, so only their wheel can move it.
                if whole ~= 0 and #visible_items:get() > 6 then
                    scroll("sys_tray"):scroll_by(-whole * ITEM_WIDTH)
                elseif whole ~= 0 then
                    mantle.tray:scroll(item.id, math.floor(whole), "vertical")
                end
            end,
            children = faces,
        }
    end,
    key = function(item)
        return tostring(item.id)
    end,
}

-- `cell` takes no opacity, so the muted level is folded into the colour.
local empty_label = cell("No tray items", theme.TEXT_MUTED, theme.font.xs, {
    align_v = "center",
    visible = has_items:map(function(any)
        return not any
    end),
})

local indicator = row {
    height = theme.item_height,
    align_v = "center",
    hover = hover(SLOT),
    -- With the capsule's own half, this adds up to `xs`.
    padding = { left = theme.spacing.xs / 2, right = theme.spacing.xs / 2 },
    -- Both children stay here; an invisible one takes no width, position or gap, so the pill
    -- measures whichever is showing.
    children = { items, empty_label },
}

local tray_tooltip = tooltip({
    slot = SLOT,
    -- One card for every icon: gone between them, and on the last one while it fades.
    hovered = computed({ hover(SLOT), hovered_id }, function(inside, id) return inside and id ~= "" end),
    anchor_rect = last_id:map(function(id) return hover_rect(SLOT .. "-" .. id):get() end),
    lines = lines,
})

return { indicator = indicator, tooltips = { tray_tooltip } }
