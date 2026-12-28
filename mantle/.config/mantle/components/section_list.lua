-- Section headers and rows share a scroll area whose height ends between whole rows. `source` holds keyed
-- rows, sectioned by `util.add_section`; `each` draws the rows and the list its headers.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")
local section_header = require("components.section_header")

---@param source Signal<table[]>
---@param name string Scroll state name.
---@param each fun(item: table): Node
---@param opts? { visible?: boolean|Bound, busy?: table<string, Signal<boolean>> } `busy` spins beside the header of that label.
---@return Node
return function(source, name, each, opts)
    opts = opts or {}
    local busy = opts.busy or {}
    return list {
        width = "fill",
        spacing = theme.spacing.xs,
        scroll = disclosure.scroll(name),
        animate = { scroll = theme.scroll_ease },
        visible = opts.visible,
        max_height = source:map(function(items)
            return util.fit_height(items, theme.panel_list_height, theme.spacing.xs, function(item)
                return item.height or item.kind == "header" and theme.section_header_height or theme.control.lg
            end, function(item) return item.kind ~= "header" end)
        end),
        items = source,
        each = function(item)
            if item.kind == "header" then
                return section_header(item.label, busy[item.label])
            end
            return each(item)
        end,
        key = function(item)
            return item.key
        end,
    }
end
