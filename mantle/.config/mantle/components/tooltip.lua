local theme = require("config.theme")
local cell = require("components.cell")
local panel_card = require("components.panel_card")
local util = require("lib.util")
local ui_state = require("lib.ui_state")

-- The first one waits; once the pointer has rested on that side of the bar, the next ones come at once.
local WAIT_MS = 250
local rested = util.map({ "bar-left", "bar-right", "bar-center" }, function(name) return delay(hover(name), WAIT_MS) end)

-- A bar button's pill on the screen the pointer is on, as tall as the bar. A popup refuses an empty anchor, and a button
-- that goes leaves its tooltip where it was.
local function pill(slot)
    return util.hold(ui_state.pointer_output:map(function(output)
        local rect_ = ui_state.bar_rect(slot, output):get()
        return rect_.width > 0 and { x = rect_.x, y = 0, width = rect_.width, height = theme.bar_height } or nil
    end), { x = 0, y = 0, width = 1, height = theme.bar_height })
end

-- Clear room beside the card: the compositor slides a tooltip only as far as the screen's edge.
local EDGE = theme.spacing.sm

---@class TooltipOpts
---@field slot string The `hover` slot it shows over and hangs from.
---@field id? string Default `slot .. "_tooltip"`.
---@field text? string|Bound The bold first line.
---@field detail? string|Bound Dim lines under it, `""` for none.
---@field lines? Signal<string[]> Both at once: `{ text, detail }`.
---@field children? Node[] In place of the words.
---@field in_panel? boolean Over a control inside a panel.
---@field hovered? Signal<boolean> In place of `slot`'s.
---@field anchor_rect? Bound In place of `slot`'s: a bar button's pill, or in a panel the hovered box.
---@field max_width? integer
---@field width? integer

---@param opts TooltipOpts
local function words(opts)
    local text, detail = opts.text, opts.detail
    if opts.lines then
        text = opts.lines:map(function(lines) return lines[1] or "" end)
        detail = opts.lines:map(function(lines) return lines[2] or "" end)
    end
    local limits = { max_width = opts.max_width, bold = true }
    return {
        cell(text or "", theme.FG, theme.font.sm, limits),
        detail and cell(detail, theme.DIM, theme.font.xs, {
            max_width = opts.max_width,
            visible = util.lift(detail, function(line) return line ~= "" end),
        }) or nil,
    }
end

---@param opts TooltipOpts
return function(opts)
    local over = opts.hovered or hover(opts.slot)
    if not opts.in_panel then
        -- A `hover` has no `on_change` of its own.
        over:map(function(on) return on end):on_change(function() ui_state.tooltip_quiet:set(false) end)
    end
    local shown = computed(
        { over, ui_state.panel_open, ui_state.active_modal, ui_state.tooltip_quiet, table.unpack(rested) },
        function(is_hovered, panel_open, active_modal, hushed, left, right, center)
            return is_hovered and active_modal == "" and (opts.in_panel
                or (left == true or right == true or center == true) and not panel_open and not hushed)
        end)
    return popup {
        id = opts.id or opts.slot .. "_tooltip",
        parent = "bar",
        anchor_rect = opts.anchor_rect or opts.in_panel and hover_rect(opts.slot) or pill(opts.slot),
        visible = util.linger(shown, theme.motion.tooltip_close),
        grab = false,
        anchor = "bottom",
        gravity = "bottom",
        offset = { x = 0, y = theme.spacing.xs },
        child = rect { padding = { left = EDGE, right = EDGE }, children = { panel_card(opts.children or words(opts), {
            width = opts.width,
            opacity = util.choose(shown, 1, 0),
            animate = { opacity = {
                duration = util.choose(shown, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
            } },
            -- Glass on a glass panel would let its words through.
            background = opts.in_panel and theme.POP or util.choose(ui_state.panel_open, theme.POP, theme.GLASS),
            compositor_blur = true,
            radius = theme.radius.md,
            spacing = 0,
            padding = {
                top = theme.spacing.sm,
                bottom = theme.spacing.sm,
                right = theme.spacing.md,
                left = theme.spacing.md,
            },
        }) } },
    }
end
