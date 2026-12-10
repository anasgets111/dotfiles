-- One application's notifications as one card, shared by the popup stack and the history panel.
-- One layout: icon, title with its time, body with any picture, then the actions and reply across
-- the card. `opts.scope` changes only the ground, the time format, the clamp and the motion.
local theme = require("config.theme")
local icons = require("config.icons")
local notifications = require("lib.notifications")
local updates = require("lib.updates")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local input = require("components.input")
local reveal = require("components.reveal")

-- A popup leaves the way it came, off the right edge, accelerating as a departure does. History
-- records what happened, so its cards only fade; a slide there would end under the panel's padding.
local SLIDE_EXIT = {
    duration = theme.notification_slide_ms,
    easing = "in_cubic",
    translate = { x = theme.notification_width },
    opacity = 0,
}
-- Spans the exit, so the card below rises as the leaving one clears instead of landing under it.
local MOVE = { duration = theme.notification_slide_ms, easing = "in_out_cubic" }
local FADE_EXIT = { duration = theme.animation_ms, opacity = 0 }

-- How long a card waits behind the one above it, so four arriving at once do not read as one block.
local STAGGER_MS = 60

-- Members an unfolded popup group shows; a lone remainder is shown rather than counted.
local POPUP_MEMBERS = 3

-- A collapsed popup group's stacked sheets: how far each peeks and how far it is inset.
local SHEET_PEEK = theme.spacing.xs + theme.border_width
local SHEET_INSET = theme.spacing.sm

local CRITICAL_TINT = theme.with_opacity(theme.RED, theme.opacity.subtle)
local CRITICAL_HOVER = theme.with_opacity(theme.RED, theme.opacity.light)
local CRITICAL_EDGE = theme.with_opacity(theme.RED, theme.opacity.disabled)

-- Popup entry travels in from the right edge, fast off the mark and long to settle. Paint-only
-- `translate`, not `margin`, lays a `fill`-width card out once instead of re-wrapping it as it moves.
local function slide_in(delay)
    return {
        translate = {
            duration = theme.notification_slide_ms,
            easing = "out_quint",
            delay = delay,
            from = { x = theme.notification_width },
        },
        -- Hold the opacity too, so a waiting card is invisible where it waits. Shorter than the
        -- travel: the card is solid for the settle, not translucent while it is mostly in view.
        opacity = { duration = theme.animation_ms, easing = "out_quad", delay = delay, from = 0 },
        exit = SLIDE_EXIT,
        move = MOVE,
        background = theme.animation_ms,
    }
end

-- The time, and on hover the dismiss over it. The time fades rather than leaving, so its width
-- holds and nothing beside it reflows.
local function corner(content, colour, hovered, slot, on_close)
    local time = cell(content, colour, theme.font.sm, {
        align = "end",
        align_v = "center",
        animate = { opacity = theme.animation_ms },
    })
    time.opacity = util.choose(hovered, 0, 1)
    return rect {
        min_width = theme.control.sm,
        height = theme.control.sm,
        children = {
            time,
            row {
                width = "fill",
                align_h = "end",
                children = { panel_action_icon(icons.close, on_close, { slot = slot, visible = hovered }) },
            },
        },
    }
end

local function activate(notification)
    if notification.has_default_action then
        mantle.notifications:invoke_action(notification.id, "default")
    else
        mantle.notifications:dismiss(notification.id)
    end
end

-- The sender's icon, or its initial on a disc when it sends none. A critical card keeps it and
-- adds a warning badge, so the alarm never hides who raised it.
local function app_icon(group, critical)
    local size = theme.notification_app_icon
    local disc = theme.icon.xl
    local art = group.app_icon and icon { name = group.app_icon, size = size, align_h = "center", align_v = "center" }
        or rect {
            width = disc,
            height = disc,
            radius = disc,
            align_h = "center",
            align_v = "center",
            background = theme.GLASS_CONTROL,
            children = { cell(util.bold(((group.app_name or ""):match(utf8.charpattern) or "?"):upper()), theme.FG, theme.font.lg, {
                align = "center",
                align_v = "center",
            }) },
        }
    local children = { art }
    if critical then
        children[2] = rect {
            width = theme.icon.md,
            height = theme.icon.md,
            radius = theme.icon.md,
            align_h = "end",
            align_v = "end",
            background = theme.RED,
            children = { glyph(icons.warning, theme.text_contrast(theme.RED), theme.icon.sm, {
                align = "center",
                align_v = "center",
            }) },
        }
    end
    return rect { width = size, height = size, children = children }
end

-- The newest message's controls, across the card: sender actions, then the inline reply.
local function foot(notification, ui)
    local id = notification.id
    local rows = {}
    -- Sender order, sharing each line evenly; four or more split into even pairs so the last
    -- never stretches alone.
    local actions = notification.actions or {}
    local per_line = #actions > 3 and 2 or math.max(#actions, 1)
    for first = 1, #actions, per_line do
        local buttons = {}
        for index = first, math.min(first + per_line - 1, #actions) do
            local action = actions[index]
            buttons[#buttons + 1] = action_button(action.label, function()
                if not updates.notification_action(notification, action.key) then
                    mantle.notifications:invoke_action(id, action.key)
                end
            end, string.format("notification-action-%d-%d", id, index), {
                icon = action.icon_name,
                width = "fill",
                height = theme.control.sm,
                tone = "quiet",
                max_lines = 2,
            })
        end
        rows[#rows + 1] = row { width = "fill", spacing = theme.spacing.sm, children = buttons }
    end

    -- Always shown when supported, with no Reply button: clicking the field focuses it and gives
    -- niri's `on_demand` layer the keyboard.
    if notification.has_reply then
        local reply_hover = hover("notification-reply-field-" .. tostring(id))
        local reply_ready = ui.reply_ready_id:map(function(ready_id) return ready_id == id end)
        local reply_active = computed({ reply_hover, ui.reply_active_id }, function(hovered, active_id)
            return hovered or active_id == id
        end)
        rows[#rows + 1] = row {
            -- Keep the focused field with its message when the rows above change.
            id = "notification-reply-" .. tostring(id),
            width = "fill",
            align_v = "center",
            spacing = theme.spacing.sm,
            children = {
                input { active = reply_active, field = textfield {
                    hover = reply_hover,
                    -- The sender's wording, such as "Reply to Alice", or ours if absent.
                    placeholder = notification.reply_placeholder or "Reply",
                    -- Each keystroke stores the text for Send and renews the 60-second hold.
                    on_change = function(text)
                        ui.set_reply_draft(id, text)
                        mantle.notifications:hold_expiry(60)
                    end,
                    on_submit = function(text)
                        ui.set_reply_draft(id, text)
                        ui.send_reply(id)
                    end,
                    -- Escape discards the draft and releases the keyboard.
                    on_cancel = function()
                        ui.clear_reply(id)
                    end,
                } },
                panel_action_icon(icons.send, function()
                    ui.send_reply(id)
                end, {
                    slot = "notification-send-" .. tostring(id),
                    size = "md",
                    icon_size = theme.icon.sm,
                    active = reply_ready,
                    disabled = util.choose(reply_ready, false, true),
                }),
            },
        }
    end
    return #rows > 0 and column { width = "fill", spacing = theme.spacing.sm, children = rows } or nil
end

-- One earlier message of an unfolded group: its sender when that differs from the card's title,
-- its time, and its own dismiss on hover in the time's place.
local function member(notification, title, scope, age_of)
    local id = notification.id
    local hovered = hover("notification-member-" .. scope .. "-" .. tostring(id))
    local slot = corner(age_of(notification), theme.DIM, hovered, "notification-member-close-" .. tostring(id),
        function()
            mantle.notifications:dismiss(id)
        end)
    slot.margin = { top = -theme.spacing.xs, bottom = -theme.spacing.xs }
    local body = notifications.notification_body(notification.body, theme.ACCENT)
    if notification.summary and notification.summary ~= "" and notification.summary ~= title then
        body = util.concat({ { text = notification.summary, bold = true, color = theme.FG }, { text = " · " } }, body)
    end
    return row {
        id = "notification-member-" .. tostring(id),
        width = "fill",
        spacing = theme.spacing.sm,
        padding = { top = theme.spacing.xs, bottom = theme.spacing.xs, left = theme.spacing.sm, right = theme.spacing.xs },
        margin = { left = -theme.spacing.sm },
        radius = theme.radius.sm,
        hover = hovered,
        background = util.choose(hovered, theme.GLASS_HOVER, theme.CLEAR),
        opacity = 1,
        animate = { background = theme.animation_ms, opacity = { duration = theme.animation_ms, from = 0 }, exit = FADE_EXIT },
        on_click = function(_, mouse_button)
            if mouse_button == "left" then activate(notification) end
        end,
        children = { cell(body, theme.DIM, theme.font.md, { width = "fill", wrap = "word", max_lines = 4 }), slot },
    }
end

-- group comes from notifications.group_notifications; ui is lib.notification_state.
return function(group, ui, opts)
    local scope = opts and opts.scope or "popup"
    local in_history = scope == "history"
    local items = group.items
    local lead = items[1]
    local id_key = tostring(lead.id)
    local is_group = #items > 1
    local critical = group.urgency == "critical"
    local open = is_group and ui.expanded_groups:map(function(groups) return groups[group.key] == true end) or nil
    local hovered = hover("notification-card-" .. scope .. "-" .. group.key)

    local function age_of(notification)
        if in_history then
            return notifications.absolute_time(notification.timestamp)
        end
        return mantle.clock:map(function(system)
            local age = system and system.time and notifications.age(system.time, notification.timestamp) or ""
            return age == "" and "now" or age
        end, "now")
    end

    -- A critical card is never clamped: its deadline is the point.
    local expanded = critical or ui.expanded_messages:map(function(messages) return messages[id_key] == true end)
    local clipped = elided("notification-text-" .. scope .. "-" .. id_key)
    local summary = lead.summary or ""
    -- Member by member, since there is neither `dismiss_all` nor `dismiss_group`.
    local function dismiss_all()
        for _, notification in ipairs(items) do
            mantle.notifications:dismiss(notification.id)
        end
    end

    local title_row = {
        cell(util.bold(summary), theme.FG, theme.font.md, {
            width = "fill",
            align_v = "center",
            wrap = "word",
            -- `0` means "no limit", so expansion needs no second tree.
            max_lines = util.choose(expanded, 0, 1),
            elided = clipped,
        }),
    }
    local body, images = notifications.notification_body(lead.body, theme.ACCENT)
    local thumbnail = lead.image_path or images[1]
    local body_row = {}
    if #body > 0 then
        body_row[#body_row + 1] = cell(body, critical and theme.FG or theme.DIM, theme.font.md, {
            width = "fill",
            wrap = "word",
            -- History is a list to scan: one line, two beside a picture that is two lines tall.
            max_lines = util.choose(expanded, 0, (in_history and not thumbnail) and 1 or 2),
            elided = clipped,
            on_link = function(href)
                mantle.applications:open_url(href)
            end,
        })
    else
        body_row[#body_row + 1] = rect { width = "fill" }
    end
    local has_body = #body > 0 or thumbnail ~= nil
    -- Title and body share the clipping result; the chevron stays once open so it can close. With
    -- no body it sits by the title, so a long title can still open.
    if not critical then
        local chevron = panel_action_icon(util.choose(expanded, icons.chevron_up, icons.chevron_down),
            function() ui.toggle_message(lead.id) end, {
                slot = "notification-expand-" .. scope .. "-" .. id_key,
                visible = computed({ expanded, clipped }, function(is_open, is_clipped) return is_open or is_clipped end),
            })
        chevron.align_v = "end"
        local target = has_body and body_row or title_row
        target[#target + 1] = chevron
    end
    if thumbnail then
        -- Sized to the icon so it never outweighs the sender.
        body_row[#body_row + 1] = image {
            source = thumbnail,
            fit = "cover",
            async = true,
            radius = theme.radius.sm,
            width = theme.notification_app_icon,
            height = theme.notification_app_icon,
        }
    end
    title_row[#title_row + 1] = corner(age_of(lead), critical and theme.FG or theme.DIM, hovered,
        "notification-close-" .. scope .. "-" .. group.key, dismiss_all)
    local text_rows = { row { width = "fill", spacing = theme.spacing.md, children = title_row } }
    if has_body then
        text_rows[2] = row { width = "fill", spacing = theme.spacing.sm, children = body_row }
    end

    if is_group then
        local function toggle()
            ui.toggle_group(group.key)
        end
        -- Unfolded, a popup shows the newest few and leaves the rest to the panel, so a busy chat
        -- cannot fill the screen.
        local limit = #items
        if not in_history and #items - 1 - POPUP_MEMBERS > 1 then
            limit = 1 + POPUP_MEMBERS
        end
        local moving = ui.group_animating:map(function(groups) return groups[group.key] == true end)
        local tail_nodes
        local function tail()
            if not tail_nodes then
                tail_nodes = {}
                for index = 2, limit do
                    tail_nodes[#tail_nodes + 1] = member(items[index], summary, scope, age_of)
                end
                if limit < #items then
                    tail_nodes[#tail_nodes + 1] = cell(string.format("%d more in history", #items - limit), theme.DIM,
                        theme.font.sm)
                end
                tail_nodes[#tail_nodes + 1] = row {
                    width = "fill",
                    margin = { left = -theme.spacing.sm, right = -theme.spacing.sm },
                    children = {
                        action_button("Show less", toggle, "notification-fold-" .. scope .. "-" .. group.key,
                            { tone = "text", height = theme.control.xs, glyph = icons.chevron_up }),
                        rect { width = "fill" },
                        action_button("Clear all", dismiss_all, "notification-clear-" .. scope .. "-" .. group.key, { tone = "text", height = theme.control.xs }),
                    },
                }
            end
            return tail_nodes
        end
        -- A row, since `action_button` centres itself in a column.
        local unfold = row { width = "fill", margin = { left = -theme.spacing.sm }, visible = util.choose(open, false, true),
            children = {
                action_button(string.format("%d more", #items - 1), toggle, "notification-unfold-" .. scope .. "-" .. group.key,
                    { tone = "text", height = theme.control.xs, glyph = icons.chevron_down }),
            } }
        text_rows[#text_rows + 1] = reveal(
            unfold,
            column {
                width = "fill",
                spacing = theme.spacing.xs,
                children = computed({ open, moving }, function(is_open, is_moving)
                    return (is_open or is_moving) and tail() or {}
                end, {}),
            }, open, {
                slot = "notification-members-" .. scope .. "-" .. group.key,
                spacing = 0,
                moving = moving,
            })
    end

    local head = row {
        width = "fill",
        spacing = theme.spacing.md,
        children = {
            app_icon(group, critical),
            column {
                width = "fill",
                spacing = theme.spacing.xs,
                -- A summary-only card centres its title on the icon.
                align_v = "center",
                min_height = theme.notification_app_icon,
                children = text_rows,
            },
        },
    }

    local rest = in_history and (critical and CRITICAL_TINT or theme.CLEAR) or theme.GLASS
    local lifted = critical and CRITICAL_HOVER or theme.GLASS_HOVER
    local card = column {
        width = "fill",
        spacing = theme.spacing.md,
        padding = theme.spacing.md,
        hover = hovered,
        accessible_name = (group.app_name or "") .. ": " .. summary,
        -- Resting pose: an exit eases from what the node holds.
        translate = { x = 0 },
        opacity = 1,
        animate = in_history and {
            opacity = { duration = theme.animation_ms, from = 0 },
            background = theme.animation_ms,
            exit = FADE_EXIT,
            move = MOVE,
        } or (is_group and { background = theme.animation_ms } or slide_in((group.rank - 1) * STAGGER_MS)),
        background = util.choose(hovered, lifted, rest),
        compositor_blur = not in_history,
        radius = theme.radius.md,
        border_width = theme.border_width,
        border_color = critical and (in_history and CRITICAL_EDGE or theme.RED)
            or (in_history and theme.CLEAR or theme.GLASS_BORDER),
        on_click = function(_, mouse_button)
            -- Inert while the newest message has a draft; the X still works.
            if mouse_button == "left" and ui.reply_active_id:get() ~= lead.id then
                activate(lead)
            end
        end,
        children = { head, foot(lead, ui) },
    }
    -- A collapsed popup group shows its depth as sheets under the card.
    if in_history or not is_group then
        return card
    end
    local function sheet(inset)
        return rect {
            width = "fill",
            height = SHEET_PEEK,
            margin = { left = inset, right = inset },
            radius = { bottom_left = theme.radius.md, bottom_right = theme.radius.md },
            background = theme.GLASS,
            border_width = theme.border_width,
            border_color = theme.GLASS_BORDER,
        }
    end
    return column {
        width = "fill",
        animate = slide_in((group.rank - 1) * STAGGER_MS),
        translate = { x = 0 },
        opacity = 1,
        children = { card, column {
            width = "fill",
            visible = util.choose(open, false, true),
            children = { sheet(SHEET_INSET), sheet(SHEET_INSET * 2) },
        } },
    }
end
