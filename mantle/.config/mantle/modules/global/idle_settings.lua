local theme = require("config.theme")
local icons = require("config.icons")
local toggle = require("components.toggle")
local panel_card = require("components.panel_card")
local panel_header = require("components.panel_header")
local panel_row = require("components.panel_row")
local section_header = require("components.section_header")
local ui_state = require("lib.ui_state")
local modal = require("components.modal")
local segmented = require("components.segmented")
local idle = require("lib.idle")
local stage_list = require("modules.global.idle_settings.stages")
local timeline_section = require("modules.global.idle_settings.timeline")
local util = require("lib.util")

local KIND = "idle_settings"

local settings = idle.settings
local running = computed({ settings, idle.inhibited }, function(resolved, held)
    return resolved.enabled and not held
end)

-- Offer the battery profile only when UPower reports a battery.
local has_battery = mantle.battery:map(function(battery)
    return battery.present
end, false)

local header = panel_header {
    title = "Idle & power",
    subtitle = computed(
        { settings, idle.schedule, idle.elapsed, idle.reasons, idle.stale, idle.inhibited },
        function(resolved, plan, elapsed, reasons, stale, held)
            if held or stale then
                return idle.held_text(reasons, held, stale)
            end
            if not resolved.enabled then
                return "Automatic actions are paused"
            end
            if plan.total == 0 then
                return "No actions enabled on this profile"
            end
            return elapsed > 0 and "Idle " .. idle.clock(elapsed) or "Waiting for inactivity"
        end
    ),
    -- The bar circle's glyph, so opener and modal read as one control.
    icon = util.choose(idle.manual, icons.awake, icons.idle),
    -- A modal's masthead: one step up from a bar panel's.
    title_size = theme.font.xl,
    subtitle_size = theme.font.sm,
    active = running,
    close_slot = "idle-settings-close",
    on_close = function()
        ui_state.close_modal(KIND)
    end,
}

-- Which profile the bars edit: the live one unless the picker chose another since the modal
-- opened. A desktop has no battery, so no picker, and the bars are AC.
local picked = state("idle_profile_picked", "")
ui_state.on_modal_close(KIND, function()
    picked:set("")
end)
local shown_profile = computed({ picked, idle.active_profile, has_battery }, function(chosen, active, battery)
    if not battery then
        return "ac"
    end
    return chosen ~= "" and chosen or active
end)

local profile_picker = segmented {
    slot = "idle-profile",
    options = { "ac", "battery" },
    value = shown_profile,
    format = function(profile)
        return profile == "battery" and "Battery" or "AC power"
    end,
    on_select = function(profile)
        picked:set(profile)
    end,
    width = theme.idle_picker_width,
    font_size = theme.font.sm,
    tone = "subtle",
    visible = has_battery,
}

-- Non-timeout reasons the session stays up, none of them per-profile.
local capture_hold = settings:map(function(resolved)
    return resolved.privacy_auto_inhibit
end)
local sleep_hold = settings:map(function(resolved)
    return resolved.sleep_holds_keep_awake
end)
local function behaviour_row(icon, on, title, subtitle, set, slot)
    return panel_row {
        icon = icon,
        title = util.bold_when(on, title),
        subtitle = subtitle,
        title_size = theme.font.md,
        subtitle_size = theme.font.sm,
        height = theme.idle_row_height,
        icon_color = util.choose(on, theme.ACCENT, theme.DIM),
        trailing = toggle(on, function(held) return held end, set, slot),
    }
end
local behaviour_rows = {
    behaviour_row(icons.camera, capture_hold, "Keep awake while capturing",
        -- Not video: a player asks for that itself and the engine honours it either way.
        "Camera, microphone, screen capture",
        function(on) idle.write({ privacy_auto_inhibit = on }) end, "idle-capture-hold"),
    behaviour_row(icons.sleep, sleep_hold, "Apps blocking sleep keep the screen on",
        "Skip blanking and locking while a sleep hold is active",
        function(on) idle.write({ sleep_holds_keep_awake = on }) end, "idle-sleep-hold"),
    behaviour_row(icons.awake, idle.manual, "Keep awake now", "Same as clicking the idle button in the bar",
        function(on) idle.manual:set(on) end, "idle-manual"),
}

local automatic = panel_row {
    icon = icons.power,
    icon_color = util.choose(running, theme.ACCENT, theme.DIM),
    title = "Automatic actions",
    subtitle = idle.active_profile:map(function(profile)
        return profile == "battery" and "On battery" or "On AC power"
    end),
    title_size = theme.font.md,
    subtitle_size = theme.font.sm,
    trailing = toggle(settings, function(resolved)
        return resolved.enabled
    end, function(on)
        idle.write({ enabled = on })
    end, "idle-enabled"),
}

local body_scroll = scroll("idle_settings_body")
local body = panel_card(util.concat({
    automatic,
    timeline_section(),
    row {
        width = "fill",
        align_v = "center",
        margin = { top = theme.spacing.sm },
        children = { section_header("automation"), rect { width = "fill" }, profile_picker },
    },
    stage_list(KIND, shown_profile),
    section_header("behaviour"),
}, behaviour_rows), {
    width = "fill",
    background = theme.CLEAR,
    outlined = true,
    border_color = theme.BORDER_SUBTLE,
    spacing = theme.spacing.sm,
})
body.max_height = theme.idle_body_height
body.scroll = body_scroll
body.animate = { scroll = theme.scroll_ease }

return modal({
    kind = KIND,
    reset_on_close = { body_scroll },
    card = panel_card({ header, body }, {
        width = theme.idle_modal_width,
        tone = "dialog",
    }),
})
