-- The DNS group inside the network panel's two cards. `lib/network_dns.lua` holds the rules.
local theme = require("config.theme")
local icons = require("config.icons")
local disclosure = require("lib.disclosure")
local network_dns = require("lib.network_dns")
local cell = require("components.cell")
local connection_card = require("components.connection_card")
local segmented = require("components.segmented")
local input = require("components.input")
local callout = require("components.callout")

-- Each card's profile carries its own servers. One editor at a time: `dns_editing` names the card
-- whose Custom field is open, and the panel takes the keyboard for it.
local dns_editing = disclosure.state("network_dns_editing", "")
local dns_error = disclosure.state("network_dns_error", "")

-- One group under the card's facts: the servers in use, the picker, the field behind Custom and
-- NetworkManager's refusal. `live` is the device's servers, the router's included.
local function group(which, profile, live)
    local editing = dns_editing:map(function(current) return current == which end)
    local function apply(choice, lists)
        local target = profile:get()
        if target then
            mantle.network:update_profile(target.uuid, network_dns.edit(target, choice, lists))
            mantle.network:reapply_profile(target.uuid)
        end
    end
    local field = focus_target("network-dns-" .. which)
    local function submit(text)
        local lists, bad = network_dns.parse(text)
        if not lists then
            dns_error:set(bad == "" and "Enter at least one server" or string.format("“%s” is not an IP address", bad))
            field:set_text(text)
            return
        end
        dns_editing:set("")
        apply("Custom", lists)
    end
    local refused = computed({ mantle.network_profiles, profile }, function(state, target)
        local error = state.error
        return error and target and error.uuid == target.uuid and error.message or ""
    end)
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            connection_card.facts({ { "DNS", computed({ profile, live }, network_dns.summary, "--") } }),
            segmented {
                slot = "network-dns-" .. which,
                height = theme.control.sm,
                options = network_dns.CHOICES,
                value = computed({ profile, editing }, function(target, open)
                    return open and "Custom" or network_dns.choice(target)
                end),
                on_select = function(choice)
                    dns_error:set("")
                    dns_editing:set(choice == "Custom" and which or "")
                    if choice ~= "Custom" then
                        apply(choice)
                    end
                end,
            },
            -- Built on each open, so `initial_text` seeds the field with the servers saved by then.
            column {
                width = "fill",
                spacing = theme.spacing.xs,
                children = editing:map(function(open)
                    return open and {
                        input {
                            error = dns_error,
                            field = textfield {
                                autofocus = true,
                                accessible_name = "DNS servers",
                                font_size = theme.font.xs,
                                placeholder = "Servers, such as 9.9.9.9, 2620:fe::fe",
                                initial_text = table.concat(network_dns.servers(profile:get()), ", "),
                                focus_target = field,
                                -- Enter empties the field after `on_submit`; that change must not clear the error.
                                on_change = function(text) if text ~= "" then dns_error:set("") end end,
                                on_submit = submit,
                                on_cancel = function() dns_editing:set("") end,
                            },
                        },
                        cell("Enter saves · Esc cancels", theme.DIM, theme.font.xs),
                    } or {}
                end),
            },
            callout(icons.warning, refused),
        },
    }
end

return { group = group, editing = dns_editing }
