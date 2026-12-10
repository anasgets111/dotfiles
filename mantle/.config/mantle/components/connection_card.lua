-- A link's card: what it is connected to, an optional trailing control behind a divider, and
-- details that expand under it while connected. Network radios and Bluetooth devices share it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local glyph = require("components.glyph")
local reveal = require("components.reveal")
local action_button = require("components.action_button")

local M = {}

-- Details start under the title: the card's left padding, the leading slot, the head's gap.
local INDENT = theme.spacing.sm + theme.control.md + theme.spacing.sm
local CENTRED = { align = "center", align_v = "center" }

-- The leading slot `INDENT` counts on: a glyph centred in `control.md`.
---@param name string|Bound
---@param color Color|Bound
function M.leading(name, color)
    return rect {
        width = theme.control.md,
        align_v = "center",
        children = { glyph(name, color, theme.icon.md, CENTRED) },
    }
end

-- The card's ground, tinted while `active`. `props` are the column's own fields.
---@param active Signal<boolean>
function M.frame(active, props)
    props.width = "fill"
    props.radius = theme.radius.md
    props.background = util.choose(active, theme.ACCENT_SUBTLE, theme.GLASS_CONTENT)
    props.border_width = theme.border_width
    props.border_color = util.choose(active, theme.ACCENT_LIGHT, theme.CLEAR)
    props.animate = { background = theme.animation_ms, border_color = theme.animation_ms }
    return column(props)
end

---@param opts { slot: string, leading: Node, title: string|Bound, subtitle: string|TextRun[]|Bound, connected: Signal<boolean>, expanded: Signal<boolean>, toggle?: fun(), details: Node[], actions?: { forget: fun(), disconnect: fun() }, trailing?: Node, visible?: Bound }
-- `toggle` flips `expanded`; without one it must be a state.
function M.card(opts)
    local hovered = hover(opts.slot)
    local open = computed({ opts.expanded, opts.connected }, function(on, linked)
        return on and linked
    end, false)
    local head = {
        row {
            width = "fill",
            min_height = theme.control.lg,
            spacing = theme.spacing.sm,
            align_v = "center",
            padding = { left = theme.spacing.sm },
            hover = hovered,
            cursor = util.choose(opts.connected, "pointer", "default"),
            on_click = function(_, mouse_button)
                if mouse_button ~= "left" or not opts.connected:get() then
                    return
                elseif opts.toggle then
                    opts.toggle()
                else
                    local expanded = opts.expanded --[[@as StateSignal<boolean>]]
                    expanded:set(not expanded:get())
                end
            end,
            children = {
                opts.leading,
                column {
                    width = "fill",
                    align_v = "center",
                    children = {
                        cell(util.bold(opts.title), util.choose(opts.connected, theme.ACCENT, theme.FG), theme.font.sm,
                            { width = "fill" }),
                        cell(opts.subtitle, theme.DIM, theme.font.xs, { width = "fill" }),
                    },
                },
                glyph(util.choose(open, icons.chevron_up, icons.chevron_down),
                    util.choose(hovered, theme.FG, theme.DIM), theme.icon.sm,
                    { align_v = "center", visible = opts.connected }),
            },
        },
    }
    if opts.trailing then
        head[#head + 1] = rect {
            width = theme.border_width,
            height = theme.icon.md,
            align_v = "center",
            background = theme.GLASS_BORDER,
        }
        opts.trailing.align_v = opts.trailing.align_v or "center"
        head[#head + 1] = opts.trailing
    end
    -- A hairline opens the details; text actions close them, so the card stays the only ground.
    local details = { rect { width = "fill", height = theme.border_width, background = theme.GLASS_BORDER } }
    table.move(opts.details, 1, #opts.details, 2, details)
    if opts.actions then
        details[#details + 1] = row {
            width = "fill",
            align_h = "end",
            spacing = theme.spacing.xs,
            children = {
                action_button("Forget", opts.actions.forget, opts.slot .. "-forget",
                    { tone = "text", height = theme.control.sm }),
                action_button("Disconnect", opts.actions.disconnect, opts.slot .. "-disconnect",
                    { tone = "text_danger", height = theme.control.sm }),
            },
        }
    end
    return M.frame(opts.connected, {
        visible = opts.visible,
        padding = { right = theme.spacing.md, bottom = theme.spacing.xs, top = theme.spacing.xs },
        children = {
            reveal(row { width = "fill", spacing = theme.spacing.sm, align_v = "center", children = head },
                column {
                    width = "fill",
                    spacing = theme.spacing.sm,
                    padding = { left = INDENT, top = theme.spacing.xs, bottom = theme.spacing.sm },
                    children = details,
                }, open, { slot = opts.slot }),
        },
    })
end

-- Label/value lines, values flush right on the text actions' ink. Values may be live.
---@param pairs [string, string|Bound][]
function M.facts(pairs)
    local lines = {}
    for _, pair in ipairs(pairs) do
        lines[#lines + 1] = row {
            width = "fill",
            spacing = theme.spacing.md,
            children = {
                cell(pair[1], theme.DIM, theme.font.xs),
                cell(pair[2], theme.FG, theme.font.xs, { width = "fill", align = "end" }),
            },
        }
    end
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        padding = { right = theme.spacing.sm },
        children = lines,
    }
end

return M
