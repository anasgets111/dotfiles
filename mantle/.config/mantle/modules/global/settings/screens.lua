-- Every connected screen, drawn to scale, and the chosen one's settings. A change shows at once and goes back
-- by itself unless kept.
-- ponytail: no arranging, turning or variable refresh; `mantle.outputs` has none of them.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local idle = require("lib.idle")
local settings = require("lib.settings")
local ui_state = require("lib.ui_state")
local wallpaper = require("lib.wallpaper")
local cell = require("components.cell")
local glyph = require("components.glyph")
local toggle = require("components.toggle")
local slider = require("components.slider")
local callout = require("components.callout")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local panel_empty_state = require("components.panel_empty_state")
local parts = require("modules.global.settings.parts")

local PAGE = "screens"
local function line(...) return parts.line(PAGE, ...) end

local TRIAL_SECONDS = 15
local SCALES = { 1, 1.25, 1.5, 2 }
-- The tallest and the widest the drawings get, together.
local PICTURE_HEIGHT, PICTURE_WIDTH = theme.tile_tall * 1.8, theme.settings_width * 0.6

local function size_of(mode) return mode:match("^(%d+)x(%d+)") end
local function rate_of(mode) return tonumber(mode:match("@([%d.]+)")) or 0 end
local function resolution(mode) return mode:match("^%d+x%d+") end

-- The laptop's own screen first; each with what a person calls it.
local screens = mantle.outputs:map(function(state)
    local list = util.map(state.outputs, function(output)
        local name = settings.screen_name(output.name, output.description)
        local laptop = name == "Laptop screen"
        local maker = laptop and output.description:match("^%S+")
        return {
            output = output,
            id = output.name,
            name = name,
            laptop = laptop,
            detail = (maker and maker .. ", " or "") .. output.name,
        }
    end)
    table.sort(list, function(left, right)
        if left.laptop ~= right.laptop then return left.laptop end
        return left.id < right.id
    end)
    return list
end, {})
local lit_count = screens:map(function(list) return #util.filter(list, function(screen) return screen.output.enabled end) end)
local several = screens:map(function(list) return #list > 1 end)

local picked = state("settings_screen", "")
-- The pick while it is connected, else the first external one, else the only one.
local screen = computed({ screens, picked }, function(list, id)
    return util.find(list, function(item) return item.id == id end)
        or util.find(list, function(item) return not item.laptop end) or list[1]
end)
local function read(fn, before)
    return screen:map(function(item)
        if item == nil then return before end
        return fn(item.output, item)
    end)
end
local enabled = read(function(output) return output.enabled end, false)

local function change(patch)
    local item = screen:get()
    if item then mantle.outputs:set(item.id, patch) end
end

local pending = mantle.outputs:map(function(state) return state.pending ~= nil end, false)

local function go_back()
    if not pending:get() then return false end
    mantle.outputs:revert()
    return true
end

-- ## Pictures
-- In logical px: the engine knows no centimetres.
local function shape(output)
    local width, height = size_of(output.mode or output.modes[1] or "")
    local scale = output.scale or 1
    return (tonumber(width) or 1920) / scale, (tonumber(height) or 1080) / scale
end

local function picture(item, factor)
    local width, height = shape(item.output)
    local on = item.output.enabled
    local hovered = hover("settings-screen-" .. item.id)
    local chosen = screen:map(function(now) return now ~= nil and now.id == item.id end)
    local bezel = theme.spacing.xs
    return column {
        id = item.id,
        padding = theme.spacing.sm,
        spacing = theme.spacing.sm,
        radius = theme.radius.md + theme.spacing.xs,
        align_v = "end",
        hover = hovered,
        opacity = on and 1 or theme.opacity.muted,
        background = computed({ chosen, hovered }, function(now, hot)
            return now and theme.ACCENT_LIGHT or hot and theme.FILL or theme.CLEAR
        end),
        animate = { background = theme.motion.hover },
        accessible_name = item.name,
        on_click = util.on_left(function() picked:set(item.id) end),
        children = {
            rect {
                align_h = "center",
                width = math.floor(width * factor),
                height = math.floor(height * factor),
                padding = bezel,
                radius = theme.radius.sm,
                background = theme.mix(theme.CRUST, "#000000", 0.35),
                children = on and {
                    image {
                        source = wallpaper.path_of(item.id), fit = "cover", async = true, width = "fill", height = "fill",
                        radius = theme.radius.sm / 2,
                    },
                    rect { width = "fill", height = "4%", background = theme.GLASS },
                } or {},
            },
            column { align_h = "center", children = {
                cell(item.name, theme.FG, theme.font.sm, { bold = true, align = "center", max_width = theme.tile_tall * 3 }),
                cell(on and item.detail or "Off", theme.DIM, theme.font.sm, { align = "center", max_width = theme.tile_tall * 3 }),
            } },
        },
    }
end

local pictures = row {
    width = "fill",
    align_h = "center",
    spacing = theme.spacing.sm,
    margin = { bottom = theme.spacing.md },
    children = screens:map(function(list)
        local wide, tall = 0, 1
        for _, item in ipairs(list) do
            local width, height = shape(item.output)
            wide, tall = wide + width, math.max(tall, height)
        end
        local factor = math.min(PICTURE_HEIGHT / tall, PICTURE_WIDTH / math.max(1, wide))
        return util.map(list, function(item) return picture(item, factor) end)
    end),
}

-- ## The chosen screen
-- Each size once, in the screen's own order.
local function sizes(output)
    local seen, out = {}, {}
    for _, mode in ipairs(output.modes) do
        local size = resolution(mode)
        if size and not seen[size] then
            seen[size] = true
            out[#out + 1] = size
        end
    end
    return out
end

local function rates(output)
    local here = output.mode and resolution(output.mode)
    return util.filter(output.modes, function(mode) return resolution(mode) == here end)
end

-- "60 Hz", or "59.9 Hz" where two modes would read the same.
local function rate_words(output)
    local seen = {}
    for _, mode in ipairs(rates(output)) do
        local whole = math.floor(rate_of(mode) + 0.5)
        seen[whole] = (seen[whole] or 0) + 1
    end
    return function(mode)
        local rate = rate_of(mode)
        local whole = math.floor(rate + 0.5)
        return (seen[whole] or 0) > 1 and string.format("%.2f Hz", rate) or whole .. " Hz"
    end
end

local function size_words(size) return (size:gsub("x", " x ")) end

-- A scale set elsewhere joins the bar.
local scales = read(function(output)
    local options = { table.unpack(SCALES) }
    local now = output.scale
    if now and not util.find(options, function(value) return math.abs(value - now) < 0.005 end) then
        options[#options + 1] = now
        table.sort(options)
    end
    return options
end, SCALES)
local scale = segmented {
    slot = "settings-scale",
    options = scales,
    value = read(function(output)
        return util.find(SCALES, function(value) return math.abs(value - (output.scale or 0)) < 0.005 end) or
            output.scale or 0
    end, 0),
    format = function(value) return string.format("%.0f%%", value * 100) end,
    on_select = function(value) change({ scale = value }) end,
    width = scales:map(function(options) return #options * theme.control.xl end),
}

local only_one = computed({ enabled, lit_count }, function(on, count) return on and count <= 1 end)
local use = row { children = {
    cell("The only one on", theme.DIM, theme.font.sm, { visible = only_one, align_v = "center" }),
    toggle(enabled, function(on) change({ enabled = on }) end, "settings-screen-on",
        { visible = only_one:map(function(only) return not only end) }),
} }

local has_backlight = computed({ screen, mantle.brightness }, function(item) return item ~= nil and item.laptop end,
    false)
local brightness = row {
    width = parts.CONTROL,
    align_v = "center",
    spacing = theme.spacing.md,
    children = {
        slider {
            name = "settings_brightness",
            signal = mantle.brightness,
            read = function(state) return state.percent end,
            max = 100,
            on_commit = function(value) mantle.brightness:set(math.max(1, math.floor(value + 0.5))) end,
            height = theme.control.sm,
            color = theme.FG,
            accessible_name = "Brightness",
            label = function(ground)
                local mark = glyph(icons.brightness, util.lift(ground, function(colour)
                    return colour == theme.FG and theme.BG or theme.FG
                end), theme.icon.md, { width = "fill", align_v = "center" })
                mark.margin = { left = theme.spacing.sm }
                return mark
            end,
        },
        cell(util.label(mantle.brightness, function(state) return state.percent .. "%" end), theme.FG, theme.font.sm,
            { bold = true, width = theme.control.lg, align = "end", align_v = "center" }),
    },
}

local off_after = computed({ idle.settings, idle.active_profile, idle.manual }, function(all, profile, manual)
    local sec = all[profile].dpms
    return (manual or not all.enabled or sec <= 0) and "Never" or "After " .. idle.words(sec)
end)

local function blank()
    ui_state.close_modal(settings.KIND)
    -- After the click's own pointer noise, which would light them again.
    timer(700, function() idle.power_screens(false) end)
end

-- Mantle's words for a person.
local function problem(text)
    if text:find("last lit screen", 1, true) then
        return "This is the only screen that is on, so it stays on."
    elseif text:find("has no mode", 1, true) then
        return "This screen cannot show that size."
    elseif text:find("have not changed yet", 1, true) then
        return "The screen is still changing. Try again in a moment."
    end
    return util.sentence(text)
end
local error_text = mantle.outputs:map(function(state) return state.error and problem(state.error) or "" end, "")

local found = screens:map(function(list) return #list > 0 end)
local headline = screens:map(function(list)
    return #list > 1 and #list .. " screens" or list[1] and list[1].name or "No screens"
end)

local after_row = line("When the screens turn off", row { spacing = theme.spacing.xs, align_v = "center", children = {
    cell(off_after, theme.DIM, theme.font.sm, { align_v = "center" }),
    glyph(icons.chevron_right, theme.DIM, theme.icon.sm, { align_v = "center" }),
} }, { words = "timeout" })
after_row.hover = hover("settings-screens-off-after")
after_row.on_click = util.on_left(function() settings.open("sleep") end)
after_row.background = util.choose(after_row.hover, theme.FILL, theme.CLEAR)

local top = {
    title = headline,
    detail = computed({ screens, lit_count }, function(list, count)
        return #list == 0 and "This desktop does not say which screens it has"
            or #list == 1 and "The only screen connected" or count == #list and "All on" or count .. " on"
    end),
    action = parts.lit("Turn all screens off now",
        action_button("Turn all screens off now", blank, "settings-blank", { visible = found })),
}
settings.add(PAGE, "Turn all screens off now", "screen off, blank")

-- ## The question
local left = mantle.outputs:map(function(state) return state.pending and state.pending.seconds_left or TRIAL_SECONDS end,
    TRIAL_SECONDS)
local trial = rect {
    width = "fill",
    height = theme.control.lg + theme.spacing.xs,
    visible = pending,
    clip = "rounded",
    radius = { bottom_right = theme.radius.lg },
    background = theme.with_opacity(theme.CRUST, 0.3),
    children = {
        -- Heads for where this second ends, so it never stands still.
        rect {
            width = left:map(function(seconds) return util.percent((seconds - 1) / TRIAL_SECONDS) end),
            height = "fill",
            background = theme.ACCENT_LIGHT,
            animate = { width = { duration = 1000, easing = "linear" } },
        },
        row {
            width = "fill",
            height = "fill",
            align_v = "center",
            spacing = theme.spacing.sm,
            padding = { left = theme.spacing.xl, right = theme.spacing.xl },
            children = {
                cell(left:map(function(seconds) return "Keep these settings? They go back in " .. seconds end), theme.FG,
                    theme.font.sm, { bold = true, width = "fill", align_v = "center" }),
                action_button("Go back", go_back, "settings-trial-back", { tone = "text" }),
                action_button("Keep", function() mantle.outputs:keep() end, "settings-trial-keep", { tone = "main" }),
            },
        },
    },
}

return {
    trial = trial,
    go_back = go_back,
    live = headline,
    node = parts.page(PAGE, top, {
        panel_empty_state("No screens to change", found:map(function(any) return not any end), { icon = icons.display }),
        pictures,
        callout(error_text, { bottom = theme.spacing.xl }),
        column { width = "fill", visible = found, children = {
            parts.section(read(function(_, item) return item.name end, ""), { first = true, visible = several }),
            parts.pair(line("Use this screen", use, { words = "turn off, disable" }),
                line("Scale", scale, { words = "zoom, bigger, display", visible = enabled })),
            parts.pair(
                line("Resolution", parts.choice("settings-resolution", read(function(output)
                    return output.mode and size_words(resolution(output.mode)) or ""
                end, ""), function()
                    local output = screen:get().output
                    return {
                        options = sizes(output),
                        format = size_words,
                        value = output.mode and resolution(output.mode),
                        on_select = function(size) change({ mode = size }) end,
                    }
                end), { words = "display, screen size, screen resolution" }),
                line("Refresh rate", parts.choice("settings-refresh", read(function(output)
                    return output.mode and rate_words(output)(output.mode) or ""
                end, ""), function()
                    local output = screen:get().output
                    return {
                        options = rates(output),
                        format = rate_words(output),
                        value = output.mode,
                        on_select = function(mode) change({ mode = mode }) end,
                    }
                end), { words = "hz, hertz, display" }), enabled),
            line("Brightness", brightness, { words = "backlight, dim", visible = has_backlight }),
            parts.section("All screens", { visible = several }),
            after_row,
        } },
    }),
}
