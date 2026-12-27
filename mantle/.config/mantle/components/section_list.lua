-- Section headers and rows share a scroll area whose height ends between whole rows.
local theme = require("config.theme")
local util = require("lib.util")
local disclosure = require("lib.disclosure")

---@param source Signal<table[]>
---@param name string Scroll state name.
---@param each fun(item: table): Node
---@param visible? boolean|Bound
---@return Node
return function(source, name, each, visible)
    return list {
        width = "fill",
        spacing = theme.spacing.xs,
        scroll = disclosure.scroll(name),
        animate = { scroll = theme.scroll_ease },
        visible = visible,
        max_height = source:map(function(items)
            return util.fit_height(items, theme.panel_list_height, theme.spacing.xs, function(item)
                return item.height or item.kind == "header" and theme.section_header_height or theme.control.lg
            end, function(item) return item.kind ~= "header" end)
        end),
        items = source,
        each = each,
        key = function(item)
            return item.key
        end,
    }
end
