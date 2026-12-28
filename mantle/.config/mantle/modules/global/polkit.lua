-- Polkitd's authorization prompt; reading `mantle.polkit` registers this shell as the session
-- agent. `secure_submit` keeps the password in a native buffer no callback can read, and
-- Authenticate submits like Enter. Its own Overlay surface, since it must take the
-- keyboard over anything, with `modal.lua`'s motion so it opens like every other dialog.
local theme = require("config.theme")
local util = require("lib.util")
local panel_card = require("components.panel_card")
local action_button = require("components.action_button")
local password_prompt = require("components.password_prompt")
local modal = require("components.modal")
local scrim = require("components.scrim")

local active = mantle.polkit:map(function(polkit)
    return polkit.active
end, false)

-- The last request, so the card keeps its words while it fades out.
local asked = util.hold(mantle.polkit:map(function(polkit) return polkit.active and polkit or nil end))

-- Passwords are typed in the first layout; the last prompt to close brings the other one back. Here
-- and not in `lib/`: reading `mantle.polkit` registers the agent, and the login screen loads `lib/`.
local layout_before = state("layout_before_prompt", 0)
computed({ active, mantle.lock:map(function(lock) return lock.active end, false) }, function(asking, locked)
    return asking or locked
end):on_change(function(prompting)
    local keyboard = mantle.keyboard:get()
    local index = prompting and keyboard and keyboard.active_layout_index or 0
    if index > 0 then
        mantle.keyboard:switch_layout(0)
    elseif not prompting and layout_before:get() > 0 then
        mantle.keyboard:switch_layout(layout_before:get())
    end
    layout_before:set(index)
end)

local function cancel()
    mantle.polkit:cancel()
end

-- Mapped through the card's exit fade.
local shown = util.linger(active, theme.animation_ms)

return panel {
    id = "polkit_dialog",
    -- One instance, on the output the compositor picks at each show.
    output = "active",
    namespace = "mantle-polkit",
    layer = "overlay",
    anchor = { top = true, bottom = true, left = true, right = true },
    width = "fill",
    height = "fill",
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
                password_prompt({
                    capability = "polkit",
                    slot = "polkit-authenticate",
                    font_size = theme.font.md,
                    on_cancel = cancel,
                    badge = icon {
                        name = util.label(asked, function(polkit)
                            return polkit.icon_name ~= "" and polkit.icon_name or "dialog-password"
                        end),
                        size = theme.icon.lg,
                        align_h = "center",
                        align_v = "center",
                    },
                    -- polkit quotes `like this'; pair them.
                    title = util.label(asked, function(polkit)
                        return (polkit.message:gsub("`([^`']*)'", "“%1”"))
                    end),
                    title_size = theme.font.md,
                    -- Whose password, then what is being granted, so a vague message can still be judged.
                    subtitle = util.label(asked, function(polkit)
                        local who = util.find(polkit.identities, function(identity)
                            return identity.uid == polkit.identity
                        end)
                        return string.format("As %s · %s", who and who.name ~= "" and who.name or polkit.identity,
                            polkit.action_id)
                    end),
                    footer = action_button("Cancel", cancel, "polkit-cancel", { tone = "quiet" }),
                    submit_label = "Authenticate",
                }),
            }, {
                width = theme.dialog_width,
                tone = "dialog",
                padding = theme.spacing.xl,
                radius = theme.radius.xl,
            }) }).node,
        },
    },
}
