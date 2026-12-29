-- What the updater printed, following its newest line, and the button that copies it all.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local service = require("lib.updates")
local cell = require("components.cell")
local panel_action_icon = require("components.panel_action_icon")
local section_header = require("components.section_header")

local lines = service.log_lines
local has_lines = lines:map(function(list) return #list > 0 end)

-- Failures stand out in two hundred lines of pacman output.
local function colour(line)
    local lowered = line:lower()
    -- Prefixes, not words: package names such as libgpg-error fill the transaction summary.
    return (lowered:find("error:", 1, true) or lowered:find("failed", 1, true) or lowered:find("[fail", 1, true))
        and theme.RED or lowered:find("warning:", 1, true) and theme.PEACH
        or (line:find("^▶") or line:find("^%[ OK %]") or line:find("^::")) and theme.FG or theme.DIM
end

local entries = lines:map(function(list)
    local key_of = util.unique_keys()
    return util.map(list, function(line) return { id = key_of(line), text = line } end)
end)

local M = { has_lines = has_lines }

---@param slot string
function M.copy(slot)
    return panel_action_icon(icons.copy, function()
        process.detach("wl-copy", { table.concat(lines:get(), "\n") })
    end, { slot = slot, visible = has_lines })
end

--- The label over a well, with the copy button.
---@param slot string
---@param top? integer The room above.
function M.header(slot, top)
    local copy = M.copy(slot)
    -- Its blank side hangs past the edge.
    copy.margin = { right = -(theme.control.sm - theme.icon.md) // 2 }
    local header = section_header("Output", { top = top, trailing = copy })
    -- The copy button comes with the first line; its room is there before.
    header.min_height = theme.control.sm + theme.spacing.xs
    return header
end

--- A maker of wells that share the scroll called `name`; only one of them may be drawn at a time.
---@param name string
---@return fun(height?: integer|"fill"): Node well Default height: its lines, up to `theme.update_log_height`.
function M.wells(name)
    local offset = scroll(name)
    -- ponytail: the log follows its newest line even after a scroll back. The offset trails `reveal` by a
    -- layout pass, so user scrolls are undetectable; needs an engine "wheel moved this viewport" signal.
    lines:on_change(function(list)
        if #list > 0 then offset:reveal(#list) end
    end)
    return function(height)
        local fills = height == "fill"
        return rect {
            width = "fill",
            height = height,
            padding = theme.spacing.md,
            radius = theme.radius.md,
            background = theme.WELL,
            children = {
                cell("No output yet", theme.DIM, theme.font.sm, {
                    align = "center", align_v = "center", visible = util.choose(has_lines, false, true),
                }),
                -- Whatever has scrolled off the top fades out there.
                rect {
                    width = "fill",
                    height = height and "fill",
                    visible = has_lines,
                    mask = offset:map(function(at)
                        return {
                            gradient = "linear",
                            stops = { { 0, theme.with_opacity("#000000", at > 0 and 0.3 or 1) }, { 0.15, "#000000" }, { 1, "#000000" } },
                        }
                    end),
                    children = { list {
                        width = "fill",
                        height = fills and "fill" or nil,
                        max_height = not fills and theme.update_log_height - 2 * theme.spacing.md or nil,
                        -- In a tall well a few lines start at the top, under their label.
                        align_v = not fills and "end" or nil,
                        scroll = offset,
                        items = entries,
                        key = function(entry) return entry.id end,
                        each = function(entry)
                            return cell(entry.text, colour(entry.text), theme.font.xs, {
                                width = "fill",
                                wrap = "word",
                                max_lines = 3,
                                font = theme.mono_font,
                                line_height = theme.update_log_line / theme.font.xs,
                            })
                        end,
                    } },
                },
            },
        }
    end
end

return M
