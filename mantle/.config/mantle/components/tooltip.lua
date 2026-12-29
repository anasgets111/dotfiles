local theme = require("config.theme")
local cell = require("components.cell")
local panel_card = require("components.panel_card")
local util = require("lib.util")
local ui_state = require("lib.ui_state")

local function children_for(opts)
    if opts.children ~= nil then
        return opts.children
    end
    -- `lines` is one signal's list of up to three lines, the first the title.
    for index, name in ipairs(opts.lines and { "text", "detail", "secondary" } or {}) do
        opts[name] = opts.lines:map(function(lines) return lines[index] or "" end)
    end
    local align = (opts.detail ~= nil or opts.secondary ~= nil or opts.actions ~= nil) and "start" or "center"
    local function text_line(content, color, font, visible)
        return cell(content, color, font, { align = align, visible = visible, max_width = opts.max_width })
    end
    local children = { text_line(opts.text, theme.FG, theme.font.sm) }
    -- An empty `detail` or `secondary` hides rather than leaving a blank row.
    for _, name in ipairs({ "detail", "secondary" }) do
        if opts[name] ~= nil then
            children[#children + 1] = text_line(opts[name], theme.DIM, theme.font.xs,
                util.lift(opts[name], function(line)
                    return line ~= nil and line ~= ""
                end))
        end
    end
    -- `actions` is what each gesture does, as phrases ("click for details"), and any keybind: one
    -- footer line in the same shape on every indicator.
    if opts.actions ~= nil then
        children[#children + 1] = text_line(util.lift(opts.actions, function(list)
            local line = table.concat(list, " · ")
            return (line:gsub("^%l", string.upper))
        end), theme.DIM, theme.font.xs, util.lift(opts.actions, function(list) return #list > 0 end))
    end
    return children
end

-- Shown over `opts.slot`'s node and hung from it, unless `opts.hovered` and `opts.anchor_rect` say otherwise.
return function(opts)
    local shown = computed({ opts.hovered or hover(opts.slot), ui_state.panel_open, ui_state.active_modal },
        function(is_hovered, panel_open, active_modal)
            return is_hovered and active_modal == "" and (opts.in_panel or not panel_open)
        end)
    return popup {
        id = opts.id or opts.slot .. "_tooltip",
        parent = "bar",
        anchor_rect = opts.anchor_rect or hover_rect(opts.slot),
        visible = util.linger(shown, theme.motion.tooltip_close),
        min_width = theme.control_width_lg,
        min_height = theme.control.md,
        width = opts.width,
        grab = false,
        anchor = "bottom",
        gravity = "bottom",
        offset = { x = 0, y = theme.spacing.xs },
        child = panel_card(children_for(opts), {
            opacity = util.choose(shown, 1, 0),
            animate = { opacity = {
                duration = util.choose(shown, theme.motion.tooltip_open, theme.motion.tooltip_close), from = 0,
            } },
            -- Glass on a glass panel would let its words through.
            background = opts.in_panel and theme.POP or theme.GLASS,
            compositor_blur = true,
            padding = {
                top = opts.padding_v or theme.spacing.sm,
                bottom = opts.padding_v or theme.spacing.sm,
                right = theme.spacing.md,
                left = theme.spacing.md,
            },
        }),
    }
end
