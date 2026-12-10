-- The Output and Microphone cards. Each is its default device: a tile that mutes it and fills with
-- its live level, its name, and a switcher that opens one list under the slider. The list holds the
-- devices, split into their ports (Speakers, Headphones) when they have several, the profiles that
-- would make another (Speakers, TV / Monitor), Bluetooth headsets whose card plays nothing yet,
-- then the output's codec or channels and balance, and every other device's level.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local audio_lib = require("lib.audio")
local cell = require("components.cell")
local glyph = require("components.glyph")
local panel_card = require("components.panel_card")
local reveal = require("components.reveal")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local segmented = require("components.segmented")
local slider = require("components.slider")
local tooltip = require("components.tooltip")
local rows = require("modules.bar.panels.audio.rows")
local ui_state = require("lib.ui_state")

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
    if device.active then
        return
    elseif want.devices == "sinks" then
        mantle.audio:set_default_sink(device.id)
    else
        mantle.audio:set_default_source(device.id)
    end
end)

local G = rows.GRID
-- The header tile less the card padding, so a device's name starts on the panel title's edge.
local TILE = theme.control.lg - G.pad

-- A device that is not the default: its level row, under the list.
local function device_row(item)
    local devices = item.is_input and "sources" or "sinks"
    local id = item.id
    return rows.level_row {
        key = devices .. "_" .. tostring(id),
        leading = rows.glyph(item.icon),
        title = item.title,
        is_input = item.is_input,
        headroom = not item.is_input,
        find = function(audio)
            return util.find(audio and audio[devices], function(candidate) return candidate.id == id end)
        end,
        set_volume = function(value) mantle.audio:set_volume(id, value) end,
        set_muted = function(muted) mantle.audio:set_muted(id, muted) end,
    }
end

-- A section label with a value at its far end, in the label's box so the two share a baseline.
local function labelled(label, value, child, visible)
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        visible = visible,
        children = {
            row {
                width = "fill",
                children = {
                    rect { width = "fill", children = { section_header(label) } },
                    value and text {
                        content = value,
                        foreground = theme.DIM,
                        font_size = theme.font.xs,
                        height = theme.section_header_height,
                        padding = { top = theme.spacing.xs },
                    } or nil,
                },
            },
            child,
        },
    }
end

local function balance_of(audio)
    return (audio_lib.default_sink(audio) or {}).balance
end

-- "Centre", or the louder side and how far: "L 20%".
local function balance_label(balance)
    if balance == nil then
        return "--"
    elseif math.abs(balance) < 0.01 then
        return "Centre"
    end
    return string.format("%s %d%%", balance < 0 and "L" or "R", math.floor(math.abs(balance) * 100 + 0.5))
end

local has_balance = mantle.audio:map(function(audio) return balance_of(audio) ~= nil end, false)

-- The default output's balance. The fill grows from the centre tick, so centred shows none.
local balance = labelled("Balance", mantle.audio:map(function(audio) return balance_label(balance_of(audio)) end, "--"),
    row {
        width = "fill",
        spacing = G.gap,
        align_v = "center",
        children = {
            cell("L", theme.DIM, theme.font.xs),
            slider {
                name = "audio_pending_balance",
                accessible_name = "Balance",
                width = "fill",
                signal = mantle.audio,
                read = function(audio)
                    local value = balance_of(audio)
                    return value and value + 1
                end,
                on_commit = function(value)
                    local sink = audio_lib.default_sink(mantle.audio:get())
                    if sink then
                        mantle.audio:set_balance(sink.id, value - 1)
                    end
                end,
                max = 2,
                origin = 1,
                marker = true,
            },
            cell("R", theme.DIM, theme.font.xs),
        },
    }, has_balance)

-- The default output card's codecs or channel layouts, one segmented bar.
local variants = mantle.audio:map(function(audio)
    local sink = audio_lib.default_sink(audio)
    local card = sink and util.find(audio.cards, function(card) return card.device == sink.card end)
    if card == nil then
        return { choices = {}, labels = {}, active = "" }
    end
    local choices, labels, active = audio_lib.variant_choices(card)
    return { card = card.device, mac = card.mac ~= nil, choices = choices, labels = labels, active = active }
end, { choices = {}, labels = {}, active = "" })

local variant_bar = labelled(variants:map(function(found) return found.mac and "Codec" or "Channels" end), nil,
    segmented {
        slot = "audio-variant",
        tone = "subtle",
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
    }, variants:map(function(found) return #found.choices > 0 end))

---@class AudioControlOpts
---@field direction table An `audio_lib.DIRECTIONS` entry.
---@field name string State and slot prefix.
---@field label string "Output" or "Microphone", the subtitle's first word.
---@field headroom? boolean Up to `audio_lib.MAX_VOLUME`, the boost colour past a tick at 100%.
---@field chip? Node Before the readout.
---@field note? Signal<string> Stands in the subtitle for how the device connects while not `""`.
---@field settings? { node: Node, shown: Signal<boolean> } Between the list and the other devices.

---@param opts AudioControlOpts
local function audio_control(opts)
    local direction, is_input = opts.direction, opts.direction.is_input
    local open = rows.open_picker:map(function(key) return key == opts.name end)
    -- The default device, or an empty table before one exists.
    local function active(audio)
        return audio_lib.active_device(audio[direction.devices]) or {}
    end
    -- Handlers act on the default at click time, not the one the card was built with.
    local function current()
        return audio_lib.active_device((mantle.audio:get() or {})[direction.devices])
    end

    local options = mantle.audio:map(function(audio)
        local out = {}
        for _, device in ipairs(audio[direction.devices]) do
            local ports = audio_lib.device_ports(audio, device, direction)
            local kind = audio_lib.device_kind(device)
            for _, port in ipairs(ports or {}) do
                out[#out + 1] = {
                    kind = "port",
                    id = device.id,
                    default = device.active,
                    card = device.card,
                    index = port.index,
                    title = port.label,
                    icon = port.icon,
                    detail = kind,
                    active = device.active and port.active,
                    key = opts.name .. "-port-" .. device.id .. "-" .. port.index,
                    height = rows.OPTION_HEIGHT,
                }
            end
            if ports == nil then
                out[#out + 1] = {
                    kind = "device",
                    id = device.id,
                    title = audio_lib.device_name(device) or "?",
                    icon = audio_lib.audio_device_glyph(device, is_input),
                    detail = kind,
                    active = device.active,
                    key = opts.name .. "-device-" .. device.id,
                    height = rows.OPTION_HEIGHT,
                }
            end
        end
        for _, creator in ipairs(audio_lib.creators(audio, direction)) do
            out[#out + 1] = util.with(creator, "kind", "profile")
            out[#out].key = opts.name .. "-profile-" .. creator.card .. "-" .. creator.index
            out[#out].height = rows.OPTION_HEIGHT
        end
        return out
    end, {})

    local choices = section_list(options, "audio_options_" .. opts.name, function(item)
        return rows.option_row(item, function()
            if item.kind == "profile" then
                expect(direction.devices, item.card, item.suffix)
                mantle.audio:set_card_profile(item.card, item.index)
            elseif item.kind == "port" then
                mantle.audio:set_port(item.card, item.index)
            end
            if item.kind ~= "profile" and not item.default then
                if is_input then
                    mantle.audio:set_default_source(item.id)
                else
                    mantle.audio:set_default_sink(item.id)
                end
            end
            rows.open_picker:set("")
        end)
    end)

    local others = mantle.audio:map(function(audio)
        local out = {}
        for _, device in ipairs(audio[direction.devices]) do
            if not device.active then
                out[#out + 1] = {
                    id = device.id,
                    title = audio_lib.device_name(device) or "?",
                    icon = audio_lib.audio_device_glyph(device, is_input),
                    is_input = is_input,
                    key = opts.name .. "-other-" .. device.id,
                    height = rows.LEVEL_HEIGHT,
                }
            end
        end
        if #out > 0 then
            table.insert(out, 1, { kind = "header", label = direction.others, key = opts.name .. "-others" })
        end
        return out
    end, {})
    local other_levels = section_list(others, "audio_others_" .. opts.name, function(item)
        return item.kind == "header" and section_header(item.label) or device_row(item)
    end)

    local count = options:map(function(items) return #items end)
    local expandable = computed({ count, opts.settings and opts.settings.shown or false },
        function(n, settings) return n > 1 or settings end, false)

    local is_muted = mantle.audio:map(function(audio)
        return active(audio).muted
    end, false)
    local tint = util.choose(is_muted, theme.DIM, theme.FG)
    local held = state("audio_pending_" .. opts.name, -1)
    local max = opts.headroom and audio_lib.MAX_VOLUME or 100
    local mute_slot = "audio-mute-" .. opts.name
    local mute_tooltip = tooltip({
        id = "audio_mute_" .. opts.name .. "_tooltip",
        in_panel = true,
        slot = mute_slot,
        children = { cell(util.choose(is_muted, "Unmute", "Mute"), theme.FG, theme.font.sm) },
    })

    -- The device mutes from its tile, which draws the mic, or the output's own kind, until muted.
    local tile_glyph = mantle.audio:map(function(audio)
        local device = active(audio)
        if device.muted then
            return rows.mute_glyph(true, is_input)
        end
        return is_input and icons.mic or audio_lib.audio_device_glyph(device, false)
    end, rows.mute_glyph(false, is_input))
    -- The live peak fills the tile from the bottom. A 0.6 power spreads speech across the tile;
    -- under 3 px is room noise and draws nothing.
    -- ponytail: tuned on one headset mic; recalibrate against another device's speech peaks.
    local fill = computed({ mantle.audio_levels, mantle.audio }, function(levels, audio)
        local device = active(audio)
        local level = not device.muted and levels
            and util.find(levels.levels, function(found) return found.id == device.id end)
        local height = math.floor(TILE * math.min(1, ((level and level.peak or 0) / 100) ^ 0.6) + 0.5)
        return height < 3 and 0 or height
    end, 0)
    local tile_hover = hover(mute_slot)
    local tile = rect {
        width = TILE,
        height = TILE,
        radius = theme.radius.md,
        hover = tile_hover,
        cursor = "pointer",
        accessible_name = util.choose(is_muted, "Unmute " .. opts.label, "Mute " .. opts.label),
        on_click = function(_, mouse_button)
            local device = current()
            if mouse_button == "left" and device and device.volume ~= nil then
                mantle.audio:toggle_mute(device.id)
            end
        end,
        background = computed({ is_muted, tile_hover }, function(muted, lit)
            return theme.with_opacity(muted and theme.RED or theme.ACCENT,
                lit and theme.opacity.light or theme.opacity.subtle)
        end),
        clip = "rounded",
        animate = { background = theme.animation_ms },
        children = {
            rect {
                width = "fill",
                height = fill,
                align_v = "end",
                background = theme.ACCENT_MEDIUM,
                border_width = { top = theme.border_width_medium },
                border_color = theme.ACCENT,
                animate = { height = { duration = 90, easing = "out_quad" } },
            },
            glyph(tile_glyph, util.choose(is_muted, theme.RED, theme.ACCENT),
                rows.scaled(theme.icon.md, tile_glyph), { width = "fill", align = "center", align_v = "center" }),
        },
    }

    local subtitle = computed({ mantle.audio, opts.note or "" }, function(audio, used)
        local device = active(audio)
        local detail = used ~= "" and used or audio_lib.device_kind(device)
        return {
            device.muted and { text = "Muted", color = theme.RED } or { text = opts.label },
            detail and { text = " · " .. detail, color = used ~= "" and theme.PEACH or nil } or nil,
        }
    end, { { text = opts.label } })

    local switcher_hover = hover("audio-picker-" .. opts.name)
    local lit = computed({ open, switcher_hover }, function(is_open, hovered) return is_open or hovered end)
    local ink = util.choose(lit, theme.ACCENT, theme.DIM)
    local switcher = row {
        hover = switcher_hover,
        cursor = "pointer",
        accessible_name = opts.label .. " devices",
        visible = expandable,
        height = theme.control.sm,
        spacing = theme.spacing.xs,
        align_v = "center",
        padding = { left = theme.spacing.sm, right = theme.spacing.xs },
        radius = theme.radius.sm,
        border_width = theme.border_width,
        border_color = util.choose(lit, theme.ACCENT_MEDIUM, theme.GLASS_BORDER),
        background = util.choose(open, theme.ACCENT_SUBTLE, theme.CLEAR),
        animate = { background = theme.animation_ms, border_color = theme.animation_ms },
        on_click = function(_, mouse_button)
            if mouse_button == "left" then
                rows.toggle_picker(opts.name)
            end
        end,
        children = {
            cell(count:map(tostring), ink, theme.font.xs, {
                visible = count:map(function(n) return n > 1 end),
                align_v = "center",
                animate = { foreground = theme.animation_ms },
            }),
            glyph(util.choose(open, icons.chevron_up, icons.chevron_down), ink, theme.icon.sm,
                { align_v = "center", animate = { foreground = theme.animation_ms } }),
        },
    }

    local trailing = { rows.percent_cell(computed({ mantle.audio, held },
        function(audio, value) return rows.percent(value >= 0 and value or active(audio).volume) end,
        "--"), tint, true), switcher }
    if opts.chip then
        table.insert(trailing, 1, opts.chip)
    end
    local header = row {
        width = "fill",
        min_height = G.row_height,
        spacing = G.gap,
        align_v = "center",
        children = {
            tile,
            column {
                width = "fill",
                align_v = "center",
                children = {
                    cell(util.bold(util.label(mantle.audio, function(audio)
                        return audio_lib.device_name(audio_lib.active_device(audio[direction.devices])) or "No device"
                    end)), tint, theme.font.sm, { width = "fill", animate = { foreground = theme.animation_ms } }),
                    cell(subtitle, theme.DIM, theme.font.xs, { width = "fill" }),
                },
            },
            row { spacing = G.gap, align_v = "center", children = trailing },
        },
    }

    local track = rect {
        width = "fill",
        opacity = util.choose(is_muted, theme.opacity.muted, 1),
        animate = { opacity = theme.animation_ms },
        children = { slider {
            name = "audio_pending_" .. opts.name,
            pending = held,
            accessible_name = opts.label .. " volume",
            signal = mantle.audio,
            read = function(audio)
                return active(audio).volume
            end,
            on_commit = function(value)
                local device = current()
                if device then
                    mantle.audio:set_volume(device.id, value)
                end
            end,
            max = max,
            steps = max / 5,
            split_at = opts.headroom and 100 or nil,
            marker = opts.headroom,
            headroom_color = util.choose(is_muted, theme.INACTIVE, theme.RED),
            height = theme.audio_slider_height,
            color = util.choose(is_muted, theme.INACTIVE, theme.ACCENT),
        } },
    }

    local details = column {
        width = "fill",
        spacing = theme.spacing.sm,
        padding = { top = theme.spacing.xs },
        children = opts.settings and { choices, opts.settings.node, other_levels } or { choices, other_levels },
    }
    -- The list opens under the slider, so the slider never moves.
    local card = panel_card({
        reveal(column { width = "fill", spacing = G.track_gap, children = { header, track } },
            details, open, { slot = "audio-picker-" .. opts.name }),
    }, {
        width = "fill",
        visible = mantle.audio:map(function(audio)
            return #audio[direction.devices] > 0
        end, false),
        padding = G.pad,
    })
    return card, mute_tooltip
end

-- Off-centre balance shows as a chip that opens the output's list, where its slider lives.
local chip_hover = hover("audio-balance-chip")
local balance_chip = rect {
    hover = chip_hover,
    cursor = "pointer",
    visible = mantle.audio:map(function(audio)
        return math.abs(balance_of(audio) or 0) > 0.01
    end, false),
    on_click = function(_, mouse_button)
        if mouse_button == "left" then
            rows.open_picker:set("output")
        end
    end,
    radius = theme.radius.sm,
    padding = { left = theme.spacing.xs, right = theme.spacing.xs },
    background = util.choose(chip_hover, theme.ACCENT_LIGHT, theme.ACCENT_SUBTLE),
    animate = { background = theme.animation_ms },
    children = { cell("L/R", theme.ACCENT, theme.font.xs, { align_v = "center" }) },
}

local output, output_tooltip = audio_control {
    direction = audio_lib.DIRECTIONS[1],
    name = "output",
    label = "Output",
    headroom = true,
    chip = balance_chip,
    settings = {
        node = column { width = "fill", spacing = theme.spacing.sm, children = { variant_bar, balance } },
        shown = computed({ variants, has_balance }, function(found, stereo)
            return #found.choices > 0 or stereo
        end, false),
    },
}

-- The privacy indicator's microphone consumers, named.
local input, input_tooltip = audio_control {
    direction = audio_lib.DIRECTIONS[2],
    name = "input",
    label = "Microphone",
    note = mantle.privacy:map(function(privacy)
        return audio_lib.used_by(privacy.microphone_users) or ""
    end, ""),
}

-- Meters run only while the audio panel is open, on the default output and input. The key changes
-- when either default does; a reload keeps the old list, so it is sent once at load too.
local metered = computed({ ui_state.panel_showing("audio"), mantle.audio }, function(open, audio)
    local ids = {}
    for _, direction in ipairs(open and audio_lib.DIRECTIONS or {}) do
        local device = audio_lib.active_device(audio[direction.devices])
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
    output = output,
    input = input,
    tooltips = { output_tooltip, input_tooltip },
}
