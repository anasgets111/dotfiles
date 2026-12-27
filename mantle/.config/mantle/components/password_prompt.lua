-- The lock, login and polkit cards' body: a round badge beside a title and its dim line, then a secure
-- field in a pill with a spinning submit, a border that turns accent while checking and red on failure, a shake per
-- failure, then the layout, Caps Lock and one feedback line reserved so nothing moves the input,
-- or with a `footer`, one line of Caps Lock, feedback and that footer. A `submit_label` turns the
-- chevron into a labelled solid button ending that line.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local icon_button = require("components.icon_button")
local action_button = require("components.action_button")

local FIELD_HEIGHT = theme.control.xl
local BADGE_SIZE = FIELD_HEIGHT
-- Centre both controls on the pill's rounded ends.
local ICON_INSET = (FIELD_HEIGHT - theme.icon.md) / 2
local BUTTON_INSET = (FIELD_HEIGHT - theme.control.lg) / 2
-- A circle, a rounded square and a diamond in turn, one per typed character.
local MARK = theme.icon.sm
local MARK_GAP = theme.spacing.sm
-- What the lock card's field holds, after its padding, icon, chevron and gaps. More characters type unseen.
local FIELD_WIDTH = theme.dialog_width - 2 * theme.spacing.xl - ICON_INSET - BUTTON_INSET - theme.icon.md
    - theme.control.lg - 2 * theme.spacing.sm
local function centred(size, radius, rotate)
    return rect {
        width = MARK,
        height = MARK,
        children = { rect {
            width = size,
            height = size,
            align_h = "center",
            align_v = "center",
            radius = radius,
            rotate = rotate,
            background = theme.ACCENT,
        } },
    }
end
local MARKS = {
    max = math.floor((FIELD_WIDTH + MARK_GAP) / (MARK + MARK_GAP)),
    layout = row { height = "fill", spacing = MARK_GAP },
    fade = theme.animation_fast_ms,
    empty = function() return rect { width = MARK, height = MARK, align_v = "center" } end,
    filled = function(index)
        local shape = index % 3
        if shape == 1 then return centred(MARK - 2, MARK / 2) end
        return shape == 2 and centred(MARK - 3, theme.radius.sm / 2) or centred(MARK - 4, theme.radius.sm / 4, 45)
    end,
    cursor = function()
        local dot = centred(MARK / 2, MARK / 4)
        dot.animate = { opacity = { duration = 1000, keyframes = { 1, 0.2, 1 }, loops = "infinite" } }
        return dot
    end,
}
-- A wrong password shakes the pill left and right, damping out.
local SHAKE = {
    duration = 60,
    easing = "in_out_quad",
    keyframes = { { x = 0 }, { x = -10 }, { x = 10 }, { x = -6 }, { x = 6 }, { x = -2 }, { x = 0 } },
}
local ERROR_TEXT = {
    ["authentication failed"] = "Incorrect password. Try again.",
    ["too many attempts"] = "Too many attempts. Try again later.",
}

---@class PasswordPromptOpts
---@field capability "lock"|"polkit"|"greeter" Takes the secure submit; its state drives busy and failure.
---@field slot string Unique per output.
---@field idle? string Feedback while waiting for input.
---@field status? fun(state: table?): string? A message that outranks the default feedback.
---@field on_cancel? fun() Escape in the field.
---@field font_size? number
---@field badge table Centred in the round badge.
---@field title string|Bound Bold.
---@field title_size number
---@field subtitle string|Bound Dim, below the title.
---@field footer? table Ends one compact line of Caps Lock and feedback, in place of the layout and hint lines.
---@field submit_label? string With `footer`: a solid submit after it, in place of the field's chevron.

---@param opts PasswordPromptOpts
return function(opts)
    local source = mantle[opts.capability]
    local busy = source:map(function(state)
        return state.authenticating or (opts.capability == "lock" and state.unlocking)
    end, false)
    local failed = source:map(function(state)
        return (opts.capability == "greeter" or state.active) and not state.authenticating and
            not (opts.capability == "lock" and state.unlocking) and
            state.error ~= ""
    end, false)
    -- Each failure ends an attempt, so the falling edge of `authenticating` replays the shake.
    local authenticating = source:map(function(state) return state.authenticating end, false)
    local shaking = computed({ pulse(authenticating, SHAKE.duration * #SHAKE.keyframes), failed },
        function(fresh, error_shown)
            return fresh and error_shown
        end)
    local feedback = source:map(function(state)
        local status = opts.status and opts.status(state)
        if status then
            return status
        end
        -- PAM's own lines, such as a lockout: its verdict alone reads as a typing mistake. A retry sends them again.
        local said, error = {}, state.error
        for _, message in ipairs(state.messages) do
            if not util.find(said, function(text) return text == message.text end) then said[#said + 1] = message.text end
        end
        if #said > 0 then
            if error ~= "" and not ERROR_TEXT[error] then said[#said + 1] = error end
            return table.concat(said, " ")
        end
        if state.authenticating then
            return "Checking…"
        end
        return ERROR_TEXT[error] or (error ~= "" and error) or opts.idle or ""
    end)
    local font_size = opts.font_size or theme.font.lg

    -- Ink by `text_contrast`, since white on yellow is unreadable.
    local caps = row {
        height = theme.control.xs,
        align_v = "center",
        visible = mantle.keyboard:map(function(keyboard)
            return keyboard.caps_lock
        end, false),
        padding = { left = theme.spacing.sm, right = theme.spacing.sm },
        radius = theme.control.xs / 2,
        background = theme.YELLOW,
        border_width = theme.border_width,
        border_color = theme.GLASS_BORDER,
        children = { cell(util.bold("Caps lock"), theme.text_contrast(theme.YELLOW), theme.font.xs,
            { align = "center", align_v = "center" }) },
    }
    local message = cell(feedback, util.choose(failed, theme.RED, theme.DIM), font_size, {
        width = "fill",
        align = "start",
        align_v = opts.footer and "center" or "start",
        wrap = "word",
        -- Beside a footer the width is short, and a lockout says how long it lasts at the end.
        max_lines = opts.footer and 4 or 2,
    })

    local armed = util.choose(busy, false, true)
    local submit = opts.submit_label and action_button(opts.submit_label, nil, opts.slot, {
        tone = "solid",
        spinning = busy,
        submits_secure = armed,
    })
    local unlock = not submit and icon_button(icons.chevron_right, nil, {
        slot = opts.slot,
        size = theme.control.lg,
        icon_size = theme.icon.md,
        border = false,
        background = theme.GLASS_CONTROL,
        background_hover = theme.ACCENT_LIGHT,
        foreground = theme.FG,
        spinning = busy,
        cursor = util.choose(busy, "default", "pointer"),
    })
    if unlock then
        unlock.submits_secure = armed
    end

    return column {
        width = "fill",
        spacing = theme.spacing.lg,
        children = {
            row {
                width = "fill",
                spacing = theme.spacing.md,
                children = {
                    rect {
                        width = BADGE_SIZE,
                        height = BADGE_SIZE,
                        radius = BADGE_SIZE / 2,
                        background = theme.GLASS_CONTROL,
                        children = { opts.badge },
                    },
                    column {
                        width = "fill",
                        align_v = "center",
                        spacing = theme.spacing.xs,
                        children = {
                            cell(util.bold(opts.title), theme.FG, opts.title_size, { width = "fill", wrap = "word" }),
                            cell(opts.subtitle, theme.DIM, theme.font.sm, { width = "fill", wrap = "word" }),
                        },
                    },
                },
            },
            row {
                width = "fill",
                height = FIELD_HEIGHT,
                padding = { right = submit and ICON_INSET or BUTTON_INSET, left = ICON_INSET },
                spacing = theme.spacing.sm,
                background = theme.GLASS_INPUT,
                radius = FIELD_HEIGHT / 2,
                border_width = theme.border_width_medium,
                border_color = computed({ busy, failed }, function(checking, error_shown)
                    return checking and theme.ACCENT or error_shown and theme.RED or theme.GLASS_BORDER
                end),
                translate = { x = 0, y = 0 },
                animate = shaking:map(function(on)
                    return { border_color = theme.animation_ms, translate = on and SHAKE or nil }
                end),
                children = {
                    glyph(icons.lock, theme.DIM, theme.icon.md, {
                        width = theme.icon.md,
                        align = "center",
                        align_v = "center",
                    }),
                    -- Passwords stay in the native buffer. Never attach `on_change` or `on_submit`.
                    textfield {
                        width = "fill",
                        height = FIELD_HEIGHT,
                        accessible_name = "Password",
                        mask_slots = MARKS,
                        secure_submit = { capability = opts.capability, action = "authenticate" },
                        on_cancel = opts.on_cancel,
                        font_size = font_size,
                        foreground = theme.FG,
                        align_v = "center",
                    },
                    unlock or nil,
                },
            },
            opts.footer and row {
                width = "fill",
                padding = { left = ICON_INSET },
                spacing = theme.spacing.sm,
                align_v = "center",
                children = { caps, message, opts.footer, submit },
            } or column {
                width = "fill",
                padding = { left = ICON_INSET, right = BUTTON_INSET },
                spacing = theme.spacing.sm,
                children = {
                    row {
                        width = "fill",
                        height = theme.control.xs,
                        align_v = "center",
                        spacing = theme.spacing.sm,
                        children = {
                            glyph(icons.keyboard, theme.DIM, theme.icon.sm, {
                                width = theme.icon.md, align = "center", align_v = "center",
                            }),
                            cell(util.label(mantle.keyboard, function(keyboard)
                                return keyboard.active_layout
                            end), theme.DIM, theme.font.md, { width = "fill", align_v = "center" }),
                            caps,
                        },
                    },
                    -- Both lines stay reserved, so an error or Caps Lock never moves the input.
                    rect {
                        width = "fill",
                        height = theme.control.lg,
                        padding = { left = theme.icon.md + theme.spacing.sm },
                        children = { message },
                    },
                },
            },
        },
    }
end
