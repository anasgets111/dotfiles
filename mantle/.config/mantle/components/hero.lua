-- What a panel is about, first: a big icon or a big number, a name, one dim line and at most one button.
local theme = require("config.theme")
local cell = require("components.cell")
local glyph = require("components.glyph")

local GLOW = {
    background = {
        duration = 1400,
        keyframes = {
            { value = theme.ACCENT_LIGHT, duration = 1 }, { value = theme.ACCENT_LIGHT, duration = 840 }, theme.CLEAR,
        }
    }
}

---@class HeroOpts
---@field icon? string|Bound A `config/icons.lua` glyph. Without it or `number` the name leads.
---@field number? string|Bound Drawn in place of `icon`, such as "70%"; `title` then takes the body size.
---@field number_color? Color|Bound
---@field title string|Bound
---@field detail? string|Bound
---@field action? Node A button at the far end.
---@field glow? Signal<boolean> Lights the ground once, for a subject that just changed.
---@field bottom? integer The room below. Default `theme.spacing.xl`; `theme.spacing.md` over a level bar.

---@param opts HeroOpts
return function(opts)
    local big = opts.number ~= nil
    local lead
    if big then
        lead = cell(opts.number, opts.number_color, theme.font.xxl, { bold = true, align_v = "center" })
    elseif opts.icon then
        lead = glyph(opts.icon, theme.FG, theme.icon.xxl, { align_v = "center" })
        lead.margin = { right = theme.spacing.xs }
    end
    local lines = { cell(opts.title, theme.FG, big and theme.font.sm or theme.font.xl, { bold = true, width = "fill" }) }
    if opts.detail then lines[2] = cell(opts.detail, theme.DIM, theme.font.sm, { width = "fill" }) end
    if opts.action then opts.action.align_v = "center" end
    local out = theme.spacing.sm
    local children = { column { width = "fill", align_v = "center", children = lines }, opts.action }
    if lead then table.insert(children, 1, lead) end
    return row {
        width = "fill",
        spacing = theme.spacing.md,
        align_v = "center",
        -- The glow reaches past the content without moving it.
        margin = { top = -out, left = -out, right = -out, bottom = (opts.bottom or theme.spacing.xl) - out },
        padding = out,
        radius = theme.radius.md,
        background = theme.CLEAR,
        animate = opts.glow and opts.glow:map(function(on) return on and GLOW or {} end) or nil,
        children = children,
    }
end
