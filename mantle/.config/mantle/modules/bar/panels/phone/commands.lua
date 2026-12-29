-- The command list of the phone settings: what a paired phone can run on this PC, and the form that adds one.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local action_button = require("components.action_button")
local input = require("components.input")
local panel_row = require("components.panel_row")
local disclosure = require("lib.disclosure")

local android = mantle.android_connect
local M = {}

-- Whether the form shows. `panel_host` hands the bar the keyboard while it does.
M.adding = disclosure.state("phone_command_adding", false)
local adding = M.adding
local command_name = disclosure.state("phone_command_name", "")
local command_line = disclosure.state("phone_command_line", "")

-- However it closes, by a button, Escape or its own row, the drafts go with it.
adding:on_change(function(open)
    if not open then
        command_name:set("")
        command_line:set("")
    end
end)

local function close_form()
    adding:set(false)
end

local function submit_command()
    local name, line = util.trim(command_name:get()), util.trim(command_line:get())
    if name ~= "" and line ~= "" then
        android:add_command(name, line)
        close_form()
    end
end

-- Enter empties a field and then reports "", so a form not ready to send gets its text back, that
-- one report is skipped, and typing moves to the empty field.
local name_field, line_field = focus_target("phone-command-name"), focus_target("phone-command-line")
local restored = false
local function draft_change(draft)
    return function(typed)
        if restored then
            restored = false
            return
        end
        draft:set(typed or "")
    end
end
local function enter(field, other)
    return function(text)
        submit_command()
        if adding:get() then
            restored = true
            field:set_text(text)
            if util.trim(text) ~= "" then other:request() end
        end
    end
end

-- One list for every paired device, so it follows the devices rather than living under one.
function M.items(commands, form_open)
    local out = util.map(util.sorted_by_name(commands), function(command)
        return { kind = "command", command = command, key = "command-" .. command.id }
    end)
    out[#out + 1] = { kind = "add_command", key = "add-command" }
    if form_open then
        out[#out + 1] = {
            kind = "command_form",
            height = 2 * theme.control.lg + theme.control.md + 2 * theme.spacing.xs,
            key = "command-form",
        }
    end
    return out
end

function M.row(item)
    if item.kind == "command" then
        local command = item.command
        return panel_row {
            icon = icons.command,
            title = command.name,
            subtitle = command.command,
            trailing = action_button(nil, function()
                    android:remove_command(command.id)
                end, "phone-command-remove-" .. command.id,
                { size = "small", tone = "text", glyph = icons.trash, confirm = "Remove?" }),
        }
    end
    if item.kind == "add_command" then
        return panel_row {
            slot = "phone-command-add-row",
            icon = icons.plus,
            title = "Add command",
            subtitle = "A button on the phone that runs it here",
            expanded = adding,
        }
    end
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            input { slot = "phone-command-name", field = textfield {
                autofocus = true,
                placeholder = "Name on the phone",
                focus_target = name_field,
                on_change = draft_change(command_name),
                on_submit = enter(name_field, line_field),
                on_cancel = close_form,
            } },
            input { slot = "phone-command-line", field = textfield {
                placeholder = "Command, run with sh -c",
                focus_target = line_field,
                on_change = draft_change(command_line),
                on_submit = enter(line_field, name_field),
                on_cancel = close_form,
            } },
            row {
                width = "fill",
                spacing = theme.spacing.xs,
                children = {
                    action_button("Cancel", close_form, "phone-command-cancel", { width = "fill" }),
                    action_button("Add", submit_command, "phone-command-submit", {
                        tone = "main",
                        width = "fill",
                        disabled = computed({ command_name, command_line }, function(name, line)
                            return util.trim(name) == "" or util.trim(line) == ""
                        end),
                    }),
                },
            },
        },
    }
end

return M
