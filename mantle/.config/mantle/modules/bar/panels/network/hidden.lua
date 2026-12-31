-- "Join a hidden network": its name first, then its password in the same fold. `hidden = true` makes the
-- engine treat the target as secured, since it cannot ask about a network it cannot see: a saved profile
-- answers, or `password_ssid` comes back and `network/password.lua` takes the buttons' place.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local join = require("lib.network_join")
local action_button = require("components.action_button")
local input = require("components.input")
local panel_row = require("components.panel_row")
local password = require("modules.bar.panels.network.password")

local name_field = focus_target("network-hidden-name")

---@param device Signal<WifiDeviceInfo?> The picked Wi-Fi adapter.
---@param asking Signal<boolean> The password field belongs here.
---@param height Signal<number> What the fold takes, the same as the list above gives up.
---@param visible Bound
---@param foot Bound
return function(device, asking, height, visible, foot)
    local function submit()
        local name, target = util.trim(join.hidden_draft:get()), device:get()
        if name == "" or not target then
            return
        end
        join.hidden_ssid:set(name)
        -- Enter empties the field.
        name_field:set_text(name)
        mantle.network:connect_device(name, true, target.id)
    end
    local buttons = row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = {
            action_button("Cancel", join.cancel, "network-hidden-cancel", { width = "fill", height = theme.control.lg }),
            action_button(util.choose(join.hidden_waiting, "Connecting", "Join"), submit, "network-hidden-join", {
                tone = "main",
                width = "fill",
                height = theme.control.lg,
                disabled = computed({ join.hidden_draft, join.hidden_waiting }, function(draft, waiting)
                    return waiting or util.trim(draft) == ""
                end),
            }),
        },
    }
    local shown = util.linger(join.hidden_open, theme.motion.resize.duration)
    return panel_row {
        slot = "network-hidden",
        top = theme.spacing.md,
        icon = icons.plus,
        title = "Join a hidden network",
        visible = visible,
        foot = foot,
        expanded = join.hidden_open,
        details = column {
            width = "fill",
            height = height,
            animate = { height = theme.motion.resize },
            spacing = theme.spacing.sm,
            -- Built on each open, so the field takes the keyboard as it appears.
            children = computed({ shown, asking }, function(open, wants_password)
                return open and {
                    input { field = textfield {
                        id = "name",
                        autofocus = true,
                        disabled = wants_password,
                        placeholder = "Network name",
                        accessible_name = "Network name",
                        focus_target = name_field,
                        initial_text = join.hidden_draft,
                        on_change = function(typed) join.hidden_draft:set(typed) end,
                        on_submit = submit,
                        on_cancel = join.cancel,
                    }, slot = "network-hidden-name" },
                    wants_password and password.node or buttons,
                } or {}
            end),
        },
    }
end
