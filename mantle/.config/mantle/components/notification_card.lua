-- One application's messages, shared by the popup stack and the clock panel: the newest as a row, the rest
-- behind a fold. A row is an icon, a name over its words, and the time over a chevron or Reply. A popup is one
-- sheet of glass with its buttons in view and its fold under them; in the panel the buttons open with the row, and
-- the fold is the newest row's chevron.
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

-- A popup leaves the way it came, off the right edge, clearing at once for the card below.
local SLIDE_EXIT = {
    duration = theme.animation_ms,
    easing = "out_quad",
    translate = { x = theme.notification_width },
    opacity = 0,
}
-- Outlasts the exit, so the card below arrives once the leaving one has cleared.
local MOVE = { duration = math.floor(theme.animation_ms * 1.4), easing = "in_out_cubic" }

-- In the panel the gap closes once the dismissed row has faded.
local FADE = { duration = theme.motion.hover, opacity = 0 }
local CLOSE_UP = util.with(theme.motion.resize, "delay", FADE.duration)

-- How long a card waits behind the one before it, so four arriving at once do not read as one block.
local STAGGER_MS = 60

-- Members an unfolded popup group shows; a lone remainder is shown rather than counted.
local POPUP_MEMBERS = 3

-- A collapsed popup group's stacked sheets: how far each peeks and how far it is inset.
local SHEET_PEEK = theme.spacing.xs + theme.border_width
local SHEET_INSET = theme.spacing.md

-- Where the words start, under which a row's buttons line up.
local ICON = theme.notification_app_icon
local INDENT = ICON + theme.spacing.sm

-- A row's cross and chevron share its two lines, so their grounds are small enough to keep off its edge and
-- each other, and reach past the line without making it taller.
local REACH = -math.floor((theme.control.xs - theme.font.sm * 1.375) / 2)
local TIGHT = { top = REACH, right = -theme.spacing.xs, bottom = REACH }

-- "12 more from" a long name leaves room for its chevron and Clear.
local NAME_CAP = theme.notification_width * 0.6

local URGENT_POPUP = theme.mix(theme.GLASS, theme.RED, 0.28)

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
    }
end

-- Unfolded past the list's edge, scroll it in, but never its top out, and not against a scroll of your own.
local function bring_in(feed, box, offset)
    local view, now = geometry(feed .. "-view"):get(), box:get()
    local below = now.y + now.height + theme.spacing.xl - view.y - view.height
    if below > 0 and scroll(feed):get() == offset then
        scroll(feed):scroll_by(math.max(0, math.min(below, now.y - view.y - theme.spacing.xl)))
    end
end

-- The sender's icon, or its initial on a disc when it sends none. An urgent one adds a warning, so the
-- alarm never hides who raised it.
local function app_icon(group, critical)
    if critical and not group.app_icon then
        return glyph(icons.warning, theme.RED, theme.icon.lg, {
            width = ICON,
            align = "center",
            font_variations = theme.symbol_axes.filled
        })
    end
    local art = group.app_icon and icon { name = group.app_icon, size = ICON, foreground = theme.FG } or rect {
        width = ICON,
        height = ICON,
        radius = ICON / 2,
        background = theme.FILL,
        children = { cell((group.app_name:match(utf8.charpattern) or "?"):upper(), theme.FG, theme.font.xs,
            { bold = true, width = "fill", align = "center", align_v = "center" }) },
    }
    return rect { width = ICON, height = ICON, children = { art, critical and rect {
        width = theme.icon.sm,
        height = theme.icon.sm,
        align_h = "end",
        align_v = "end",
        translate = { x = theme.spacing.xs, y = theme.spacing.xs },
        children = { glyph(icons.warning, theme.RED, theme.icon.sm, { font_variations = theme.symbol_axes.filled }) },
    } or nil } }
end

local function open_link(href)
    mantle.applications:open_url(href)
end

-- One message's controls: the sender's actions, then the reply.
---@param autofocus boolean The field takes the keys as it appears.
local function foot(notification, ui, autofocus)
    local id = notification.id
    local rows = {}
    -- Sender order, sharing each line evenly; four or more split into even pairs so the last
    -- never stretches alone.
    local actions = notification.actions
    for _, line in ipairs(util.chunk(actions, #actions > 3 and 2 or 3)) do
        rows[#rows + 1] = row {
            width = "fill",
            spacing = theme.spacing.sm,
            homogeneous = true,
            children = util.map(line, function(action)
                return action_button(action.label, function()
                    if not updates.notification_action(notification, action.key) then
                        mantle.notifications:invoke_action(id, action.key)
                    end
                end, string.format("notification-action-%d-%s", id, action.key), {
                    icon = action.icon_name,
                    width = "fill",
                    max_lines = 2,
                })
            end),
        }
    end
    if notification.has_reply then
        local name = "notification-reply-field-" .. tostring(id)
        local ready = ui.reply_ready_id:map(function(ready_id) return ready_id == id end)
        rows[#rows + 1] = row {
            -- Keep the focused field with its message when the rows above change.
            id = "notification-reply-" .. tostring(id),
            width = "fill",
            spacing = theme.spacing.sm,
            children = {
                input { slot = name, height = theme.control.md, field = textfield {
                    autofocus = autofocus,
                    placeholder = notification.summary ~= "" and "Reply to " .. notification.summary
                        or notification.reply_placeholder or "Reply",
                    initial_text = ui.reply_text(id),
                    on_change = function(text)
                        ui.set_reply_draft(id, text)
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
                action_button("Send", function() ui.send_reply(id) end, "notification-send-" .. tostring(id),
                    { tone = "main", disabled = util.choose(ready, false, true) }),
            },
        }
    end
    return rows
end

---@class MessageContext
---@field scope "history"|"popup"
---@field feed string The scroll of the list it sits in.
---@field icon Node
---@field critical boolean
---@field name string The sender, for a screen reader.
---@field on_close fun()
---@field fold? { open: Signal<boolean>, count: integer, toggle: fun(), clear: fun() } The rest of its group, behind this row's chevron.

---@param context MessageContext
local function message(notification, ui, context)
    local id = notification.id
    local key = context.scope .. "-" .. tostring(id)
    local in_history, critical = context.scope == "history", context.critical
    local hovered = hover("notification-" .. key)
    local clipped = elided("notification-text-" .. key)
    local box = geometry("notification-box-" .. key)
    local opened = ui.expanded_messages:map(function(messages) return messages[tostring(id)] == true end)
    -- An urgent popup is never cut: its deadline is the point.
    local whole = critical and not in_history or opened
    local controls = #notification.actions > 0 or notification.has_reply

    local function toggle()
        local offset = scroll(context.feed):get()
        ui.toggle_message(id, in_history and function() bring_in(context.feed, box, offset) end or nil)
    end

    local body, images = notifications.notification_body(notification.body, theme.ACCENT)
    local lines = { cell(notification.summary, theme.FG, theme.font.sm, {
        bold = true,
        width = "fill",
        wrap = "word",
        -- `0` means "no limit", so expansion needs no second tree.
        max_lines = util.choose(whole, 0, in_history and 1 or 2),
        elided = clipped,
    }) }
    if #body > 0 then
        lines[#lines + 1] = cell(body, critical and not in_history and theme.FG or theme.DIM, theme.font.sm, {
            width = "fill",
            wrap = "word",
            max_lines = util.choose(whole, 0, in_history and 1 or 2),
            elided = clipped,
            on_link = open_link,
        })
    end
    local reply = in_history and ui.answered:get()[tostring(id)]
    if reply then
        lines[#lines + 1] = cell("You: " .. reply.answer, theme.DIM, theme.font.sm, { width = "fill" })
    end

    local at
    if in_history then
        at = notifications.absolute_time(notification.timestamp)
    else
        at = mantle.clock:map(function(system)
            local age = util.age(notification.timestamp or system.time, system.time)
            return age == "" and "now" or age
        end, "now")
    end
    -- The time fades under the cross rather than leaving, so nothing beside it moves.
    local time = cell(at, theme.DIM, theme.font.sm, { align = "end", animate = { opacity = theme.motion.hover } })
    time.opacity = util.choose(hovered, 0, 1)
    local cross = panel_action_icon(icons.close, context.on_close,
        { slot = "notification-close-" .. key, size = "xs", icon_size = theme.icon.sm, visible = hovered })
    cross.align_h = "end"
    cross.margin = TIGHT

    local fold = context.fold
    -- One chevron opens the row and the group behind it.
    local function toggle_all()
        if not fold then return end
        if opened:get() == fold.open:get() and (opened:get() or clipped:get() or controls) then ui.toggle_message(id) end
        fold.toggle()
    end

    local more
    if in_history and notification.has_reply then
        local hot = hover("notification-answer-" .. key)
        more = rect {
            align_h = "end",
            hover = hot,
            visible = util.choose(opened, false, true),
            -- Easier to hit than its words.
            margin = { top = -theme.spacing.xs, right = -theme.spacing.md, bottom = -theme.spacing.sm },
            padding = { top = theme.spacing.xs, left = theme.spacing.md, right = theme.spacing.md, bottom = theme.spacing.sm },
            on_click = util.on_left(toggle),
            children = { cell("Reply", util.choose(hot, theme.ACCENT, theme.FG), theme.font.sm,
                { bold = true, animate = { foreground = theme.motion.hover } }) },
        }
    else
        more = not fold and panel_action_icon(util.choose(opened, icons.chevron_up, icons.chevron_down), toggle, {
            slot = "notification-expand-" .. key,
            size = "xs",
            icon_size = theme.icon.sm,
            visible = computed({ opened, clipped }, function(open, cut)
                return open or cut or in_history and controls
            end),
        }) or nil
        if more then
            more.align_h = "end"
            more.margin = TIGHT
        end
    end
    if fold then
        if more then
            more.align_v, more.margin, more.padding = "center", nil,
                { left = theme.spacing.md, right = theme.spacing.md }
        end
        more = row {
            align_h = "end",
            height = theme.control.sm,
            margin = { top = -theme.spacing.xs, right = -theme.spacing.xs, bottom = -theme.spacing.xs },
            on_click = util.on_left(toggle_all),
            children = util.concat({ more }, {
                cell("+" .. fold.count, theme.DIM, theme.font.xs,
                    { bold = true, align_v = "center", visible = util.choose(fold.open, false, true) }),
                action_button("Clear", fold.clear, "notification-clear-" .. key,
                    { tone = "text", size = "small", visible = fold.open }),
                panel_action_icon(util.choose(fold.open, icons.chevron_up, icons.chevron_down), toggle_all,
                    { slot = "notification-fold-" .. key, size = "xs", icon_size = theme.icon.sm }),
            }),
        }
    end

    local thumbnail = notification.image_path or images[1]
    local children = { row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = util.concat({
            context.icon,
            column {
                width = "fill",
                min_height = ICON,
                align_v = #lines == 1 and "center" or nil,
                -- The words and the buttons each ease their own height, so what is below one moves with it: easing
                -- the whole row would put all of it in place at once and slide only the cut.
                clip = "box",
                animate = { height = theme.motion.resize },
                children = lines,
            },
        }, util.concat({ thumbnail and image {
            source = thumbnail,
            async = true,
            radius = theme.radius.sm,
            width = theme.notification_picture,
            height = theme.notification_picture,
        } or nil }, { column {
            min_width = in_history and theme.notification_time_width or theme.control.sm,
            children = { rect { width = "fill", children = { time, cross } }, more },
        } })),
    } }
    local content = column { width = "fill", children = children }
    if controls and in_history then
        local rows
        local shown = ui.shown_messages:map(function(messages) return messages[tostring(id)] == true end)
        content = reveal(content, column {
            width = "fill",
            spacing = theme.spacing.sm,
            padding = { left = INDENT, top = theme.spacing.sm },
            -- Made as it opens, so the field takes the keys then.
            children = shown:map(function(on)
                if not on then return {} end
                rows = rows or foot(notification, ui, true)
                return rows
            end),
        }, opened, { slot = "notification-foot-" .. key, spacing = 0, shown = shown })
    elseif controls then
        children[2] = column {
            width = "fill",
            spacing = theme.spacing.sm,
            padding = { top = theme.spacing.md },
            children = foot(notification, ui, false),
        }
    end
    local plate = in_history and critical
    local out = not in_history and 0 or plate and theme.spacing.sm or theme.spacing.md
    return column {
        id = "notification-message-" .. tostring(id),
        width = "fill",
        hover = hovered,
        geometry = box,
        clip = "box",
        margin = { left = -out, right = -out, bottom = plate and theme.spacing.sm or 0 },
        padding = in_history and { left = out, right = out, top = theme.spacing.sm, bottom = theme.spacing.sm } or nil,
        radius = theme.radius.md,
        accessible_name = context.name .. ": " .. notification.summary,
        background = in_history and util.choose(hovered, plate and theme.with_opacity(theme.RED, 0.36) or theme.FILL,
            plate and theme.RED_FILL or theme.CLEAR) or nil,
        opacity = 1,
        animate = {
            background = theme.motion.hover,
            exit = FADE,
        },
        -- With nothing to open, a click shows what the row holds. Inert while it has a draft; only the cross dismisses.
        on_click = util.on_left(function()
            if ui.reply_active_id:get() == id then
                return
            elseif notification.has_default_action then
                mantle.notifications:invoke_action(id, "default")
            elseif fold and (fold.open:get() or not opened:get()) then
                toggle_all()
            elseif opened:get() or clipped:get() or in_history and controls then
                toggle()
            end
        end),
        children = { content },
    }
end

-- group comes from notifications.group_notifications; ui is lib.notification_state;
-- opts.feed names the scroll and view of the list it sits in, opts.box the card's own geometry.
return function(group, ui, opts)
    local scope = opts.scope or "popup"
    local in_history = scope == "history"
    local items = group.items
    local is_group = #items > 1
    local critical = group.urgency == "critical"
    local open = is_group and ui.expanded_groups:map(function(groups) return groups[group.key] == true end) or nil
    local card_box = geometry(opts.box or ("notification-card-" .. scope .. "-" .. group.key))

    local function part(notification, lead, fold)
        return message(notification, ui, {
            scope = scope,
            feed = opts.feed,
            icon = app_icon(group, critical),
            critical = critical,
            name = group.app_name,
            fold = fold,
            on_close = function()
                if in_history then
                    ui.dismiss({ notification })
                elseif lead and open and not open:get() then
                    -- A folded popup stands for the whole group.
                    notifications.dismiss(items)
                else
                    mantle.notifications:dismiss(notification.id)
                end
            end,
        })
    end
    local function toggle()
        local offset = scroll(opts.feed):get()
        ui.toggle_group(group.key, function()
            if ui.expanded_groups:get()[group.key] == true then bring_in(opts.feed, card_box, offset) end
        end)
    end
    local function clear() if in_history then ui.dismiss(items) else notifications.dismiss(items) end end
    local children = { part(items[1], true, in_history and is_group
        and { open = open, count = #items - 1, toggle = toggle, clear = clear } or nil) }

    if is_group then
        -- Unfolded, a popup shows the newest few and leaves the rest to the panel, so a busy chat
        -- cannot fill the screen.
        local limit = not in_history and #items - 1 - POPUP_MEMBERS > 1 and 1 + POPUP_MEMBERS or #items
        local shown = ui.expanded_groups:map(function(groups) return not not groups[group.key] end)
        local tail_nodes
        local function tail()
            if not tail_nodes then
                tail_nodes = {}
                for index = 2, limit do tail_nodes[#tail_nodes + 1] = part(items[index], false) end
                if limit < #items then
                    tail_nodes[#tail_nodes + 1] = cell(string.format("%d more in history", #items - limit), theme.DIM,
                        theme.font.xs)
                end
            end
            return tail_nodes
        end
        -- Stays put, so a second click folds and nothing jumps as the members unfold.
        local toggle_row = not in_history and row {
            width = "fill",
            padding = { left = INDENT - theme.spacing.sm },
            children = {
                action_button(util.choose(open, "Show less", string.format("%d more from %s", #items - 1, group.app_name)),
                    toggle, "notification-fold-" .. scope .. "-" .. group.key,
                    { tone = "text", size = "small", label_width = NAME_CAP,
                        glyph_after = util.choose(open, icons.chevron_up, icons.chevron_down) }),
                action_button("Clear", clear,
                    "notification-clear-" .. scope .. "-" .. group.key, { tone = "text", size = "small", visible = open }),
            },
        } or rect {}
        children[2] = reveal(toggle_row, column {
            width = "fill",
            spacing = in_history and 0 or theme.spacing.md,
            padding = { top = in_history and 0 or theme.spacing.sm },
            children = shown:map(function(on) return on and tail() or {} end),
        }, open, {
            slot = "notification-members-" .. scope .. "-" .. group.key,
            spacing = 0,
            shown = shown,
        })
    end

    if in_history then
        return column {
            width = "fill",
            geometry = card_box,
            opacity = 1,
            animate = {
                opacity = { duration = theme.animation_ms, from = 0 },
                exit = FADE,
                move = CLOSE_UP,
            },
            children = children,
        }
    end

    local entry = slide_in(critical and 0 or math.min(group.turn - 1, 3) * STAGGER_MS)
    local ground = critical and URGENT_POPUP or theme.GLASS
    local card = column {
        width = "fill",
        spacing = theme.spacing.sm,
        padding = { top = theme.spacing.md, left = theme.spacing.lg, right = theme.spacing.lg, bottom = theme.spacing.lg },
        geometry = card_box,
        background = ground,
        compositor_blur = true,
        radius = theme.radius.lg,
        children = children,
    }
    -- A collapsed group shows its depth as sheets under the card.
    local function sheet(inset)
        return rect {
            width = "fill",
            height = SHEET_PEEK,
            margin = { left = inset, right = inset },
            radius = { bottom_left = theme.radius.md, bottom_right = theme.radius.md },
            background = theme.with_opacity(ground, 0.6),
        }
    end
    return column {
        width = "fill",
        -- A lower popup passes under the ones above it as they move.
        z = -group.rank,
        animate = entry,
        -- Resting pose: an exit eases from what the node holds.
        translate = { x = 0 },
        opacity = 1,
        children = { card, is_group and column {
            width = "fill",
            visible = util.choose(open, false, true),
            children = { sheet(SHEET_INSET), sheet(SHEET_INSET * 2) },
        } or nil },
    }
end
