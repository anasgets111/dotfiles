-- What a panel is about, first: a big icon or a big number, a name, one dim line and at most one button.
local theme = require("config.theme")
local util = require("lib.util")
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
---@field number? string|Bound Drawn in place of `icon`, such as "70%"; `title` then takes the body size and may be absent.
---@field number_color? Color|Bound
---@field number_width? integer|Bound The least room for a number that ticks, so the words beside it hold still.
---@field title? string|Bound
---@field title_color? Color|Bound
---@field fit? string A unique name, for a title someone else chose: one too long for 28 px drops to 20, then to two lines at 16.
---@field detail? string|Bound
---@field detail_lines? integer How far a long `detail` may wrap. Default 1.
---@field action? Node A button at the far end.
---@field glow? Signal<boolean> Lights the ground once, for a subject that just changed.
---@field bottom? integer The room below. Default `theme.spacing.xl`; `theme.spacing.md` over a level bar.

-- Unseen copies of the title at both larger sizes say which one fits.
local function fitted(title, name)
    local cut = { elided(name .. "-title-xl"), elided(name .. "-title-lg") }
    local step = computed(cut, function(xl, lg) return not xl and 1 or not lg and 2 or 3 end, 1)
    local function line(size, opts)
        opts.bold, opts.width = true, "fill"
        return cell(title, theme.FG, size, opts)
    end
    return column {
        width = "fill",
        children = {
            rect {
                width = "fill",
                height = 0,
                clip = "box",
                opacity = 0,
                children = { line(theme.font.xl, { elided = cut[1] }), line(theme.font.lg, { elided = cut[2] }) },
            },
            line(theme.font.xl, { visible = util.is(step, 1) }),
            line(theme.font.lg, { visible = util.is(step, 2) }),
            line(theme.font.md, { visible = util.is(step, 3), wrap = "word", max_lines = 2 }),
        },
    }
end

---@param opts HeroOpts
return function(opts)
    local big = opts.number ~= nil
    local lead
    if big then
        lead = cell(opts.number, opts.number_color, theme.font.xxl, { bold = true, align_v = "center" })
        lead.min_width = opts.number_width
    elseif opts.icon then
        lead = glyph(opts.icon, theme.FG, theme.icon.xxl, { align_v = "center" })
        lead.margin = { right = theme.spacing.xs }
    end
    local lines = {}
    if opts.title then
        local title = util.name(opts.title)
        lines[1] = opts.fit and fitted(title, opts.fit) or cell(title, opts.title_color or theme.FG,
            big and theme.font.sm or theme.font.xl, { bold = true, width = "fill" })
    end
    if opts.detail then
        lines[#lines + 1] = cell(opts.detail, theme.DIM, theme.font.sm, {
            width = "fill", wrap = opts.detail_lines and "word" or nil, max_lines = opts.detail_lines,
        })
    end
    if opts.action then opts.action.align_v = "center" end
    local children = { column {
        width = "fill",
        min_height = opts.action and opts.detail and not big and theme.hero_height or nil,
        align_v = "center",
        children = lines,
    }, opts.action }
    if lead then table.insert(children, 1, lead) end
    local out = theme.spacing.sm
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
