-- The one password field of the network panel, under the row it is for or in the hidden network's fold. One,
-- because the engine arms a surface's only secure field by itself and refuses to pick between two.
--
-- Typed passwords never reach this VM: `secure_submit` keeps keystrokes in a native buffer, so Join carries
-- `submits_secure` and nothing here can tell whether the field is empty.
local theme = require("config.theme")
local util = require("lib.util")
local join = require("lib.network_join")
local cell = require("components.cell")
local action_button = require("components.action_button")
local input = require("components.input")

local joining = computed({ mantle.network, join.asked }, function(network, ssid)
    return ssid ~= "" and network.connecting_ssid == ssid
end, false)

local wrong = computed({ join.failed_once, joining }, function(failed, trying) return failed and not trying end)

local words = computed({ mantle.network, joining }, function(network, trying)
    local error = network.connect_error
    if trying then return "Trying again" end
    return error and error.message ~= "wrong password" and util.sentence(error.message) or "Wrong password. Try again."
end, "")

local FIELD = theme.control.lg

-- A row for the message, so the rows below stay on the list's own steps.
local height = util.choose(join.failed_once, FIELD * 2, FIELD + theme.spacing.sm)

local node = column {
    width = "fill",
    height = height,
    -- The clip keeps the field's ring.
    margin = { left = -theme.spacing.md, right = -theme.spacing.md },
    padding = { left = theme.spacing.md, right = theme.spacing.md },
    clip = "box",
    spacing = theme.spacing.xs,
    animate = { height = { duration = theme.motion.resize.duration, easing = theme.motion.resize.easing, from = 0 } },
    children = {
        row {
            width = "fill",
            spacing = theme.spacing.sm,
            children = {
                input { invalid = wrong, field = textfield {
                    placeholder = "Password",
                    accessible_name = "Password",
                    secure_submit = { capability = "network", action = "connect" },
                    on_cancel = join.cancel,
                } },
                action_button("Join", nil, "network-join", {
                    tone = "main", height = FIELD, submits_secure = true, visible = util.choose(joining, false, true),
                }),
                action_button("Cancel", join.cancel, "network-join-cancel", { height = FIELD, visible = joining }),
            },
        },
        cell(words, util.choose(joining, theme.DIM, theme.RED), theme.font.xs, { width = "fill", visible = join.failed_once }),
    },
}

return { node = node, height = height }
