-- One sheet walks a join from a typed name through the wait to the password, retitled at each step:
-- a form per row would put a `secure_submit` field in every one. `lib/network_join.lua`'s
-- `credential_step` says which step is on screen, `hidden_join` whether the list stands aside.
--
-- `layout::secure_submit` counts only reachable fields, so an `autofocus` name field arms
-- normally; `modules/shell/panel_host.lua` asks for the keyboard for both.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local join = require("lib.network_join")
local cell = require("components.cell")
local spinner = require("components.spinner")
local action_button = require("components.action_button")
local input = require("components.input")
local callout = require("components.callout")

local step = join.credential_step

-- A failure keeps the sheet up here, rather than returning the error to the row it came from.
local sheet_title = util.bold(computed({ step, join.hidden_ssid, mantle.network }, function(current, name, network)
    local target = network.password_ssid or name
    if current == "name" then
        return "Hidden network"
    elseif current == "waiting" then
        return string.format("Connecting to “%s”", target)
    elseif current == "failed" then
        return string.format("Could not join “%s”", target)
    end
    return string.format("Connect to “%s”", target)
end, "Connect to “”"))

---@param device Signal<WifiDeviceInfo?> The picked Wi-Fi adapter, nil inside without one.
---@param error_message Bound The last failure's text.
return function(device, error_message)
    -- On the picked adapter; without one the flat action reports the missing hardware.
    local function join_hidden(name)
        local target = device:get()
        if target then
            mantle.network:connect_device(name, true, target.id)
        else
            mantle.network:connect(name, true)
        end
    end

    -- Enter, or Next. `hidden = true` makes the Supervisor write `802-11-wireless.hidden` and treat the
    -- target as secured, since a network it cannot see is one it cannot ask about: either a saved
    -- profile answers or `password_ssid` comes back and this sheet asks for the rest. The name is kept
    -- for the title and Retry. Submitting nothing is not an attempt to join "".
    local function submit_hidden_name()
        local name = util.trim(join.hidden_draft:get())
        if name == "" then
            return
        end
        join.hidden_ssid:set(name)
        join_hidden(name)
    end

    -- Typed passwords never reach this VM: `secure_submit` keeps keystrokes in
    -- a native buffer and sends a `("network", "connect")` envelope, so `submits_secure = true` is the only
    -- password path. The engine focuses a surface's *sole* secure field and refuses to guess between
    -- two, so the name field is plain; only shown fields are armed, letting each step take the
    -- keyboard while the other is down.
    return column {
        width = "fill",
        spacing = theme.spacing.sm,
        visible = step:map(function(current)
            return current ~= ""
        end),
        children = {
            cell(sheet_title, theme.FG, theme.font.sm, { width = "fill" }),
            -- `autofocus` rather than a click: `panel_host` turns keyboard `exclusive` on the same
            -- edge. The draft is stored per keystroke because Next has no other way to read it.
            input {
                visible = util.is(step, "name"),
                field = textfield {
                    autofocus = true,
                    placeholder = "Network name",
                    on_change = function(typed)
                        join.hidden_draft:set(typed or "")
                    end,
                    on_submit = submit_hidden_name,
                    -- Escape empties the field and releases the keyboard; take the sheet down too.
                    on_cancel = join.clear_network_prompts,
                },
            },
            input {
                visible = util.is(step, "password"),
                field = textfield {
                    placeholder = "Password",
                    secure_submit = { capability = "network", action = "connect" },
                    on_cancel = join.cancel_network_join,
                },
            },
            row {
                spacing = theme.spacing.xs,
                align_v = "center",
                visible = util.is(step, "waiting"),
                children = { spinner(util.is(step, "waiting"), theme.icon.md), cell("Connecting…", theme.DIM, theme.font.xs) },
            },
            -- Under the field, not at the card's top: the error belongs to the network being asked
            -- about. A password step carries one when NetworkManager rejected the last key.
            callout(icons.warning, error_message, {
                visible = computed({ step, mantle.network }, function(current, network)
                    return current == "failed"
                        or (current == "password" and network.connect_error ~= nil)
                end, false),
            }),
            row {
                width = "fill",
                align_h = "end",
                spacing = theme.spacing.sm,
                children = {
                    action_button("Cancel", join.cancel_network_join, "network-sheet-cancel", { tone = "quiet" }),
                    action_button("Next", submit_hidden_name, "network-sheet-next", {
                        tone = "accent",
                        visible = util.is(step, "name"),
                        disabled = join.hidden_draft:map(function(draft)
                            return util.trim(draft) == ""
                        end),
                    }),
                    -- No `on_activate`: its click *is* the field's Enter, the only path a password
                    -- has out of the Renderer.
                    action_button("Connect", nil, "network-sheet-connect",
                        { tone = "accent", submits_secure = true, visible = util.is(step, "password") }),
                    -- A failed attempt leaves no pending intent, so Retry is a fresh join.
                    action_button("Retry", function()
                        join_hidden(join.hidden_ssid:get())
                    end, "network-sheet-retry", { tone = "accent", glyph = icons.warning, visible = util.is(step, "failed") }),
                },
            },
        },
    }
end
