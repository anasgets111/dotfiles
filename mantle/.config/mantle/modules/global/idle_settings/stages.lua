-- The stage rows: drag one to reorder, pick its timeout on the bar.
local theme = require("config.theme")
local panel_row = require("components.panel_row")
local segmented = require("components.segmented")
local idle = require("lib.idle")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
local util = require("lib.util")

local settings = idle.settings
local dragging = state("idle_stage_drag", {})
local stage_bounds = geometry("idle-settings-stages")

-- One bar per stage, "Off" first: the bar is both the switch and the timeout. The stage's options
-- plus whatever either profile stores, so a value from an older list still lights a segment.
local function duration_bar(stage, shown_profile)
    local on_key, sec_key = stage.key .. "_on", stage.key .. "_sec"
    local options = settings:map(function(resolved)
        local seen, out = {}, {}
        local function add(sec)
            if not seen[sec] then
                seen[sec] = true
                out[#out + 1] = sec
            end
        end
        add(0)
        for _, sec in ipairs(stage.options) do
            add(sec)
        end
        for _, profile in ipairs({ "ac", "battery" }) do
            add(resolved[profile][sec_key])
        end
        table.sort(out)
        return out
    end)
    local bar = segmented {
        slot = "idle-" .. stage.key,
        options = options,
        value = computed({ settings, shown_profile }, function(resolved, profile)
            local held = resolved[profile]
            return held[on_key] and held[sec_key] or 0
        end),
        format = idle.format,
        on_select = function(sec)
            -- Off keeps the stored seconds.
            local profile = shown_profile:get()
            local held = idle.read(store.idle:get())[profile]
            held[on_key] = sec > 0
            if sec > 0 then held[sec_key] = sec end
            idle.write({ [profile] = held })
        end,
        width = theme.idle_bar_width,
        font_size = theme.font.sm,
        tone = "subtle",
    }
    -- Duration clicks stay separate from the row's drag gesture.
    bar.on_drag = function() end
    return bar
end

local function stage_row(item, kind, shown_profile)
    local stage = assert(idle.stage(item.key))
    local enabled = computed({ settings, shown_profile }, function(resolved, profile)
        local held = resolved[profile]
        return held[item.key .. "_on"] and held[item.key .. "_sec"] > 0
    end)
    local node = panel_row {
        title = util.bold_when(enabled, stage.title),
        -- The stage's own description, not "after <the row above>": that row may be off in one
        -- profile.
        subtitle = stage.detail,
        title_size = theme.font.md,
        subtitle_size = theme.font.sm,
        height = theme.idle_row_height,
        icon = stage.icon,
        icon_color = util.choose(enabled, theme.ACCENT, theme.DIM),
        trailing = duration_bar(stage, shown_profile),
    }
    node.cursor = dragging:map(function(drag) return drag.key == item.key and "grabbing" or "grab" end)
    node.z = dragging:map(function(drag) return drag.key == item.key and 1 or 0 end)
    node.background = dragging:map(function(drag) return drag.key == item.key and theme.ACCENT_SUBTLE or nil end)
    node.translate = dragging:map(function(drag)
        if not drag.key then return { y = 0 } end
        local y = 0
        if drag.key == item.key then
            y = drag.offset
        elseif item.index > drag.index and item.index <= drag.target then
            y = -theme.idle_row_height
        elseif item.index < drag.index and item.index >= drag.target then
            y = theme.idle_row_height
        end
        return { y = y }
    end)
    node.on_drag = function(rect, pointer, phase)
        if phase == "start" then
            dragging:set({ key = item.key, index = item.index, target = item.index, offset = 0, grab_y = pointer.y })
            return
        end
        local drag = dragging:get()
        if drag.key ~= item.key then return end
        local bounds = stage_bounds:get()
        local count = #settings:get().order
        local offset = rect.y + pointer.y - drag.grab_y - bounds.y - (drag.index - 1) * theme.idle_row_height
        offset = math.max((1 - drag.index) * theme.idle_row_height,
            math.min((count - drag.index) * theme.idle_row_height, offset))
        local target = drag.index + math.floor(offset / theme.idle_row_height + 0.5)
        if phase == "end" then
            dragging:set({})
            local y = rect.y + pointer.y
            if ui_state.active_modal:get() == kind and pointer.x >= 0 and pointer.x < rect.width
                and y >= bounds.y and y < bounds.y + bounds.height then
                idle.move(item.key, target - drag.index)
            end
        else
            dragging:set({ key = drag.key, index = drag.index, target = target, offset = offset, grab_y = drag.grab_y })
        end
    end
    return node
end

-- One row per stage in stored `order`, as a `list` because declared children cannot be reordered.
-- Descriptors rebuild only when stored settings change: a reorder rebuilds rows, a tick none.
return function(kind, shown_profile)
    ui_state.on_modal_close(kind, function() dragging:set({}) end)
    return list {
        width = "fill",
        geometry = stage_bounds,
        items = settings:map(function(resolved)
            local items = {}
            for index, key in ipairs(resolved.order) do
                -- `idle.read` resolved `order` to known stages only.
                items[index] = { key = key, index = index }
            end
            return items
        end),
        key = function(item)
            return item.key
        end,
        each = function(item) return stage_row(item, kind, shown_profile) end,
    }
end
