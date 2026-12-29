-- A dialog's question: a heading while it fits one line, else a sentence at a panel title's size, which wraps.
local theme = require("config.theme")
local cell = require("components.cell")

-- Characters across a `theme.panel_width` dialog.
local FITS = 22

---@param words Signal<string>
return function(words)
    local function line(size, long)
        return cell(words, theme.FG, size, {
            bold = true,
            width = "fill",
            wrap = "word",
            visible = words:map(function(text) return ((utf8.len(text) or #text) > FITS) == long end),
        })
    end
    return column { width = "fill", align_v = "center", children = { line(theme.font.xl, false), line(theme.font.md, true) } }
end
