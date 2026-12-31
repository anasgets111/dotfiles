-- The lock and login cards' body: a round badge beside a title and its dim line, then a secure field in a pill
-- with a spinning submit, a border that turns accent while checking and red on failure, a shake per failure, then
-- the layout, Caps Lock and one feedback line, reserved so nothing moves the input.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local password = require("lib.password")
local cell = require("components.cell")
local glyph = require("components.glyph")
local icon_button = require("components.icon_button")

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
---@class PasswordPromptOpts
---@field capability "lock"|"greeter" Takes the secure submit; its state drives busy and failure.
---@field slot string Unique per output.
---@field idle? string Feedback while waiting for input.
---@field status? fun(state: table?): string? A message that outranks the default feedback.
---@field badge table Centred in the round badge.
---@field title string|Bound Bold.
---@field title_size number
---@field subtitle string|Bound Dim, below the title.

---@param opts PasswordPromptOpts
return function(opts)
    local attempt = password(opts.capability, { idle = opts.idle, status = opts.status })
    local busy, failed = attempt.busy, attempt.failed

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
    local message = cell(attempt.feedback, util.choose(failed, theme.RED, theme.DIM), theme.font.md, {
        width = "fill",
        align = "start",
        align_v = "start",
        wrap = "word",
        max_lines = 2,
    })

    local unlock = icon_button(icons.chevron_right, nil, {
        slot = opts.slot,
        size = theme.control.lg,
        icon_size = theme.icon.md,
        background = theme.FILL,
        background_hover = theme.ACCENT_LIGHT,
        foreground = theme.FG,
        spinning = busy,
        cursor = util.choose(busy, "default", "pointer"),
    })
    unlock.submits_secure = util.choose(busy, false, true)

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
                        background = theme.FILL,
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
                padding = { right = BUTTON_INSET, left = ICON_INSET },
                spacing = theme.spacing.sm,
                background = theme.WELL,
                radius = FIELD_HEIGHT / 2,
                border_width = theme.border_width_medium,
                border_color = computed({ busy, failed }, function(checking, error_shown)
                    return checking and theme.ACCENT or error_shown and theme.RED or theme.GLASS_BORDER
                end),
                translate = { x = 0, y = 0 },
                animate = attempt.shake:map(function(shake)
                    return { border_color = theme.animation_ms, translate = shake }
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
                        font_size = theme.font.md,
                        foreground = theme.FG,
                        align_v = "center",
                    },
                    unlock,
                },
            },
            column {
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
                            end), theme.DIM, theme.font.sm, { width = "fill", align_v = "center" }),
                            caps,
                        },
                    },
                    -- One line stays reserved, so an error never moves the input; a rare second one takes the card's padding.
                    rect {
                        width = "fill",
                        height = theme.control.lg,
                        margin = { bottom = theme.control.xs - theme.control.lg },
                        padding = { left = theme.icon.md + theme.spacing.sm },
                        children = { message },
                    },
                },
            },
        },
    }
end
