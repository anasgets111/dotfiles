-- What every Settings page is made of. A `line` also gives the setting its search entry.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local settings = require("lib.settings")
local cell = require("components.cell")
local glyph = require("components.glyph")
local fade = require("components.fade")
local hero = require("components.hero")
local panel_row = require("components.panel_row")
local section_header = require("components.section_header")
local menu = require("modules.global.settings.menu")

local M = {}

local GLOW_MS = 1400
local GLOW = {
    background = {
        duration = GLOW_MS,
        keyframes = {
            { value = theme.ACCENT_LIGHT, duration = 1 }, { value = theme.ACCENT_LIGHT, duration = 840 }, theme.CLEAR,
        },
    }
}
local lit = pulse(settings.hit, GLOW_MS)

---@class SettingsLine
---@field sub? string|Bound A small line under the name.
---@field note? string|Bound Dim words after the name.
---@field words? string Other words people search by.
---@field tab? string
---@field needs? fun(): string?
---@field visible? boolean|Bound
---@field search? false Not worth finding, or named by another line.
--- Whether the control also works from the top search result, default while `visible`. False for one that means
--- nothing without its page.
---@field inline? boolean|Bound

-- `{ node, shown }` of each line's control, by page and name. The page and the results are never drawn together, so
-- one node serves both.
local controls = {}

--- The control a search result may carry.
---@param entry table One of `settings.find`'s.
---@return { node: Node, shown: boolean|Bound }?
function M.control_of(entry) return entry.row and controls[entry.page .. "/" .. entry.name] or nil end

---@param page string
---@param name string
---@param control? Node At the right edge.
---@param opts? SettingsLine
function M.line(page, name, control, opts)
    opts = opts or {}
    if opts.search ~= false then
        settings.add(page, name, opts.words, opts)
        local shown = opts.inline
        if shown == nil then shown = opts.visible == nil or opts.visible end
        controls[page .. "/" .. name] = control and shown and { node = control, shown = shown }
    end
    local press = control and control.on_click
    local node = panel_row {
        title = name,
        subtitle = opts.sub,
        note = opts.note,
        trailing = control,
        visible = opts.visible,
        slot = "settings-line-" .. page .. "-" .. name,
        on_activate = press and function() end,
    }
    if press then
        -- The whole line does what its button does, as in the launcher. A list hangs from the button's own edge.
        node.on_click = function(rect, button)
            press({ x = rect.x, y = rect.y, width = rect.width - theme.spacing.md, height = rect.height }, button)
        end
    end
    return M.lit(name, node)
end

--- Lights `node` once when a search leads to `name`.
---@param name string
---@param node table
function M.lit(name, node)
    local here = computed({ settings.hit, lit }, function(hit, on) return on == true and hit.name == name end)
    node.background = node.background or theme.CLEAR
    node.animate = here:map(function(on) return on and GLOW or { background = theme.motion.hover } end)
    return node
end

--- Fades `node` in where it takes another view's place.
---@param node table
function M.view(node)
    node.opacity = 1
    -- From 0 the first frame would be bare glass.
    node.animate = { opacity = { duration = theme.motion.hover, from = 0.4 } }
    return node
end

--- Two settings on one line.
function M.pair(left, right, visible)
    return row {
        width = "fill",
        homogeneous = true,
        spacing = theme.settings_gap,
        visible = visible,
        children = { left, right or rect { width = "fill" } },
    }
end

---@param label string|Bound
---@param opts? { first?: boolean|Bound, trailing?: Node|string|Bound, visible?: boolean|Bound }
function M.section(label, opts)
    opts = opts or {}
    local header = section_header(label, { trailing = opts.trailing })
    -- `section_header` takes no signal here.
    header.margin = util.lift(opts.first or false, function(first) return { top = first and 0 or theme.spacing.xl } end)
    header.visible = opts.visible
    return header
end

--- The half of a line that a wide switch takes.
M.CONTROL = (theme.modal_width - theme.settings_sidebar_width - 2 * theme.spacing.xl - theme.settings_gap) // 2

--- A button that shows the choice in use and opens the rest.
---@param slot string
---@param label Signal<string>
---@param menu_of fun(): SettingsMenu
function M.choice(slot, label, menu_of)
    local hovered = hover(slot)
    return row {
        -- As tall as a switch, so the line it lights keeps room round it.
        height = theme.control.sm,
        padding = { left = theme.spacing.md, right = theme.spacing.sm },
        radius = theme.radius.sm,
        spacing = theme.spacing.sm,
        align_v = "center",
        hover = hovered,
        background = util.choose(hovered, theme.FILL_HOVER, theme.FILL),
        animate = { background = theme.motion.hover },
        accessible_name = label,
        -- Before Enter clicks the button again.
        on_key = function(key) return menu.key(key.name) end,
        on_click = function(rect, button)
            if button == "left" then
                util.clicked()
                local opts = menu_of()
                opts.align = "end"
                menu.open(rect, opts)
            end
        end,
        children = {
            cell(label, theme.FG, theme.font.sm, { align_v = "center" }),
            glyph(icons.chevron_down, theme.DIM, theme.icon.sm, { align_v = "center" }),
        },
    }
end

--- A page: its state in big words, then its settings, scrolling when they do not fit.
---@param id string
---@param top HeroOpts
---@param children Node[]
---@param opts? { fill?: boolean } `fill` gives a list on the page the room that is left.
function M.page(id, top, children, opts)
    local name = "settings_" .. id
    top.fit = name
    local content = util.concat({ hero(top) }, children)
    if opts and opts.fill then
        return column { width = "fill", height = "fill", padding = { left = theme.spacing.xl, right = theme.spacing.xl, top = theme.spacing.xl }, children = content }
    end
    local inner = geometry(name .. "-content")
    local view = fade(column {
        width = "fill",
        height = "fill",
        scroll = scroll(name),
        animate = { scroll = theme.scroll_ease },
        children = { column {
            width = "fill",
            geometry = inner,
            padding = { top = theme.spacing.xl, bottom = theme.spacing.xl },
            children = content,
        } },
    }, { name = name, content = inner:map(function(rect) return rect.height end) })
    view.height = "fill"
    view.margin = { left = theme.spacing.md, right = theme.spacing.md }
    return view
end

return M
