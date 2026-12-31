-- Card profiles and ports turned into the choices the audio panel offers. No nodes.
-- Profiles are read from `profile.name`, which PipeWire leaves untranslated, not `description`.
local icons = require("config.icons")
local util = require("lib.util")
local actions = require("lib.actions")

local audio = {}

audio.MAX_VOLUME = 150

function audio.active_device(devices)
    return util.find(devices, function(device) return device.active end)
end

local function is_hdmi(device, node)
    return device.port == "hdmi" or device.port == "displayport" or node:find("%.hdmi%-") ~= nil
end

function audio.default_sink(audio_state)
    return audio.active_device(audio_state and audio_state.sinks)
end

local ANALOG_PORTS = {
    output = { speaker = "Speakers", headphones = "Headphones", headset = "Headset", line = "Line out" },
    input = { mic = "Built-in mic", headset = "Headset mic", line = "Line in" },
}

-- What a person calls an `AudioDevice`: a Bluetooth device's own
-- name, "TV / Monitor" for HDMI, "Speakers" or "Headphones" for an analog jack, else its name
-- without redundant ALSA words.
-- ponytail: HDMI never names its display. PipeWire's routes here carry only `port.type`, the
-- availability group and an icon name, and the engine passes no route info on. A monitor name from
-- the ELD in `mantle.audio` is the upgrade.
function audio.device_name(device)
    if device == nil then
        return nil
    end
    local node = device.node_name or ""
    if device.bus == "bluetooth" then
        return device.name
    elseif is_hdmi(device, node) then
        local extra = node:match("%-extra(%d+)$")
        return "TV / Monitor" .. (extra and " " .. (tonumber(extra) + 1) or "")
    end
    local jack = node:find("analog") and device.port
        and ANALOG_PORTS[node:match("^alsa_input") and "input" or "output"][device.port]
    if jack then
        return jack
    end
    local name = device.name or ""
    name = name:gsub("%s*[Hh]igh [Dd]efinition [Aa]udio [Cc]ontroller", ""):gsub("%s*H?D? ?[Aa]udio [Cc]ontroller", "")
    name = name:gsub("%s*[Dd]igital [Ss]tereo", ""):gsub("%s*[Aa]nalog [Ss]tereo", "")
    name = name:gsub("%s*%(HDMI%)", " HDMI"):gsub("%s*%(S/PDIF%)", " S/PDIF"):gsub("%s*%(IEC958%)", " S/PDIF")
    name = name:gsub("%s+", " "):match("^%s*(.-)%s*$")
    return name ~= "" and name or device.name
end

-- "Used by A", "Used by A and B" or "Used by A +2" for `PrivacyUser`s, `nil` for none.
function audio.used_by(users)
    local count = #(users or {})
    if count == 0 then
        return nil
    elseif count == 1 then
        return "Used by " .. users[1].app_name
    elseif count == 2 then
        return string.format("Used by %s and %s", users[1].app_name, users[2].app_name)
    end
    return string.format("Used by %s +%d", users[1].app_name, count - 1)
end

-- `audio.audio_device_glyph`'s hints, strongest first: `{ field, pattern, glyph, input glyph? }`.
local AUDIO_DEVICE_HINTS = {
    { "port",        "headset",     "headset" },
    { "port",        "headphones",  "headphones" },
    { "port",        "hdmi",        "television" },
    { "port",        "displayport", "television" },
    { "form_factor", "headset",     "headset" },
    { "form_factor", "hands%-free", "headset" },
    { "form_factor", "headphone",   "headphones", "headset" },
    { "form_factor", "tv",          "television" },
    { "form_factor", "webcam",      "webcam" },
    { "form_factor", "handset",     "phone" },
    { "bus",         "usb",         "usb" },
}

-- Glyph for an `AudioDevice`: its hint, else the mic or speaker.
function audio.audio_device_glyph(device, is_input)
    for _, hint in ipairs(AUDIO_DEVICE_HINTS) do
        local value = device and device[hint[1]]
        if value and value:find(hint[2]) then
            return icons[is_input and hint[4] or hint[3]]
        end
    end
    return is_input and icons.mic or icons.speaker
end

-- The default output's glyph. Takes the raw audio payload, not a signal; callers choose when to
-- read it. Font glyphs let the OSD tint the volume icon.
function audio.volume_glyph(audio_state)
    local sink = audio.default_sink(audio_state)
    if sink == nil or sink.volume == nil then
        return icons.vol_none
    elseif sink.muted then
        return icons.vol_muted
    end
    local percent = sink.volume
    if percent < 1 then
        return icons.vol_zero
    elseif percent < 66 then
        return icons.vol_low
    end
    return icons.vol_high
end

audio.DIRECTIONS = {
    { port = "output", devices = "sinks",   is_input = false },
    { port = "input",  devices = "sources", is_input = true },
}

-- The `output:` or `input:` part of a profile name, e.g. `hdmi-stereo-extra1`.
local function part(name, which)
    return name:match(which .. ":([^+]+)")
end

-- Labels for ALSA outputs, keyed by the output part without its `-extraN` suffix.
local OUTPUT_LABELS = {
    ["analog-stereo"] = "Speakers",
    ["hdmi-stereo"] = "HDMI",
    ["hdmi-surround"] = "HDMI 5.1",
    ["hdmi-surround71"] = "HDMI 7.1",
}

-- `hdmi-stereo-extra1` is `hdmi-stereo` and the number `2`.
local function split_extra(output)
    local base, extra = output:match("^(.-)%-extra(%d+)$")
    return base or output, extra and tonumber(extra) + 1
end

local function numbered(label, number)
    return number and string.format("%s %d", label, number) or label
end

-- A profile's short label: its codec, a known output, else its description without the
-- "Output + … Input" tail.
local function profile_label(profile)
    if profile.codec then
        return profile.codec
    end
    local output = part(profile.name, "output")
    if output then
        local base, number = split_extra(output)
        local label = OUTPUT_LABELS[base] or (base:match("^iec958") and "Optical")
        if label then
            return numbered(label, number)
        end
    end
    local cleaned = profile.description:gsub("%s*%+.*$", ""):gsub("%s+Output$", "")
    return audio.device_name({ name = cleaned }) or cleaned
end

-- How a device connects, for its card's subtitle and its picker row: "Bluetooth", "USB", "HDMI",
-- "Built-in", or `nil` for a virtual one.
function audio.device_kind(device)
    local node = device.node_name or ""
    if device.bus == "bluetooth" then
        return "Bluetooth"
    elseif device.bus == "usb" then
        return "USB"
    elseif is_hdmi(device, node) then
        return "HDMI"
    elseif node:find("^alsa_") then
        return "Built-in"
    end
end

-- What the output picker calls a profile, matching `audio.device_name` on the sink it makes.
local function output_name(profile)
    local output = part(profile.name, "output")
    local base, number = split_extra(output or "")
    if base:match("^hdmi") then
        return numbered("TV / Monitor", number)
    end
    return profile_label(profile)
end

-- One choice per output, in card order: no `off`, `pro-audio`, input-only or unplugged profile
-- (the active one stays), and on a Bluetooth card only codecs. Of the profiles sharing a label the
-- active one wins, then one that keeps the microphone, so switching output keeps the input.
-- Each: `{ index, label, active, available, output, surround, profile, rank }`.
local function profile_choices(card)
    local place, choices = {}, {}
    for _, profile in ipairs(card.profiles) do
        local output = part(profile.name, "output")
        local active = profile.index == card.active
        if (profile.available or active) and (card.mac and profile.codec or not card.mac and output) then
            local label = profile_label(profile)
            local rank = active and 2 or part(profile.name, "input") and 1 or 0
            local at = place[label] or #choices + 1
            place[label] = at
            if choices[at] == nil or rank > choices[at].rank then
                choices[at] = {
                    index = profile.index,
                    label = label,
                    active = active,
                    available = profile.available,
                    output = output,
                    surround = output ~= nil and output:find("surround") ~= nil,
                    profile = profile,
                    rank = rank,
                }
            end
        end
    end
    return choices
end

-- "Stereo", "5.1" or "7.1" for an ALSA output part's layout, else `nil`.
local function layout(output)
    local base = split_extra(output)
    local front, rear = base:match("surround%-?(%d)(%d)$")
    if base:match("stereo$") then
        return "Stereo"
    elseif front then
        return front .. "." .. rear
    elseif base:match("surround$") then
        return "5.1"
    end
end

-- The active profile and its siblings, as one segmented bar: a Bluetooth card's codecs, or an ALSA
-- output's channel layouts: `{ card, mac, choices, labels, active }`, `nil` with fewer than two. `labels`
-- and the `active` one are what the bar takes; each choice is `{ label, index, active, output }`.
function audio.variants(card)
    local choices = profile_choices(card)
    local current = util.find(choices, function(choice) return choice.active end)
    if current == nil then
        return nil
    end
    local function family(choice)
        local base, number = split_extra(choice.output or "")
        return (base:match("^(%a+)") or base) .. (number or "")
    end
    local out, labels, active = {}, {}, ""
    for _, choice in ipairs(choices) do
        local label = card.mac and choice.label or family(choice) == family(current) and layout(choice.output)
        if label then
            out[#out + 1] = { label = label, index = choice.index, active = choice.active, output = choice.output }
            labels[#labels + 1] = label
            active = choice.active and label or active
        end
    end
    if #out < 2 then
        return nil
    end
    return { card = card.device, mac = card.mac ~= nil, choices = out, labels = labels, active = active }
end

-- A device's ports to switch between: plugged, of its direction, working under the active profile
-- (which `set_port` requires). `nil` with fewer than two.
-- ponytail: a `CardPort` names no device, so a card with two devices of one direction offers no
-- ports. A port-to-node mapping in `mantle.audio` is the upgrade.
function audio.device_ports(state, device, direction)
    local card = util.find(state.cards, function(card) return card.device == device.card end)
    local siblings = util.filter(state[direction.devices], function(other) return other.card == device.card end)
    if card == nil or #siblings > 1 then
        return nil
    end
    local ports = util.filter(card.ports, function(port)
        return port.direction == direction.port and port.available
            and util.find(port.profiles, function(index) return index == card.active end) ~= nil
    end)
    if #ports < 2 then
        return nil
    end
    local choices = {}
    for _, port in ipairs(ports) do
        -- The card's own name for the jack, as `audio.device_name` says it, unless two share a type.
        local twins = util.filter(ports, function(other) return other.type == port.type end)
        choices[#choices + 1] = {
            index = port.index,
            type = port.type,
            label = #twins == 1 and ANALOG_PORTS[direction.port][port.type] or port.description,
            active = port.active,
        }
    end
    return choices
end

-- The first plugged profile of a Bluetooth card whose name starts with `prefix`. PipeWire's bare
-- `a2dp-sink` is its preferred codec, so an exact match wins.
local function bluetooth_profile(card, prefix)
    local exact = util.find(card.profiles, function(profile)
        return profile.available and profile.name == prefix
    end)
    return exact or util.find(card.profiles, function(profile)
        return profile.available and profile.name:sub(1, #prefix) == prefix
    end)
end

-- Picker entries that switch a card's profile to make a new device of `direction`, for cards that
-- have none: `{ card, index, title, icon, available, suffix }`. `suffix` is the end of the
-- `node_name` the new device gets, `nil` on Bluetooth, where the card alone identifies it.
-- Surround layouts stay in the Channels bar.
function audio.creators(state, direction)
    local out = {}
    for _, card in ipairs(state.cards) do
        local has_device = util.find(state[direction.devices], function(device)
            return device.card == card.device
        end) ~= nil
        local active = util.find(card.profiles, function(profile) return profile.index == card.active end)
        if card.mac then
            local profile = not has_device and bluetooth_profile(card, direction.is_input and "headset-head-unit"
                or "a2dp-sink")
            if profile then
                out[#out + 1] = {
                    card = card.device,
                    index = profile.index,
                    title = direction.is_input and card.name .. " (headset)" or card.name,
                    icon = icons.headphones,
                }
            end
        elseif not direction.is_input then
            for _, choice in ipairs(profile_choices(card)) do
                if not choice.active and not choice.surround then
                    out[#out + 1] = {
                        card = card.device,
                        index = choice.index,
                        title = output_name(choice.profile),
                        icon = choice.output:find("^hdmi") and icons.television or icons.speaker,
                        available = choice.available,
                        suffix = choice.output,
                    }
                end
            end
        elseif not has_device then
            -- The same output with an input added, else an input-only profile when nothing plays.
            local keep = active and part(active.name, "output")
            local profile = util.find(card.profiles, function(profile)
                return profile.available and part(profile.name, "input") ~= nil
                    and part(profile.name, "output") == keep
            end)
            if profile then
                out[#out + 1] = {
                    card = card.device,
                    index = profile.index,
                    title = "Built-in mic",
                    suffix = part(profile.name, "input"),
                }
            end
        end
    end
    return out
end

--- Mutes or unmutes the one in use.
---@param side "sinks"|"sources"
function audio.toggle_mute(side)
    local device = audio.active_device((mantle.audio:get() or {})[side])
    if device then mantle.audio:toggle_mute(device.id) end
end

--- Whether the one in use is muted.
---@param side "sinks"|"sources"
function audio.muted(side)
    return mantle.audio:map(function(state)
        local device = audio.active_device(state[side])
        return device ~= nil and device.muted
    end, false)
end

for at, one in ipairs({
    { id = "mute",     side = "sinks",   thing = "sound",      words = "mute, unmute, silent", icon = icons.vol_muted },
    { id = "mute-mic", side = "sources", thing = "microphone", words = "mute, unmute",         icon = icons.mic_muted },
}) do
    local muted, name = audio.muted(one.side), util.humanize(one.thing)
    actions.add {
        id = one.id,
        name = "Mute " .. one.thing,
        icon = one.icon,
        group = "Switches",
        at = 5 + at,
        words = one.words,
        on = muted,
        verb = function() return (muted:get() and "Unmute " or "Mute ") .. one.thing end,
        run = function()
            audio.toggle_mute(one.side)
            return name .. (muted:get() and " on" or " muted")
        end,
    }
end

return audio
