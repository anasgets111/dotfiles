-- What a connection's Details fold holds: its DNS choice, one line of facts or what went wrong, and Forget.
-- `lib/network_dns.lua` holds the DNS rules.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local network_dns = require("lib.network_dns")
local cell = require("components.cell")
local section_header = require("components.section_header")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local input = require("components.input")

-- Each connection's profile carries its own servers. One editor at a time: `editing` names the connection
-- whose Custom field is open, and the panel takes the keyboard for it.
local editing = disclosure.state("network_dns_editing", "")
local dns_error = disclosure.state("network_dns_error", "")
local draft = state("network_dns_draft", "")

local M = { editing = editing }

-- How many list rows the open fold takes, so the list can give up as many.
function M.rows(which, expanded)
    return computed({ expanded, editing }, function(open, current)
        return not open and 0 or current == which and 4 or 3
    end)
end

---@param which string
---@param opts { profile: Signal, dns: Signal<string[]>, facts?: Signal<string>, forget?: fun() } `dns` is the device's servers, the router's included.
---@param rows Signal<integer> `M.rows` of the same fold.
function M.fold(which, opts, rows)
    local profile = opts.profile
    local open = util.is(editing, which)
    local function apply(choice, lists)
        local target = profile:get()
        if target then
            mantle.network:update_profile(target.uuid, network_dns.edit(target, choice, lists))
            mantle.network:reapply_profile(target.uuid)
        end
    end
    local field = focus_target("network-dns-" .. which)
    local function submit()
        local text = draft:get()
        local lists, bad = network_dns.parse(text)
        if not lists then
            dns_error:set(bad == "" and "Enter an address like 9.9.9.9" or
                string.format("“%s” is not an address like 9.9.9.9", bad))
            -- Enter empties the field.
            field:set_text(text)
            return
        end
        editing:set("")
        apply("Custom", lists)
    end
    -- What was typed wrong, or NetworkManager's own refusal.
    local problem = computed({ mantle.network_profiles, profile, dns_error, open }, function(state, target, typed, here)
        local refused = state.error
        return here and typed ~= "" and typed
            or refused and target and refused.uuid == target.uuid and util.sentence(refused.message) or ""
    end, "")
    local line = computed({ problem, profile, opts.dns, opts.facts or "" }, function(wrong, target, live, facts)
        return wrong ~= "" and wrong or network_dns.summary(target, live) .. (facts ~= "" and ", " .. facts or "")
    end)
    return column {
        width = "fill",
        min_height = rows:map(function(count) return math.max(3, count) * theme.control.lg end),
        children = {
            section_header("DNS", { top = theme.spacing.xs }),
            segmented {
                slot = "network-dns-" .. which,
                options = network_dns.CHOICES,
                value = computed({ profile, open }, function(target, custom)
                    return custom and "Custom" or network_dns.choice(target)
                end),
                on_select = function(choice)
                    dns_error:set("")
                    draft:set(table.concat(network_dns.servers(profile:get()), ", "))
                    editing:set(choice == "Custom" and which or "")
                    if choice ~= "Custom" then
                        apply(choice)
                    end
                end,
            },
            -- Built on each open, so `initial_text` seeds the field with the servers saved by then.
            column {
                width = "fill",
                children = open:map(function(custom)
                    return custom and { row {
                        width = "fill",
                        margin = { top = theme.spacing.sm },
                        spacing = theme.spacing.sm,
                        children = {
                            input {
                                invalid = util.choose(util.is(dns_error, ""), false, true),
                                field = textfield {
                                    autofocus = true,
                                    accessible_name = "DNS servers",
                                    placeholder = "9.9.9.9, 1.1.1.1",
                                    initial_text = draft,
                                    focus_target = field,
                                    -- Enter empties the field after `on_submit`; that change must not clear the error.
                                    on_change = function(text)
                                        if text ~= "" then dns_error:set("") end
                                        draft:set(text)
                                    end,
                                    on_submit = submit,
                                    on_cancel = function() editing:set("") end,
                                },
                            },
                            action_button("Save", submit, "network-dns-save-" .. which, { height = theme.control.lg }),
                        },
                    } } or {}
                end),
            },
            row {
                width = "fill",
                margin = { top = theme.spacing.sm },
                min_height = theme.control.md,
                spacing = theme.spacing.sm,
                align_v = "center",
                children = {
                    cell(line, util.choose(util.is(problem, ""), theme.DIM, theme.RED), theme.font.xs,
                        { width = "fill", align_v = "center", wrap = "word", max_lines = 2 }),
                    opts.forget and action_button("Forget", opts.forget, "network-forget-" .. which, { confirm = "Forget?" }),
                },
            },
        },
    }
end

return M
