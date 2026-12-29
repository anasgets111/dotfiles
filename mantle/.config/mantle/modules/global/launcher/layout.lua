-- Where everything on a tab sits, worked out before it is drawn: the selection plate, the arrow keys and the
-- scrolling read the same places, and a long list builds only the lines in view.
local theme = require("config.theme")
local util = require("lib.util")

---@class LauncherCell
---@field item table
---@field look "tile"|"row"|"top"|"window"|"card"|"picture"
---@field x number From the left of the scrolling area, which reaches `theme.spacing.md` past the text.
---@field y number From the top of everything that scrolls.
---@field width number
---@field height number
---@field column? integer Set where up and down stay in one column.

---@class LauncherLine
---@field key string
---@field height number
---@field top number
---@field labels { text: string, x: number, y: number, width: number }[]
---@field cells LauncherCell[]

local REACH = theme.spacing.md
local INNER = theme.modal_width - 2 * theme.spacing.xl
local WIDE = INNER + 2 * REACH
local GUTTER = 2 * theme.spacing.xl
local HALF = (INNER - GUTTER) / 2
-- A picture's ground is 8 px around it, so the pictures keep the text's edge.
local FRAME = theme.spacing.sm
local LABEL = theme.section_header_height
local ROW = theme.control.lg
-- Where the full window cuts a sheet that starts with its first line.
local FOLD = theme.window_height - theme.modal_header - theme.modal_footer - theme.spacing.lg
local WINDOW_LINE = theme.line_height(theme.font.sm)

-- Apps and pictures to a line.
local TILES, PICTURES = 7, 4

local M = { WIDE = WIDE, FRAME = FRAME, TILES = TILES }

local Sheet = {}
Sheet.__index = Sheet

function M.sheet()
    return setmetatable({ lines = {}, cells = {}, height = theme.spacing.lg }, Sheet)
end

---@return LauncherLine
function Sheet:line(key, height)
    local line = { key = key, height = height, top = self.height, labels = {}, cells = {} }
    self.lines[#self.lines + 1] = line
    self.height = self.height + height
    return line
end

function Sheet:place(line, cell)
    cell.y = cell.y + line.top
    line.cells[#line.cells + 1] = cell
    self.cells[#self.cells + 1] = cell
end

---@param titles { text: string, x: number }[] Side by side, each up to the next.
function Sheet:labels(titles)
    local above = #self.lines > 0 and theme.spacing.lg or 0
    local names = util.map(titles, function(title) return title.text end)
    local line = self:line("label:" .. table.concat(names, "\n"), above + LABEL)
    for index, title in ipairs(titles) do
        local stop = titles[index + 1] and titles[index + 1].x - theme.spacing.lg or REACH + INNER
        line.labels[index] = { text = title.text, x = title.x, y = above, width = stop - title.x }
    end
end

function Sheet:label(text)
    self:labels({ { text = text, x = REACH } })
end

-- `columns` cells to a line, `gap` between lines and `aside` between the cells of one.
-- Whole pixels, or every edge blurs; what a share leaves over goes between them.
function Sheet:grid(items, columns, look, left, width, height, gap, aside)
    local rows = util.chunk(items, columns)
    for index, row in ipairs(rows) do
        local ids = table.concat(util.map(row, function(item) return item.id end), "\n")
        local line = self:line(look .. ":" .. ids, height + (index < #rows and gap or 0))
        for at, item in ipairs(row) do
            self:place(line,
                {
                    item = item,
                    look = look,
                    x = math.floor(left + (at - 1) * (width + (aside or 0)) + 0.5),
                    y = 0,
                    width = math.floor(width),
                    height =
                        height
                })
        end
    end
end

function Sheet:tiles(items)
    local share = WIDE / TILES
    -- Odd or even as the icon centred in it.
    local width = math.floor(share)
    width = width - (width - theme.launcher_icon) % 2
    self:grid(items, TILES, "tile", 0, width, theme.tile_tall, 0, share - width)
end

function Sheet:pictures(items)
    local width = math.floor((INNER + 2 * FRAME) / PICTURES)
    local gap = (INNER + 2 * FRAME - PICTURES * width) / (PICTURES - 1)
    self:grid(items, PICTURES, "picture", REACH - FRAME, width, math.floor((width - 2 * FRAME) / 1.6 + 0.5) + 2 * FRAME,
        math.floor(gap + 0.5), gap)
end

-- With pictures, fewer than five windows on the tab get two to a line, so a few do not leave the window empty.
---@param groups { title?: string, items: table[] }[] One to a workspace. One that fits whole beside those before it shares their line.
function Sheet:windows(groups, pictured)
    local count, noted = 0, false
    for _, group in ipairs(groups) do
        count = count + #group.items
        noted = noted or util.find(group.items, function(item) return item.where end) ~= nil
    end
    local columns = pictured and count >= 5 and 3 or 2
    local look, left, width, height, gap, aside = "card", REACH, (INNER - 2 * FRAME) / 2, theme.settings_nav_height,
        2 * FRAME, 2 * FRAME
    if pictured then
        look, left, width, gap, aside = "window", REACH - FRAME, (INNER + 2 * FRAME) / columns, theme.spacing.md, 0
        height = math.floor((width - 2 * FRAME) / 1.6 + 0.5) + (noted and 2 or 1) * WINDOW_LINE + 3 * FRAME
    end
    local index = 1
    while groups[index] do
        local titles, items = {}, {}
        repeat
            local group = groups[index]
            titles[#titles + 1] = { text = group.title, x = REACH + #items * (width + aside) }
            items = util.concat(items, group.items)
            index = index + 1
        until not groups[index] or #items + #groups[index].items > columns
        if titles[1].text then self:labels(titles) end
        self:grid(items, columns, look, left, width, height, gap, aside)
    end
end

function Sheet:pairs(items)
    for _, row in ipairs(util.chunk(items, 2)) do
        local line = self:line("pair:" .. row[1].id .. "\n" .. (row[2] and row[2].id or ""), ROW)
        for at, item in ipairs(row) do
            self:place(line,
                {
                    item = item,
                    look = "row",
                    x = (at - 1) * (HALF + GUTTER),
                    y = 0,
                    width = HALF + 2 * REACH,
                    height =
                        ROW
                })
        end
    end
end

-- The best match, larger, over the rest.
function Sheet:results(items)
    for index, item in ipairs(items) do
        local top = index == 1
        local height = top and theme.top_result_height or ROW
        local line = self:line((top and "top:" or "row:") .. item.id,
            height + (top and #items > 1 and theme.spacing.sm or 0))
        self:place(line, { item = item, look = top and "top" or "row", x = 0, y = 0, width = WIDE, height = height })
    end
end

function Sheet:rows(items)
    for _, item in ipairs(items) do
        self:place(self:line("row:" .. item.id, ROW),
            { item = item, look = "row", x = 0, y = 0, width = WIDE, height = ROW })
    end
end

-- The room between a column's groups. Where the window would cut a row to the top of its icon, the groups over it
-- stand further apart, so that row starts under the cut and no gap opens inside a group.
local function gap_of(groups)
    local y, gaps = 0, -1
    for _, group in ipairs(groups) do
        if #group.items > 0 then
            gaps = gaps + 1
            local top = y + gaps * theme.spacing.lg + LABEL
            local shown = (FOLD - top) % ROW
            if top + ROW <= FOLD and top + #group.items * ROW > FOLD then
                return theme.spacing.lg + (gaps > 0 and shown < ROW / 2 and math.ceil(shown / gaps) or 0)
            end
            y = y + LABEL + #group.items * ROW
        end
    end
    return theme.spacing.lg
end

---Two columns of titled groups, side by side in one line since their rows do not meet.
---@param columns { title: string, items: table[] }[][]
function Sheet:columns(columns)
    local tallest, placed, labels = 0, {}, {}
    for column, groups in ipairs(columns) do
        local x, y, gap = (column - 1) * (HALF + GUTTER), 0, gap_of(groups)
        for _, group in ipairs(groups) do
            if #group.items > 0 then
                y = y + (y > 0 and gap or 0)
                -- A heading without a whole row under it waits for the scroll.
                if y < FOLD and y + LABEL + ROW > FOLD then y = FOLD end
                labels[#labels + 1] = { text = group.title, x = x + REACH, y = y, width = HALF }
                y = y + LABEL
                for _, item in ipairs(group.items) do
                    placed[#placed + 1] = {
                        item = item,
                        look = "row",
                        x = x,
                        y = y,
                        width = HALF + 2 * REACH,
                        height =
                            ROW,
                        column = column
                    }
                    y = y + ROW
                end
            end
        end
        tallest = math.max(tallest, y)
    end
    local line = self:line("columns", tallest)
    line.labels = labels
    for _, cell in ipairs(placed) do self:place(line, cell) end
end

---The finished sheet, with the room under it.
function Sheet:done()
    self.height = self.height + theme.spacing.md
    return self
end

---The cell an arrow leads to from `from`, or nil at the edge.
---@param cells LauncherCell[]
---@param from integer
---@param key "Left"|"Right"|"Up"|"Down"
---@return integer?
function M.step(cells, from, key)
    local here = cells[from]
    local forward = key == "Right" or key == "Down"
    if (key == "Left" or key == "Right") and not here.column then
        return math.max(1, math.min(#cells, from + (forward and 1 or -1)))
    end
    local sideways = key == "Left" or key == "Right"
    local best, nearest = nil, math.huge
    for index, cell in ipairs(cells) do
        local along = (sideways and cell.x - here.x or cell.y - here.y) * (forward and 1 or -1)
        if along > 1 then
            local across = math.abs(sideways and cell.y - here.y or cell.x - here.x)
            -- In a column the nearest row; in a grid the next line, then the nearest cell on it.
            local distance = sideways and across or along * 10 + across * (here.column and 99 or 1)
            if distance < nearest then
                best, nearest = index, distance
            end
        end
    end
    return best
end

return M
