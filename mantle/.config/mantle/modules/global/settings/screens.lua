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
local parts = require("modules.global.settings.parts")
local menu = require("modules.global.settings.menu")

local PAGE = "screens"
local function line(...) return parts.line(PAGE, ...) end

local SCALES = { 1, 1.25, 1.5, 2 }
-- The tallest and the widest the drawings get, together.
local PICTURE_HEIGHT, PICTURE_WIDTH = theme.tile_tall * 1.8, theme.modal_width * 0.6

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
-- With more, a control means nothing without the pictures that say whose it is.
local single = screens:map(function(list) return #list == 1 end)

local picked = state("settings_screen", "")
-- Only the laptop's screen has the row.
settings.hit:on_change(function(hit)
    local laptop = hit.name == "Brightness" and util.find(screens:get(), function(item) return item.laptop end)
    if laptop then picked:set(laptop.id) end
end)
-- The pick while it is connected, else the first external one, else the only one.
local screen = computed({ screens, picked }, function(list, id)
    return util.find(list, function(item) return item.id == id end)
        or util.find(list, function(item) return not item.laptop end) or list[1]
end)
-- An open list belongs to the screen it was opened for, which may be unplugged.
screen:map(function(item) return item and item.id end):on_change(function() menu.close() end)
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

-- ## Pictures
-- In logical px: the engine knows no centimetres.
local function shape(output)
    local width, height = size_of(output.mode or output.modes[1] or "")
    local scale = output.scale or 1
    return (tonumber(width) or 1920) / scale, (tonumber(height) or 1080) / scale
end

local function picture(item, factor, alone)
    local width, height = shape(item.output)
    width, height = math.floor(width * factor), math.floor(height * factor)
    local on = item.output.enabled
    local hovered = hover("settings-screen-" .. item.id)
    local chosen = screen:map(function(now) return now ~= nil and now.id == item.id end)
    local bezel = theme.spacing.xs
    -- A long name ends with its picture, so the row fits the page.
    local words = math.max(width, theme.tile_tall)
    return column {
        id = item.id,
        padding = theme.spacing.sm,
        spacing = theme.spacing.sm,
        radius = theme.radius.md + theme.spacing.xs,
        align_v = "end",
        hover = not alone and hovered or nil,
        opacity = on and 1 or theme.opacity.muted,
        -- Nothing to choose from: no plate, no click.
        background = not alone and computed({ chosen, hovered }, function(now, hot)
            return now and theme.ACCENT_LIGHT or hot and theme.FILL or theme.CLEAR
        end) or nil,
        animate = { background = theme.motion.hover },
        accessible_name = item.name,
        on_click = not alone and util.on_left(function() picked:set(item.id) end) or nil,
        children = {
            rect {
                align_h = "center",
                width = width,
                height = height,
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
                -- The only screen's name is the page's title.
                cell(item.name, theme.FG, theme.font.sm, { bold = true, align = "center", max_width = words, visible = several }),
                cell(on and item.detail or "Off", theme.DIM, theme.font.sm, { align = "center", max_width = words }),
            } },
        },
    }
end

local pictures = row {
    width = "fill",
    align_h = "center",
    spacing = theme.spacing.sm,
    margin = several:map(function(more) return { bottom = more and theme.spacing.xl or theme.spacing.md } end),
    children = screens:map(function(list)
        local wide, tall = 0, 1
        for _, item in ipairs(list) do
            local width, height = shape(item.output)
            wide, tall = wide + width, math.max(tall, height)
        end
        local factor = math.min(PICTURE_HEIGHT / tall, PICTURE_WIDTH / math.max(1, wide))
        return util.map(list, function(item) return picture(item, factor, #list == 1) end)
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
    width = computed({ single, scales }, function(alone, options)
        return alone and parts.CONTROL or #options * theme.control.xl
    end),
}

local only_one = computed({ enabled, lit_count }, function(on, count) return on and count <= 1 end)
local use = row { children = {
    cell("The only one on", theme.DIM, theme.font.sm, { visible = only_one, align_v = "center" }),
    toggle(enabled, function(on) change({ enabled = on }) end, "settings-screen-on",
        { visible = only_one:map(function(only) return not only end) }),
} }

local has_backlight = computed({ screen, mantle.brightness }, function(item) return item ~= nil and item.laptop end,
    false)
local has_laptop = screens:map(function(list) return util.find(list, function(item) return item.laptop end) ~= nil end)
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
            on_click = function() util.clicked() end,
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
    -- After the click's own pointer noise, which would light them again. Any input lights them, before the seat
    -- counts as idle too, so `idle.blanked` stays out of it.
    timer(700, function() mantle.outputs:power_all(false) end)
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

local chevron = glyph(icons.chevron_right, theme.DIM, theme.icon.sm, { align_v = "center" })
-- The glyph's own blank side, as in `panel_row`.
chevron.margin = { right = -theme.spacing.xs }
local after_row = line("When the screens turn off", row { spacing = theme.spacing.xs, align_v = "center", children = {
    cell(off_after, theme.DIM, theme.font.sm, { align_v = "center" }),
    chevron,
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
settings.add(PAGE, "Turn all screens off now", "screen off, blank", {
    run = blank,
    does = "They stay dark until you press a key or move the mouse",
    needs = function() return not found:get() and "No screens to turn off" or nil end,
})

return {
    live = headline,
    node = parts.page(PAGE, top, {
        pictures,
        callout(error_text, { bottom = theme.spacing.xl }),
        column { width = "fill", visible = found, children = {
            parts.section(read(function(_, item) return item.name end, ""), { first = true, visible = several }),
            parts.pair(
                line("Use this screen", use, {
                    words = "turn off, disable",
                    inline = false,
                    visible = computed({ several, enabled }, function(more, on) return more or not on end),
                    needs = function() return not several:get() and "Needs a second screen" or nil end,
                }),
                line("Scale", scale, { words = "zoom, bigger, display", visible = enabled, inline = single })),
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
                end), { words = "display, screen size, screen resolution", inline = single }),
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
                end), { words = "hz, hertz, display", inline = single }), enabled),
            line("Brightness", brightness, { words = "backlight, dim", sub = "One level plugged in, one on battery", visible = has_backlight, inline = has_laptop }),
            parts.section("All screens", { visible = several }),
            after_row,
        } },
    }),
}
