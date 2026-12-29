-- Polkitd's authorization prompt; reading `mantle.polkit` registers this shell as the session
-- agent. `secure_submit` keeps the password in a native buffer no callback can read, and
-- Allow submits like Enter. Its own Overlay surface, since it must take the
-- keyboard over anything, with `modal.lua`'s motion so it opens like every other dialog.
local theme = require("config.theme")
local util = require("lib.util")
local password = require("lib.password")
local cell = require("components.cell")
local dialog_title = require("components.dialog_title")
local input = require("components.input")
local panel_row = require("components.panel_row")
local panel_card = require("components.panel_card")
local action_button = require("components.action_button")
local modal = require("components.modal")
local scrim = require("components.scrim")

local active = mantle.polkit:map(function(polkit)
    return polkit.active
end, false)

-- The last request, so the card keeps its words while it fades out.
local asked = util.hold(mantle.polkit:map(function(polkit) return polkit.active and polkit or nil end), false)
local function of(read, otherwise)
    return asked:map(function(polkit) return polkit and read(polkit) or otherwise or "" end)
end

local function cancel()
    mantle.polkit:cancel()
end

-- Mapped through the card's exit fade.
local shown = util.linger(active, theme.animation_ms)

-- polkit quotes `like this'; pair them.
local message = of(function(polkit) return (polkit.message:gsub("`([^`']*)'", "“%1”")) end)
-- "Authentication is required to update the system" as "Update the system"; the whole of it is under Details.
local title = message:map(function(text)
    local action = text:match("^Authentication is %a+ to (.+)$") or text
    return action:sub(1, 1):upper() .. action:sub(2):gsub("%.$", "")
end)

local function account(polkit)
    local who = util.find(polkit.identities, function(identity) return identity.uid == polkit.identity end)
    return who and who.name ~= "" and who.name or tostring(polkit.identity)
end

local open = state("polkit_details", false)
mantle.polkit:on_change(function(polkit, previous)
    if polkit.active and not (previous and previous.active) then open:set(false) end
end)

local attempt = password("polkit", { wrong = "Wrong password. Try again." })

local field = input {
    invalid = attempt.failed,
    field = textfield {
        placeholder = "Password",
        accessible_name = "Password",
        secure_submit = { capability = "polkit", action = "authenticate" },
        on_cancel = cancel,
    },
}
field.translate = { x = 0, y = 0 }
field.animate = attempt.shake:map(function(shake) return { background = theme.motion.hover, translate = shake } end)

local caps = mantle.keyboard:map(function(keyboard) return keyboard.caps_lock end, false)

local function gap(height)
    return rect { height = height }
end

return panel {
    id = "polkit_dialog",
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    namespace = "mantle-polkit",
    layer = "overlay",
    anchor = { top = true, bottom = true, left = true, right = true },
    visible = shown,
    -- Exclusive while open: the sole `secure_submit` field is armed on keyboard focus, so no click
    -- is needed (see `modules/global/lock.lua`).
    keyboard_interactivity = util.choose(shown, "exclusive", "none"),
    child = rect {
        width = "fill",
        height = "fill",
        children = {
            -- Blurred, so the window that asked cannot compete with the question.
            scrim(active, { compositor_blur = active }),
            modal({ kind = "polkit", showing = active, card = panel_card({
                row {
                    width = "fill",
                    spacing = theme.spacing.md,
                    align_v = "center",
                    children = {
                        icon {
                            name = of(function(polkit) return polkit.icon_name end),
                            size = theme.icon.xl,
                            visible = asked:map(function(polkit) return polkit and polkit.icon_name ~= "" end),
                        },
                        dialog_title(title),
                    },
                },
                gap(theme.spacing.xs),
                cell(of(function(polkit)
                    local name = account(polkit)
                    return name == os.getenv("USER") and "Enter your password to allow it"
                        or string.format("Enter the password of %s to allow it", name)
                end), theme.DIM, theme.font.sm, { width = "fill", wrap = "word" }),
                gap(theme.spacing.lg),
                field,
                row {
                    width = "fill",
                    margin = { top = theme.spacing.xs },
                    spacing = theme.spacing.sm,
                    visible = computed({ attempt.feedback, caps }, function(words, on) return words ~= "" or on end),
                    children = {
                        -- A lockout says how long it lasts at the end.
                        cell(attempt.feedback, util.choose(attempt.failed, theme.RED, theme.DIM), theme.font.xs,
                            { width = "fill", wrap = "word", max_lines = 4 }),
                        cell("Caps Lock is on", theme.YELLOW, theme.font.xs, { bold = true, visible = caps }),
                    },
                },
                -- What is being granted, so a vague message can still be judged.
                panel_row {
                    slot = "polkit-details",
                    title = "Details",
                    color = theme.DIM,
                    top = theme.spacing.xs,
                    expanded = open,
                    details = column {
                        width = "fill",
                        spacing = theme.spacing.xs,
                        padding = { top = theme.spacing.xs, bottom = theme.spacing.sm },
                        children = {
                            cell(message, theme.FG, theme.font.xs, { width = "fill", wrap = "word" }),
                            cell(of(function(polkit) return polkit.action_id end), theme.DIM, theme.font.xs,
                                { width = "fill", wrap = "word", font = theme.mono_font }),
                            cell(of(function(polkit) return "As " .. account(polkit) end), theme.DIM, theme.font.xs,
                                { width = "fill" }),
                        },
                    },
                },
                row {
                    width = "fill",
                    margin = { top = theme.spacing.md },
                    spacing = theme.spacing.sm,
                    homogeneous = true,
                    children = {
                        action_button("Cancel", cancel, "polkit-cancel", { width = "fill", height = theme.control.lg }),
                        action_button("Allow", nil, "polkit-authenticate", {
                            tone = "main",
                            width = "fill",
                            height = theme.control.lg,
                            spinning = attempt.busy,
                            submits_secure = util.choose(attempt.busy, false, true),
                        }),
                    },
                },
            }, {
                width = theme.panel_width,
                tone = "dialog",
                padding = theme.spacing.xl,
                spacing = 0,
            }) }).node,
        },
    },
}
