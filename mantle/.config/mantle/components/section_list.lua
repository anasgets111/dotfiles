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
---@param opts? { visible?: boolean|Bound, busy?: table<string, Signal<boolean>>, row_height?: integer, max_height?: integer|Signal, extra?: Signal<number> } `busy` spins beside the header of that label. An item's own `height` beats `row_height`. `max_height` replaces the fitted height; whole rows and `theme.list_peek` keep the peek. `extra` is what an open row adds to its own height.
---@return Node
return function(source, name, each, opts)
    opts = opts or {}
    local busy = opts.busy or {}
    local function top(header) return header.follows and theme.spacing.xl or 0 end
    local function height_of(item)
        return item.height or item.kind == "header" and theme.section_header_height + top(item)
            or opts.row_height or theme.control.lg
    end
    local tallest = opts.max_height or source:map(function(items)
        return util.fit_height(items, theme.panel_list_height, 0, height_of, theme.list_peek)
    end)
    -- Worked out from the rows: a measured height is late while a panel opens, and the last row then dims late.
    local content = computed({ source, opts.extra or 0 }, function(items, extra)
        for _, item in ipairs(items or {}) do extra = extra + height_of(item) end
        return extra
    end, 0)
    return fade(column {
        width = "fill",
        scroll = disclosure.scroll(name),
        max_height = tallest,
        animate = { scroll = theme.scroll_ease, max_height = theme.motion.resize },
        children = { list {
            width = "fill",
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
    }, {
        name = name,
        visible = opts.visible,
        content = content,
        height = computed({ tallest, content }, math.min, 0),
    })
end
