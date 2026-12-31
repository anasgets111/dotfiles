-- Where sound goes and comes from: the output's slab, its choices, codec and balance, the microphone, and
-- the levels of the devices not in use. A choice is a device, one of its ports (Speakers, Headphones), or a
-- card profile that would make another.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local disclosure = require("lib.disclosure")
local ui_state = require("lib.ui_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local hero = require("components.hero")
local menu = require("components.menu")
local slider = require("components.slider")
local tile = require("components.tile")
local segmented = require("components.segmented")
local panel_row = require("components.panel_row")
local section_list = require("components.section_list")
local section_header = require("components.section_header")
local rows = require("modules.bar.panels.audio.rows")

local OUTPUT, INPUT = audio_lib.DIRECTIONS[1], audio_lib.DIRECTIONS[2]

-- A profile switch makes its device a moment later; the device it makes becomes the default once.
-- One pending switch at a time, dropped when its device arrives or after 5 s, so a device that
-- never comes, or one another mixer moves off, is not chased.
local pending, pending_timer

local function expect(devices, card, suffix)
    pending = { devices = devices, card = card, suffix = suffix }
    if pending_timer then
        pending_timer:cancel()
    end
    pending_timer = timer(5000, function() pending = nil end)
end

local function use(direction, id)
    if direction.is_input then
        mantle.audio:set_default_source(id)
    else
        mantle.audio:set_default_sink(id)
    end
end

mantle.audio:on_change(function(audio)
    local want = pending
    if want == nil then
        return
    end
    local device = util.find(audio[want.devices], function(device)
        return device.card == want.card
            and (want.suffix == nil or (device.node_name or ""):sub(- #want.suffix - 1) == "." .. want.suffix)
    end)
    if device == nil then
        return
    end
    pending = nil
    pending_timer:cancel()
    if not device.active then
        use(want.devices == "sinks" and OUTPUT or INPUT, device.id)
    end
end)

-- The default device of a direction, `nil` before one exists.
local function active(audio, direction)
    return audio_lib.active_device(audio and audio[direction.devices])
end

local function choices_of(direction)
    return mantle.audio:map(function(audio)
        local out = {}
        for _, device in ipairs(audio[direction.devices]) do
            local ports = audio_lib.device_ports(audio, device, direction)
            local kind = audio_lib.device_kind(device)
            for _, port in ipairs(ports or {}) do
                out[#out + 1] = {
                    id = device.id,
                    default = device.active,
                    card = device.card,
                    port = port.index,
                    title = port.label,
                    icon = audio_lib.audio_device_glyph({ port = port.type }, direction.is_input),
                    detail = kind,
                    active = device.active and port.active,
                }
            end
            if ports == nil then
                out[#out + 1] = {
                    id = device.id,
                    title = audio_lib.device_name(device) or "?",
                    icon = audio_lib.audio_device_glyph(device, direction.is_input),
                    detail = kind,
                    active = device.active,
                }
            end
        end
        return util.concat(out, audio_lib.creators(audio, direction))
    end, {})
end

local function choose(direction, item)
    if item.id == nil then
        expect(direction.devices, item.card, item.suffix)
        mantle.audio:set_card_profile(item.card, item.index)
        return
    end
    if item.port then
        mantle.audio:set_port(item.card, item.port)
    end
    if not item.default then
        use(direction, item.id)
    end
end

local function input_options(choices)
    return util.map(choices, function(item)
        return {
            label = item.title,
            icon = item.icon,
            detail = item.detail,
            active = item.active,
            run = function() choose(INPUT, item) end,
        }
    end)
end

-- Whether there is anything to switch to: a headset that could become the first device counts.
local function choosable(choices)
    return choices:map(function(items)
        return util.find(items, function(item) return not item.active end) ~= nil
    end)
end

-- The default device's level, acting on the default at click time, not the one it was built with.
local function default_level(direction, name)
    local function find(audio) return active(audio, direction) end
    return {
        key = direction.port,
        name = name,
        find = find,
        is_input = direction.is_input,
        headroom = not direction.is_input,
        metered = mantle.audio:map(function(audio) return (find(audio) or {}).id or 0 end, 0),
        set_volume = function(value)
            local device = find(mantle.audio:get())
            if device then mantle.audio:set_volume(device.id, value) end
        end,
        set_muted = function(muted)
            local device = find(mantle.audio:get())
            if device then mantle.audio:set_muted(device.id, muted) end
        end,
    }
end

-- ## Output
local output_level = default_level(OUTPUT, "Output")
-- The end of the slab that mutes.
local MUTE_WIDTH = theme.icon.md + 2 * theme.spacing.sm
local output_live = rows.live(output_level)
local outputs = choices_of(OUTPUT)

local mute_hover = hover("audio-mute-" .. output_level.key)
local slab = rows.track(output_level, output_live, {
    height = theme.control.sm,
    label = function(under)
        local ink = util.lift(under, function(ground) return theme.text_contrast(ground, theme.BG, theme.FG) end)
        return row {
            width = MUTE_WIDTH,
            height = "fill",
            padding = { left = theme.spacing.sm },
            background = computed({ mute_hover, ink }, function(hot, color)
                return hot and theme.with_opacity(color, theme.opacity.subtle) or theme.CLEAR
            end),
            animate = { background = theme.motion.hover },
            children = { glyph(mantle.audio:map(audio_lib.volume_glyph, audio_lib.volume_glyph()), ink, theme.icon.md,
                { align_v = "center", font_variations = theme.symbol_axes.filled }) },
        }
    end,
})
slab.children[#slab.children + 1] = rect {
    width = MUTE_WIDTH,
    height = "fill",
    hover = mute_hover,
    accessible_name = util.choose(output_live.muted, "Unmute output", "Mute output"),
    on_click = util.on_left(function() rows.toggle_mute(output_level) end),
}

-- Every output a click away, the one in use lit.
local COLUMNS = 2
local function output_key(item)
    return table.concat({ item.id or item.card, item.port or item.index or "" }, "-")
end
local output_buttons = list {
    width = "fill",
    spacing = theme.spacing.sm,
    margin = { top = theme.spacing.sm },
    items = outputs:map(function(items) return util.chunk(items, COLUMNS) end),
    key = function(line) return table.concat(util.map(line, output_key), " ") end,
    each = function(line)
        return row {
            width = "fill",
            homogeneous = true,
            spacing = theme.spacing.sm,
            -- A short last line keeps its columns.
            children = util.concat(util.map(line, function(item)
                return tile {
                    slot = "audio-output-" .. output_key(item),
                    size = "slim",
                    icon = item.icon,
                    label = util.name(item.title),
                    selected = item.active,
                    on_activate = function()
                        if not item.active then choose(OUTPUT, item) end
                    end,
                }
            end), #line < COLUMNS and { rect { width = "fill" } } or {}),
        }
    end,
}

-- Stands where there are microphones to choose from but none in use.
local MIC_TITLE = "Choose a microphone"
local function mic_picker(items)
    local picker_hover = hover("audio-picker-input")
    return row {
        width = "fill",
        height = theme.control.lg,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        spacing = theme.spacing.sm,
        align_v = "center",
        radius = theme.radius.md,
        hover = picker_hover,
        background = util.choose(picker_hover, theme.FILL_HOVER, theme.FILL),
        animate = { background = theme.motion.hover },
        accessible_name = MIC_TITLE,
        on_click = function(rect, button)
            if button == "left" then
                menu.toggle(rect, { id = INPUT.port, title = MIC_TITLE, options = input_options(items) })
            end
        end,
        children = {
            glyph(icons.mic, theme.FG, theme.icon.lg, { align_v = "center" }),
            cell(MIC_TITLE, theme.FG, theme.font.sm, { width = "fill", align_v = "center" }),
            glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center" }),
        },
    }
end

-- The default output card's codecs or channel layouts.
local NO_VARIANTS = { choices = {}, labels = {}, active = "" }
local variants = mantle.audio:map(function(audio)
    local sink = active(audio, OUTPUT)
    local card = sink and util.find(audio.cards, function(card) return card.device == sink.card end)
    return card and audio_lib.variants(card) or NO_VARIANTS
end, NO_VARIANTS)

local variant_bar = column {
    width = "fill",
    visible = variants:map(function(found) return #found.choices > 0 end),
    children = {
        section_header(variants:map(function(found) return found.mac and "Codec" or "Channels" end), { top = theme.spacing.lg }),
        segmented {
            slot = "audio-variant",
            options = variants:map(function(found) return found.labels end),
            value = variants:map(function(found) return found.active end),
            on_select = function(label)
                local found = variants:get()
                local choice = util.find(found.choices, function(candidate) return candidate.label == label end)
                if choice and not choice.active then
                    expect("sinks", found.card, not found.mac and choice.output or nil)
                    mantle.audio:set_card_profile(found.card, choice.index)
                end
            end,
        },
    },
}

local function balance_of(audio)
    return (active(audio, OUTPUT) or {}).balance
end

local balance_held = state("audio_pending_balance", -1)
-- In percent, left below 0.
local balance_off = computed({ mantle.audio, balance_held }, function(audio, held)
    return math.floor(((held >= 0 and held - 1 or balance_of(audio)) or 0) * 100 + 0.5)
end, 0)
local function off_centre(colour)
    return balance_off:map(function(value) return value ~= 0 and theme.PEACH or colour end)
end
local balance = row {
    width = "fill",
    height = theme.control.sm,
    margin = { top = theme.spacing.lg },
    spacing = theme.spacing.sm,
    align_v = "center",
    visible = mantle.audio:map(function(audio) return balance_of(audio) ~= nil end, false),
    children = {
        cell("Balance", theme.FG, theme.font.sm, { width = "fill", align_v = "center" }),
        slider {
            name = "audio_pending_balance",
            accessible_name = "Balance",
            width = theme.control.lg * 2 + theme.spacing.xl,
            height = theme.control.sm,
            line = theme.meter_height,
            thumb = true,
            color = off_centre(theme.FG),
            signal = mantle.audio,
            read = function(audio)
                local value = balance_of(audio)
                return value and value + 1
            end,
            on_commit = function(value)
                local sink = active(mantle.audio:get(), OUTPUT)
                if sink then
                    mantle.audio:set_balance(sink.id, value - 1)
                end
            end,
            max = 2,
        },
        cell(balance_off:map(function(value)
            return value == 0 and "Centre" or string.format("%s %d", value < 0 and "L" or "R", math.abs(value))
        end), off_centre(theme.DIM), theme.font.sm, { width = theme.control.lg + theme.spacing.md, align = "end", align_v = "center" }),
    },
}

local output_hero = hero {
    number = output_live.text,
    number_color = computed({ output_live.muted, output_live.value }, function(muted, value)
        return not muted and value and value > 100 and theme.RED or theme.FG
    end),
    -- The lit button names it where there is a choice.
    title = util.name(computed({ mantle.audio, choosable(outputs) }, function(audio, choice)
        return not choice and audio_lib.device_name(active(audio, OUTPUT)) or ""
    end, "")),
    bottom = theme.spacing.md,
}

local has_output = mantle.audio:map(function(audio) return active(audio, OUTPUT) ~= nil end, false)
output_hero.visible, slab.visible = has_output, has_output

output_buttons.visible = choosable(outputs)
local output_label = section_header("Choose an output")
output_label.visible = computed({ outputs, has_output }, function(items, found) return not found and #items > 0 end,
    false)

local output = column {
    width = "fill",
    children = {
        output_hero,
        slab,
        output_label,
        output_buttons,
        variant_bar,
        balance,
    },
}

-- ## Microphone
local inputs = choices_of(INPUT)
local input_level = default_level(INPUT, "Microphone") --[[@as LevelRowOpts]]
input_level.title = util.label(mantle.audio, function(audio) return audio_lib.device_name(active(audio, INPUT)) end)
input_level.leading = icons.mic
input_level.note = mantle.privacy:map(function(privacy) return audio_lib.used_by(privacy.microphone_users) or "" end, "")
input_level.note_color = theme.PEACH
input_level.choosable = choosable(inputs)
input_level.choices = function()
    return { title = MIC_TITLE, options = input_options(inputs:get()) }
end

local input_row = rows.level_row(input_level)
local input = column {
    width = "fill",
    -- A headset that could become a microphone is a choice before there is any.
    visible = inputs:map(function(items) return #items > 0 end),
    children = { section_header("Microphone", { top = theme.spacing.lg }), rect {
        width = "fill",
        children = computed({ inputs, mantle.audio }, function(items, audio)
            return { active(audio, INPUT) and input_row or mic_picker(items) }
        end, {}),
    } },
}

-- ## Devices not in use
local others = mantle.audio:map(function(audio)
    local out = {}
    for _, direction in ipairs(audio_lib.DIRECTIONS) do
        for _, device in ipairs(audio[direction.devices]) do
            if not device.active then
                out[#out + 1] = {
                    id = device.id,
                    title = audio_lib.device_name(device) or "?",
                    icon = audio_lib.audio_device_glyph(device, direction.is_input),
                    direction = direction,
                    key = direction.port .. "-" .. device.id,
                    height = rows.HEIGHT,
                }
            end
        end
    end
    return out
end, {})

local function other_row(item)
    local id, devices = item.id, item.direction.devices
    return rows.level_row {
        key = item.key,
        name = item.title,
        title = item.title,
        leading = item.icon,
        is_input = item.direction.is_input,
        headroom = not item.direction.is_input,
        find = function(audio)
            return util.find(audio and audio[devices], function(candidate) return candidate.id == id end)
        end,
        set_volume = function(value) mantle.audio:set_volume(id, value) end,
        set_muted = function(muted) mantle.audio:set_muted(id, muted) end,
    }
end

local others_open = disclosure.state("audio_others_open", false)
local other_devices = panel_row {
    slot = "audio-others",
    title = "Other devices",
    value = others:map(function(items) return tostring(#items) end),
    top = theme.spacing.xs,
    foot = true,
    expanded = others_open,
    details = section_list(others, "audio_others", other_row),
    visible = others:map(function(items) return #items > 0 end),
}

-- Meters run only while the audio panel is open, on the default output and input. The key changes
-- when either default does; a reload keeps the old list, so it is sent once at load too.
local metered = computed({ ui_state.panel_showing("audio"), mantle.audio }, function(open, audio)
    local ids = {}
    for _, direction in ipairs(open and audio_lib.DIRECTIONS or {}) do
        local device = active(audio, direction)
        ids[#ids + 1] = device and device.id or nil
    end
    return table.concat(ids, ",")
end, "")
local function meter(key)
    local ids = {}
    for id in key:gmatch("%d+") do
        ids[#ids + 1] = tonumber(id)
    end
    mantle.audio:set_level_meters(ids)
end
metered:on_change(meter)
meter(metered:get())

return {
    none = computed({ outputs, inputs }, function(out, into) return #out == 0 and #into == 0 end, true),
    output = output,
    input = input,
    -- A microphone is in use, so its level stands in place of the picker.
    recording = mantle.audio:map(function(audio) return active(audio, INPUT) ~= nil end, false),
    others = other_devices,
    -- What the open fold takes from the list of apps.
    others_height = computed({ others_open, others }, function(open, items)
        return open and math.min(#items * rows.HEIGHT, theme.panel_list_height) or 0
    end, 0),
}
