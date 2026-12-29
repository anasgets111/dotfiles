-- The phone panel's settings fold: what a linked phone shares with this PC, and the commands phones can run here.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local cell = require("components.cell")
local toggle = require("components.toggle")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local panel_row = require("components.panel_row")
local action_button = require("components.action_button")
local segmented = require("components.segmented")
local commands = require("modules.bar.panels.phone.commands")

local android = mantle.android_connect
local M = {}

-- A switch flips `disabled_plugins`, which drops the connection so the phone learns it.
local PLUGINS = {
    { label = "Notifications",                plugin = "notification" },
    { label = "Control music from the phone", plugin = "mpris" },
    { label = "Mute sound during calls",      plugin = "telephony" },
    { label = "Let this PC ring the phone",   plugin = "findmyphone" },
    { label = "Browse phone files",           plugin = "sftp" },
    { label = "Receive files from phone",     plugin = "share" },
}
-- One choice over two settings: "Off" is the plugin, and the others the daemon's own `autoShare`, which
-- needs no reconnect.
local CLIPBOARD = { "Off", "When I click", "Always" }

function M.enabled(device, plugin)
    return util.find(device.disabled_plugins, function(off) return off == plugin end) == nil
end

local enabled = M.enabled

M.open = disclosure.state("phone_settings_open", false)
M.open:on_change(function(on)
    if not on then commands.adding:set(false) end
end)

---@param linked Signal<table[]> The linked phones, sorted.
function M.fold(linked)
    local picked = disclosure.state("phone_settings_for", "")
    local phone = computed({ linked, picked }, function(devices, id)
        return util.find(devices, function(device) return device.id == id end) or devices[1] or false
    end, false)
    local reconnecting = phone:map(function(device) return device and device.reconnecting end)

    -- Two or more linked phones: the settings follow the chosen one.
    local chooser = segmented {
        slot = "phone-settings-device",
        options = linked:map(function(devices)
            return util.map(devices, function(device) return device.id end)
        end),
        format = function(id)
            local device = util.find(linked:get(), function(candidate) return candidate.id == id end)
            return device and device.name or ""
        end,
        value = phone:map(function(device) return device and device.id end),
        on_select = function(id) picked:set(id) end,
        visible = linked:map(function(devices) return #devices > 1 end),
    }

    local shared = {
        section_header("Clipboard", { top = theme.spacing.xs }),
        segmented {
            slot = "phone-clipboard",
            options = CLIPBOARD,
            value = phone:map(function(device)
                return device and (not enabled(device, "clipboard") and "Off"
                    or device.clipboard_auto_share and "Always" or "When I click")
            end),
            on_select = function(mode)
                local device = phone:get()
                if not device then return end
                if enabled(device, "clipboard") ~= (mode ~= "Off") then
                    android:set_plugin_enabled(device.id, "clipboard", mode ~= "Off")
                end
                if mode ~= "Off" then
                    android:set_clipboard_auto_share(device.id, mode == "Always")
                end
            end,
        },
        section_header("Shared with this PC", {
            top = theme.spacing.md,
            trailing = util.choose(reconnecting, "Reconnecting", "A change reconnects the phone"),
        }),
    }
    for _, entry in ipairs(PLUGINS) do
        local on = phone:map(function(device) return device and enabled(device, entry.plugin) end)
        shared[#shared + 1] = panel_row {
            title = entry.label,
            trailing = toggle(on, function(value)
                local device = phone:get()
                if device then android:set_plugin_enabled(device.id, entry.plugin, value) end
            end, "phone-plugin-" .. entry.plugin),
        }
    end
    shared[#shared + 1] = row {
        width = "fill",
        align_v = "center",
        margin = { top = theme.spacing.xs, bottom = theme.spacing.xl },
        children = {
            cell(phone:map(function(device) return device and "Paired with " .. device.name or "" end), theme.DIM,
                theme.font.xs, { width = "fill", align_v = "center" }),
            action_button("Forget", function()
                local device = phone:get()
                if device then android:unpair(device.id) end
            end, "phone-forget", { confirm = "Forget?" }),
        },
    }

    local command_rows = computed({ android, commands.adding }, function(state, form_open)
        return state.available and commands.items(state.commands, form_open) or {}
    end, {})

    return panel_row {
        slot = "phone-settings",
        icon = icons.settings,
        title = "Phone settings",
        top = theme.spacing.md,
        visible = android:map(function(state) return state.available end, false),
        expanded = M.open,
        details = column {
            width = "fill",
            children = {
                chooser,
                column {
                    width = "fill",
                    visible = phone:map(function(device) return device ~= false end),
                    -- A second change would cut the reconnect short.
                    hittable = util.choose(reconnecting, false, true),
                    opacity = util.choose(reconnecting, theme.opacity.disabled, 1),
                    children = shared,
                },
                section_header("Commands the phone can run here"),
                section_list(command_rows, "phone_commands", commands.row, { row_height = theme.control.xl }),
            },
        },
    }
end

return M
