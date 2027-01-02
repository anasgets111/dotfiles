-- Pairing prompt for the Supervisor's `org.bluez.Agent1`. A device in range can raise it, so it is a
-- top card with no scrim and no pointer grab; it takes the keyboard only for a PIN or passkey entry.
-- A code display's button only dismisses.
-- It moves like `components/modal.lua`'s cards: fade and drop in, rise out.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local dialog_title = require("components.dialog_title")
local input = require("components.input")
local panel_card = require("components.panel_card")
local action_button = require("components.action_button")
local card_motion = require("components.card_motion")

local request = mantle.bluetooth:map(function(bluetooth) return bluetooth.pairing_request end)

-- The last request, so the card keeps its words and buttons while it fades out after the answer.
local held = util.hold(request, false)

local function when(predicate)
    return held:map(function(asked)
        return asked and predicate(asked) or false
    end)
end

local function text(read)
    return held:map(function(asked)
        return asked and read(asked) or ""
    end)
end

-- What each kind asks for: a yes (`accept` labels its button), a typed secret (`entry` names it) or, for a
-- code to type on the device, neither.
local PROMPTS = {
    confirm = { title = "Pair with %s?", detail = "Pair only if the device shows the same code", accept = "Pair" },
    authorize = { title = "%s wants to pair", detail = "Accept only a device you are pairing right now", accept = "Pair", refuse = "Refuse" },
    service = { title = "%s wants to connect", detail = "The device is paired but not trusted", accept = "Allow", refuse = "Refuse" },
    display = { title = "Type this code on %s", detail = "Then press Enter on the device" },
    pin_entry = { title = "PIN for %s", detail = "Letters or digits, up to 16", entry = "PIN" },
    passkey_entry = { title = "Passkey for %s", detail = "Up to 6 digits", entry = "Passkey" },
}

local function is_entry(asked)
    return PROMPTS[asked.kind].entry ~= nil
end

-- Answers by MAC; the Supervisor ignores a yes in a request's first moments (`ACCEPT_GRACE`).
local function answer(accept)
    return function()
        local asked = request:get()
        if asked ~= nil then
            mantle.bluetooth:answer_pairing(asked.mac, accept)
        end
    end
end

local entry = when(is_entry)

local asks = when(function(asked) return PROMPTS[asked.kind].accept ~= nil end)

local showing = request:map(function(asked)
    return asked ~= nil
end)

local has_code = when(function(asked) return asked.code ~= nil end)
local title = text(function(asked)
    return string.format(PROMPTS[asked.kind].title, util.name(asked.name ~= "" and asked.name or asked.mac))
end)
-- A code is the big thing on its card, so its title stays small.
local heading = dialog_title(title)
heading.visible = util.choose(has_code, false, true)

-- A PIN may have 16 characters, and every one must show.
local function code(size, long)
    return cell(text(function(asked)
        -- Six digits read in two halves.
        return (asked.code or ""):gsub("^(%d%d%d)(%d%d%d)$", "%1 %2")
    end), theme.FG, size, {
        bold = true,
        width = "fill",
        wrap = "word",
        visible = when(function(asked) return asked.code ~= nil and (#asked.code > 10) == long end),
    })
end

local field = input {
    field = textfield {
        placeholder = text(function(asked)
            return PROMPTS[asked.kind].entry or ""
        end),
        accessible_name = "Bluetooth PIN or passkey",
        secure_submit = request:map(function(asked)
            if asked ~= nil and is_entry(asked) then
                return { capability = "bluetooth", action = "pair", name = asked.id .. "/" .. asked.mac }
            end
            return nil
        end),
        on_cancel = answer(false),
    },
}
field.visible = entry

local function button(label, on_activate, name, opts)
    opts.width, opts.height = "fill", theme.control.lg
    return action_button(label, on_activate, "bluetooth-pairing-" .. name, opts)
end

return panel {
    id = "bluetooth_pairing",
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    namespace = "mantle-bluetooth-pairing",
    layer = "overlay",
    -- Top edge only. The protocol centres an axis with neither edge anchored, and with no `width` or
    -- `height` the surface is the card.
    anchor = { top = true },
    margin = { top = theme.dialog_top_margin },
    visible = util.linger(showing, theme.animation_ms),
    -- Exclusive while asking for a secret: the sole `secure_submit` field arms on keyboard focus.
    keyboard_interactivity = request:map(function(asked)
        return asked ~= nil and is_entry(asked) and "exclusive" or "none"
    end),
    child = rect(card_motion({
        children = { panel_card({
            cell(title, theme.FG, theme.font.md, {
                bold = true, width = "fill", wrap = "word", visible = has_code,
            }),
            heading,
            -- The name is the device's own choice, so the address stays beside it.
            cell(text(function(asked) return asked.mac end), theme.DIM, theme.font.xs, {
                width = "fill",
                font = theme.mono_font,
                visible = when(function(asked) return asked.name ~= "" end),
            }),
            rect { height = theme.spacing.lg },
            code(theme.font.xxl, false),
            code(theme.font.xl, true),
            field,
            rect {
                height = theme.spacing.xs,
                visible = when(function(asked) return asked.code ~= nil or is_entry(asked) end),
            },
            cell(text(function(asked)
                return PROMPTS[asked.kind].detail
            end), theme.DIM, theme.font.sm, { width = "fill", wrap = "word" }),
            row {
                width = "fill",
                margin = { top = theme.spacing.lg },
                homogeneous = true,
                spacing = theme.spacing.sm,
                children = {
                    button(text(function(asked) return PROMPTS[asked.kind].refuse or "Cancel" end), answer(false),
                        "reject", { visible = when(function(asked) return asked.kind ~= "display" end) }),
                    button(text(function(asked) return PROMPTS[asked.kind].accept or "" end), answer(true), "accept",
                        { tone = "main", visible = asks }),
                    button("Pair", nil, "submit", { tone = "main", submits_secure = true, visible = entry }),
                    button("Close", answer(false), "done",
                        { visible = when(function(asked) return asked.kind == "display" end) }),
                },
            },
        }, {
            width = theme.panel_width,
            tone = "dialog",
            padding = theme.spacing.xl,
            spacing = 0,
        }) },
    }, showing, { scale = false })),
}
