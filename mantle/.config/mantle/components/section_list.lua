-- Rows, with or without section headers, in one scroll area that shows part of the next row while more
-- follow. `source` holds keyed rows, sectioned by `util.add_section`; `each` draws the rows and the list
-- its headers.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local fade = require("components.fade")
local section_header = require("components.section_header")

---@param source Signal<table[]>
---@param name string Scroll state name.
---@param each fun(item: table): Node
---@param opts? { visible?: boolean|Bound, busy?: table<string, Signal<boolean>>, row_height?: integer, max_height?: integer|Signal } `busy` spins beside the header of that label. An item's own `height` beats `row_height`. `max_height` replaces the fitted height; whole rows and `theme.list_peek` keep the peek.
---@return Node
return function(source, name, each, opts)
    opts = opts or {}
    local busy = opts.busy or {}
    local content = geometry(name .. "-content")
    local function top(header) return header.follows and theme.spacing.xl or 0 end
    return fade(column {
        width = "fill",
        scroll = disclosure.scroll(name),
        max_height = opts.max_height or source:map(function(items)
            return util.fit_height(items, theme.panel_list_height, 0, function(item)
                return item.height or item.kind == "header" and theme.section_header_height + top(item)
                    or opts.row_height or theme.control.lg
            end, theme.list_peek)
        end),
        animate = { scroll = theme.scroll_ease, max_height = theme.motion.resize },
        children = { list {
            width = "fill",
            geometry = content,
            items = source,
            each = function(item)
                if item.kind == "header" then
                    return section_header(item.label, { top = top(item), busy = busy[item.label] })
                end
                return each(item)
            end,
            key = function(item)
                return item.key
            end,
        } },
    }, { name = name, visible = opts.visible, content = content:map(function(rect) return rect.height end) })
end
