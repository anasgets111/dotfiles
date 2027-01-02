-- One application's messages, shared by the popup stack and the clock panel: the newest as a row, the rest behind
-- its chevron. A row is bands: the icon, the name, the time and the chevron on one line, then the words at full width.
-- A popup is one sheet of glass and shows its buttons as a last band, where the reply field takes the place of Reply.
-- Below its first message Reply is a word beside the time. The panel's first row shows two lines and small buttons;
-- the others show one line and open for the rest.
-- The engine lays out left to right only, so a message written from the right turns its own rows round: `mirrored`.
local theme = require("config.theme")
local icons = require("config.icons")
local notifications = require("lib.notifications")
local store = require("lib.store")
local ui_state = require("lib.ui_state")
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

-- The first band is as tall as the icon. Where the words start, under which a row's buttons line up.
local ICON = theme.notification_app_icon
local INDENT = ICON + theme.spacing.sm
local LINE = theme.line_height(theme.font.sm)
local OVERHANG = theme.spacing.xs
-- Three to a line beside the icon.
local SMALL_LABEL = (theme.notification_panel_width - theme.spacing.lg * 2 - INDENT) // 3 - theme.spacing.sm * 3
-- Centres the first line on the icon.
local INSET = (ICON - LINE) / 2
-- How far a word that is a button takes clicks past its letters: a miss would open the message instead.
local REACH = theme.spacing.xs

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
    local art = group.app_icon and
        icon { name = { group.app_icon, "application-x-executable" }, size = ICON, foreground = theme.FG } or rect {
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

-- What stands from left to right, or from right to left.
local function across(mirrored, children)
    if not mirrored then return children end
    local turned = {}
    for index = #children, 1, -1 do turned[#turned + 1] = children[index] end
    return turned
end
-- A distance kept from the side the words start on, or from the other.
local function at_start(mirrored, size) return { [mirrored and "right" or "left"] = size } end
local function at_end(mirrored, size) return at_start(not mirrored, size) end

local function open_link(href)
    mantle.applications:open_url(href)
end

-- The sender's actions, after `first`. `small` ones are as wide as their words.
---@param first? Node
---@param small? boolean
local function action_rows(notification, mirrored, first, small)
    local id, rows = notification.id, {}
    local buttons = util.concat({ first }, util.map(notification.actions, function(action)
        return action_button(action.label, function()
            if not updates.notification_action(notification, action.key) then
                mantle.notifications:invoke_action(id, action.key)
            end
        end, string.format("notification-action-%d-%s", id, action.key), {
            icon = action.icon_name,
            size = small and "small" or nil,
            label_width = small and SMALL_LABEL or nil,
            width = not small and "fill" or nil,
            max_lines = not small and 2 or nil,
        })
    end))
    -- Sender order, sharing each line evenly; four or more split into even pairs so the last
    -- never stretches alone.
    for _, line in ipairs(util.chunk(buttons, #buttons > 3 and 2 or 3)) do
        rows[#rows + 1] = row {
            width = (mirrored or not small) and "fill" or nil,
            align_h = mirrored and "end" or nil,
            spacing = theme.spacing.sm,
            homogeneous = not small,
            children = across(mirrored, line),
        }
    end
    return rows
end

-- The reply field, which takes the keys as it appears, and Send once there is something to send.
local function reply_row(notification, ui, mirrored)
    local id = notification.id
    local name = "notification-reply-field-" .. tostring(id)
    local ready = ui.reply_ready_id:map(function(ready_id) return ready_id == id end)
    local send_box = geometry("notification-send-box-" .. tostring(id))
    return row {
        -- Keep the focused field with its message when the rows above change.
        id = "notification-reply-" .. tostring(id),
        width = "fill",
        children = across(mirrored, {
            input { slot = name, height = theme.control.md, field = textfield {
                autofocus = true,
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
                    ui.close_reply(id)
                end,
            } },
            rect {
                width = ready:map(function(on) return not on and 0 or nil end),
                clip = "box",
                animate = computed({ ready, send_box }, function(on, box)
                    return { width = on and theme.motion.resize or util.with(theme.motion.resize, "from", box.width) }
                end),
                children = { row {
                    geometry = send_box,
                    padding = at_start(mirrored, theme.spacing.sm),
                    children = { action_button("Send", function() ui.send_reply(id) end,
                        "notification-send-" .. tostring(id), { tone = "main" }) },
                } },
            },
        }),
    }
end

-- What you answered after `label`, in the message's direction.
local function answered(label, notification, mirrored, opts)
    return cell(util.name(label, mirrored) .. " " .. util.name(notification.answer, mirrored), theme.DIM, theme.font.sm,
        util.with(opts, "width", "fill"))
end

-- What a popup shows for a moment where the reply was typed, as tall as its field.
local function sent_row(notification, mirrored)
    return row {
        width = "fill",
        height = theme.control.md,
        margin = { top = theme.spacing.md },
        spacing = theme.spacing.sm,
        children = across(mirrored, {
            glyph(icons.check, theme.GREEN, theme.icon.md, { width = ICON, align = "center", align_v = "center" }),
            answered("Sent:", notification, mirrored, { align_v = "center" }),
        }),
    }
end

-- A popup's last band: its buttons, where the reply field takes the place of Reply.
---@param follows boolean
---@param replying Signal<boolean>
local function popup_buttons(notification, ui, mirrored, follows, replying)
    local id = notification.id
    local rows = action_rows(notification, mirrored, notification.has_reply and not follows and action_button("Reply",
            function() ui.open_reply(id) end, "notification-answer-popup-" .. tostring(id),
            { width = "fill", max_lines = 2 }) or
        nil)
    local bare = #rows == 0
    if notification.has_reply then
        local buttons, field = { rows[1] }, nil
        -- As tall as the buttons it stands in for, unless one of them has two lines.
        rows[1] = rect {
            width = "fill",
            animate = { height = theme.motion.resize },
            children = replying:map(function(on)
                if on and not field then
                    field = { reply_row(notification, ui, mirrored) }
                    -- Where there was no button, the field brings its own room.
                    field[1].margin = bare and { top = theme.spacing.md } or nil
                end
                return on and field or buttons
            end),
        }
    end
    return column {
        width = "fill",
        spacing = theme.spacing.sm,
        padding = { top = bare and 0 or theme.spacing.md },
        children = rows,
    }
end

-- As wide as its words, so what is of the other direction than its message stays by the icon too.
-- One run of words, cut to `limit` lines until `open`, or never without a `limit`; `drawn` lasts through the fold that
-- closes it. Each eases its own height, so what is below moves with it.
---@param clipped Signal<boolean> Told whether the cut took anything.
local function words(content, mirrored, colour, limit, bold, open, drawn, clipped)
    local function text_of(most)
        local one_line = bold and most == 1
        local run = cell(one_line and util.name(content, mirrored) or content, colour, theme.font.sm, {
            bold = bold,
            -- Without wrapping only a set width is cut.
            width = one_line and "fill" or nil,
            -- A long word after the cut would end a title far too early.
            wrap = one_line and "none" or "word",
            -- `0` is no limit.
            max_lines = most or 0,
            elided = most and clipped,
            on_link = open_link,
        })
        run.align_h = mirrored and "end" or nil
        return run
    end
    if not limit then return rect { width = "fill", children = { text_of() } } end
    local cut = text_of(limit)
    cut.visible = util.choose(open, false, true)
    cut.opacity = util.choose(drawn, 0, 1)
    return rect {
        width = "fill",
        clip = "box",
        -- Arabic dots and marks reach past their line.
        margin = { top = -OVERHANG, bottom = -OVERHANG },
        padding = { top = OVERHANG, bottom = OVERHANG },
        animate = { height = theme.motion.resize },
        children = { cut, rect {
            -- While it closes, the cut copy gives the height to close to, and this one paints past its none.
            width = "fill",
            height = open:map(function(on) return not on and 0 or nil end),
            visible = drawn,
            children = { text_of() },
        } },
    }
end

-- A word that is a button, as tall as the first band.
---@param opts { lit: Color, rest: Color, visible: Signal<boolean>, on_click: fun() }
local function word(slot, content, opts)
    local hot = hover(slot)
    return rect {
        hover = hot,
        visible = opts.visible,
        margin = { left = -REACH, right = -REACH },
        padding = { left = REACH, right = REACH, top = INSET, bottom = INSET },
        on_click = util.on_left(opts.on_click),
        children = { cell(content, util.choose(hot, opts.lit, opts.rest), theme.font.sm,
            { bold = true, animate = { foreground = theme.motion.hover } }) },
    }
end

---@class MessageContext
---@field scope "history"|"popup"
---@field feed string The scroll of the list it sits in.
---@field icon Node
---@field critical boolean
---@field name string The sender, for a screen reader.
---@field on_close fun()
---@field follows boolean Below the first of its group.
---@field first Signal<boolean>|false The panel's first row.
---@field fold? { open: Signal<boolean>, shown: Signal<boolean>, count: integer, toggle: fun(), clear: fun() } The rest of its group, behind this row's chevron.

---@param context MessageContext
local function message(notification, ui, context)
    local id = notification.id
    local key = context.scope .. "-" .. tostring(id)
    local in_history, critical = context.scope == "history", context.critical
    local hovered = hover("notification-" .. key)
    local clipped = elided("notification-text-" .. key)
    local box = geometry("notification-box-" .. key)
    local opened = ui.expanded_messages:map(function(messages) return messages[tostring(id)] == true end)
    -- With the fold that closes it.
    local shown = ui.shown_messages:map(function(messages) return messages[tostring(id)] == true end)
    local controls = #notification.actions > 0 or notification.has_reply
    -- What only opening the row shows, besides its words.
    local first = context.first
    local hidden = util.choose(first, false, in_history and controls)
    local openable = computed({ opened, clipped, hidden }, function(open, cut, more) return open or cut or more end)
    local replying = ui.replying:map(function(replies) return replies[tostring(id)] == true end)

    local function toggle()
        local offset = scroll(context.feed):get()
        ui.toggle_message(id, in_history and function() bring_in(context.feed, box, offset) end or nil)
    end

    local body, images = notifications.notification_body(notification.body, theme.ACCENT)
    local thumbnail = notification.image_path or images[1]
    local picture = image_status("notification-picture-" .. key)
    -- Senders delete theirs early.
    local picture_size = picture:map(function(load) return load.state == "failed" and 0 or theme.notification_picture end)
    local answer = in_history and notification.answer and notification
    -- By its words, or by its title when they have no letter.
    local mirrored = util.right_to_left(table.concat(util.map(body, function(run) return run.text end)))
    if mirrored == nil then mirrored = util.right_to_left(notification.summary) or false end
    local fold = context.fold
    local at
    if in_history then
        at = store.clock_24h:map(function(full) return notifications.absolute_time(notification.timestamp, full) end)
    else
        at = mantle.clock:map(function(system)
            local age = util.age(notification.timestamp or system.time, system.time)
            return age == "" and "now" or age
        end, "now")
    end
    -- The time fades under the cross rather than leaving, so nothing beside it moves.
    local time = cell(at, theme.DIM, theme.font.sm,
        { align = mirrored and "start" or "end", animate = { opacity = theme.motion.hover } })
    time.opacity = util.choose(hovered, 0, 1)
    time.margin = { top = INSET }
    -- As tall as the icon, and out to the chevron, so its glyph stays where the time ends.
    local cross = panel_action_icon(icons.close, context.on_close,
        { slot = "notification-close-" .. key, size = ICON, icon_size = theme.icon.sm, visible = hovered })
    cross.align_h = mirrored and "start" or "end"
    cross.margin = at_end(mirrored, (theme.icon.sm - ICON) // 2)

    -- One chevron opens the row and the group behind it.
    local function toggle_all()
        if not fold then return end
        if opened:get() == fold.open:get() and openable:get() then ui.toggle_message(id) end
        fold.toggle()
    end

    -- What is behind the row, before the time. It turns only once a fold has closed, so the name never wraps anew
    -- on the way.
    local behind = {}
    if (in_history or context.follows) and notification.has_reply then
        behind[1] = word("notification-answer-" .. key, "Reply", {
            lit = theme.ACCENT,
            rest = theme.FG,
            -- Back together with the count beside it.
            visible = in_history and computed({ shown, fold and fold.shown or false, first }, function(row_open,
                                                                                                       fold_open, leads)
                return not (row_open or fold_open or leads)
            end) or util.choose(replying, false, true),
            on_click = in_history and toggle or function() ui.open_reply(id) end,
        })
    end
    if fold then
        local count = cell("+" .. fold.count, theme.DIM, theme.font.sm,
            { visible = util.choose(fold.shown, false, true) })
        count.margin = { top = INSET }
        behind[#behind + 1] = count
        behind[#behind + 1] = word("notification-clear-" .. key, "Clear " .. fold.count + 1,
            { lit = theme.FG, rest = theme.DIM, visible = fold.shown, on_click = fold.clear })
    end
    local foldable = fold ~= nil or openable
    local chevron = panel_action_icon(util.choose(fold and fold.open or opened, icons.chevron_up, icons.chevron_down),
        fold and toggle_all or toggle, {
            slot = "notification-expand-" .. key,
            size = "xs",
            icon_size = theme.icon.sm,
            visible = foldable,
        })

    -- An urgent popup is never cut: its deadline is the point.
    local limit = in_history and 1 or not critical and 2 or nil
    -- Clear is wider than the count it replaces: an open group shows its first title whole, never cut shorter.
    local function either(own, group)
        return group and computed({ own, group }, function(a, b) return a or b end) or own
    end
    local title = words(notification.summary, mirrored, theme.FG, limit, true,
        either(opened, fold and fold.open), either(shown, fold and fold.shown), clipped)
    local lines = { row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = across(mirrored, {
            rect {
                width = "fill",
                padding = { top = INSET, bottom = INSET },
                children = { title },
            },
            row {
                spacing = theme.spacing.sm,
                children = across(mirrored, util.concat(behind, { rect { children = { time, cross } } })),
            },
            rect {
                -- Kept without a chevron in the panel, so the times stay in one column.
                width = theme.control.xs,
                visible = in_history or foldable,
                margin = util.with(at_end(mirrored, -theme.spacing.xs), "top", (ICON - theme.control.xs) / 2),
                children = { chevron },
            },
        }),
    } }
    if #body > 0 or thumbnail then
        lines[2] = row {
            width = "fill",
            spacing = theme.spacing.sm,
            children = across(mirrored, {
                -- Two lines are as tall as a picture.
                #body > 0 and words(body, mirrored, critical and theme.FG or theme.DIM,
                    in_history and not thumbnail and util.choose(first, 2, 1) or limit and 2, false, opened, shown, clipped)
                or rect { width = "fill" },
                thumbnail and image {
                    source = thumbnail,
                    async = true,
                    status = picture,
                    radius = theme.radius.sm,
                    width = picture_size,
                    height = picture_size,
                } or nil,
            }),
        }
    end
    -- Whether the words need their second line, for the list that adds up its rows.
    if first and #body > 0 and not thumbnail then
        lines[#lines + 1] = rect { width = "fill", height = 0, clip = "box", opacity = 0,
            children = { cell(body, theme.DIM, theme.font.sm,
                { width = "fill", wrap = "word", max_lines = 1, elided = elided("notification-second-" .. key) }) },
        }
    end
    if answer then
        lines[#lines + 1] = answered("You:", answer, mirrored)
    end
    local content = row {
        width = "fill",
        spacing = theme.spacing.sm,
        children = across(mirrored, { context.icon, column { width = "fill", children = lines } }),
    }
    if in_history and controls then
        local any = #notification.actions > 0
        local reply = notification.has_reply and first and action_button("Reply", toggle, "notification-reply-" .. key,
            { size = "small", visible = computed({ first, opened }, function(leads, open) return leads and not open end) })
        content = reveal(content, column {
            width = "fill",
            spacing = theme.spacing.xs,
            padding = util.with(at_start(mirrored, INDENT), "top", theme.spacing.sm),
            children = action_rows(notification, mirrored, reply or nil, true),
        }, computed({ first, opened }, function(leads, open)
            if any then return leads or open end
            return leads and not open
        end), {
            slot = "notification-buttons-" .. key,
            spacing = 0,
            shown = computed({ first, first and delay(first, theme.motion.resize.duration), shown },
                function(leads, led, open) return leads or led == true or any and open end),
        })
    end
    if in_history and (notification.has_reply or answer) then
        local rows
        content = reveal(content, column {
            width = "fill",
            spacing = theme.spacing.sm,
            padding = util.with(at_start(mirrored, INDENT), "top", theme.spacing.sm),
            -- Made as it opens, so the field takes the keys then. A sent reply's field stays for the fold that follows.
            children = computed({ shown, opened }, function(on, open)
                if not on or answer and open then return {} end
                rows = rows or { reply_row(notification, ui, mirrored) }
                return rows
            end),
        }, opened, { slot = "notification-foot-" .. key, spacing = 0, shown = shown })
    elseif not in_history and controls then
        content = column { width = "fill", children = { content,
            popup_buttons(notification, ui, mirrored, context.follows, replying) } }
    elseif not in_history and notification.answer then
        content = column { width = "fill", children = { content, sent_row(notification, mirrored) } }
    end
    local plate = in_history and critical
    local out = plate and theme.spacing.sm or theme.spacing.md
    -- A popup's message reaches the edges of its card, so the whole card answers, not only its words.
    local edge = theme.spacing.lg
    return column {
        id = "notification-message-" .. tostring(id),
        width = "fill",
        hover = hovered,
        geometry = box,
        clip = "box",
        margin = in_history and { left = -out, right = -out, bottom = plate and theme.spacing.sm or 0 } or nil,
        padding = in_history and { left = out, right = out, top = theme.spacing.sm, bottom = theme.spacing.sm }
            or { left = edge, right = edge, top = context.follows and 0 or theme.spacing.md, bottom = theme.spacing.md },
        radius = theme.radius.md,
        accessible_name = context.name .. ": " .. notification.summary,
        background = in_history and util.choose(hovered, plate and theme.with_opacity(theme.RED, 0.36) or theme.FILL,
            plate and theme.RED_FILL or theme.CLEAR) or nil,
        opacity = 1,
        -- No exit: a leaving message would hold its room, over the one that takes it.
        animate = in_history and ui.shifting:map(function(way)
            return {
                background = theme.motion.hover,
                move = way ~= "" and theme.motion.resize or nil,
                -- Made anew in an open group, it shows once the others are out of its way: at once it would lie over
                -- them.
                opacity = way == "down" and (context.follows or fold and fold.open:get()) and
                    { duration = theme.animation_ms, delay = STAGGER_MS, from = 0 } or nil,
            }
        end) or { background = theme.motion.hover },
        -- With nothing to open, a click shows what the row holds, and puts away a popup that holds no more; the history
        -- keeps it, since only the cross dismisses. Inert while it is answered.
        on_click = util.on_left(function()
            if ui.reply_active_id:get() == id or ui.replying:get()[tostring(id)] then
                return
            elseif notification.has_default_action then
                mantle.notifications:invoke_action(id, "default")
                -- The app it raises would come up behind the panel.
                if in_history then ui_state.close_panel() end
            elseif fold and (fold.open:get() or not opened:get()) then
                toggle_all()
            elseif openable:get() then
                toggle()
            elseif not in_history and not controls then
                ui.hide_popup(notification)
            end
        end),
        children = { content },
    }
end

-- `group` comes from `notifications.group_notifications`, `ui` is `lib.notification_state`. `opts.feed` names the
-- scroll and view of the list it sits in, `opts.box` the card's geometry; `opts.moving` is `ui.moving` of that list and
-- `opts.first` whether the card leads the panel's. Cards below a fold follow it by themselves; a `move` would lag.
return function(group, ui, opts)
    local scope = opts.scope or "popup"
    local in_history = scope == "history"
    local items = group.items
    local is_group = #items > 1
    local critical = group.urgency == "critical"
    local open = is_group and ui.expanded_groups:map(function(groups) return groups[group.key] == true end) or nil
    -- With the fold that closes it.
    local shown = ui.expanded_groups:map(function(groups) return not not groups[group.key] end)
    local card_box = geometry(opts.box or ("notification-card-" .. scope .. "-" .. group.key))

    local function part(notification, lead, fold)
        return message(notification, ui, {
            scope = scope,
            feed = opts.feed,
            icon = app_icon(group, critical),
            critical = critical,
            name = group.app_name,
            follows = not lead,
            first = lead and opts.first or false,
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
    local lead = part(items[1], true, is_group
        and { open = open, shown = shown, count = #items - 1, toggle = toggle, clear = clear } or nil)
    -- Eased only while another message takes its place: its own folds ease themselves.
    if not in_history then
        lead = rect {
            width = "fill",
            clip = "box",
            animate = opts.changing:map(function(on) return on and { height = theme.motion.resize } or {} end),
            children = { lead },
        }
    end

    -- A popup keeps its fold with one message, so what comes and goes behind it never rebuilds the first.
    if is_group or not in_history then
        -- Unfolded, a popup shows the newest few and leaves the rest to the panel, so a busy chat
        -- cannot fill the screen.
        local limit = not in_history and #items - 1 - POPUP_MEMBERS > 1 and 1 + POPUP_MEMBERS or #items
        local tail_nodes
        local function tail()
            if not tail_nodes then
                tail_nodes = {}
                for index = 2, limit do tail_nodes[#tail_nodes + 1] = part(items[index], false) end
                if limit < #items then
                    tail_nodes[#tail_nodes + 1] = row {
                        padding = { left = theme.spacing.lg + INDENT - theme.spacing.sm, bottom = theme.spacing.md },
                        children = { action_button(string.format("%d more in history", #items - limit), ui.show_history,
                            "notification-more-" .. group.key, { tone = "text", size = "small" }) },
                    }
                end
            end
            return tail_nodes
        end
        lead = reveal(lead, column {
            width = "fill",
            children = shown:map(function(on) return on and tail() or {} end),
        }, open or shown, {
            slot = "notification-members-" .. scope .. "-" .. group.key,
            spacing = 0,
            shown = shown,
        })
    end

    local function while_moving(entry, up)
        local moves = { up = util.with(entry, "move", up), down = util.with(entry, "move", theme.motion.resize) }
        return opts.moving:map(function(way) return moves[way] or entry end)
    end
    if in_history then
        return column {
            width = "fill",
            geometry = card_box,
            opacity = 1,
            -- Shows once the rows below are out of its way.
            animate = while_moving({
                opacity = { duration = theme.animation_ms, delay = STAGGER_MS, from = 0 }, exit = FADE }, CLOSE_UP),
            children = { lead },
        }
    end

    local entry = slide_in(critical and 0 or math.min(group.turn - 1, 3) * STAGGER_MS)
    local ground = critical and URGENT_POPUP or theme.GLASS
    local card = column {
        width = "fill",
        -- With the messages' own.
        padding = { bottom = theme.spacing.lg - theme.spacing.md },
        geometry = card_box,
        background = ground,
        compositor_blur = true,
        radius = theme.radius.lg,
        children = { lead },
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
        animate = while_moving(entry, MOVE),
        -- Resting pose: an exit eases from what the node holds.
        translate = { x = 0 },
        opacity = 1,
        children = { card, column {
            width = "fill",
            height = open and util.choose(open, 0, SHEET_PEEK * 2) or 0,
            -- At no height a sheet still leaves a line under the card.
            opacity = open and util.choose(open, 0, 1) or 0,
            clip = "box",
            animate = { height = theme.motion.resize, opacity = theme.motion.resize },
            children = { sheet(SHEET_INSET), sheet(SHEET_INSET * 2) },
        } },
    }
end
