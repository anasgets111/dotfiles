-- The focused window's icon and title in the centre zone. `workspaces` carries no window list, but
-- `active_client` is in every snapshot.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")

-- This node is anchored unconditionally; hiding it moves the midpoint when the last window closed.
local NOTHING = { icon = "applications-system", title = "Desktop" }

-- The client is `nil` whenever nothing holds focus. A splash or a freshly mapped terminal sets no
-- title, so it captions as its desktop entry's name, then its raw `app_id`.
local caption = computed({ mantle.applications, mantle.workspaces }, function(applications, workspaces)
    local client = workspaces.active_client
    if not client then
        return NOTHING
    end
    local entry = util.app_entry(applications, client.app_id)
    return {
        icon = entry and entry.icon or NOTHING.icon,
        title = client.title ~= "" and client.title or entry and entry.name or client.app_id,
    }
end, NOTHING)

local icon_name = caption:map(function(shown) return shown.icon end)
local title = caption:map(function(shown) return shown.title end)
local app_id = mantle.workspaces:map(function(workspaces)
    local client = workspaces.active_client
    return client and client.app_id or ""
end, "")

local content = geometry("active_window")
local function swap(from) return { duration = theme.animation_fast_ms, easing = "out_cubic", from = from } end

-- Keyed by app: a focus change swaps captions; a title change only resizes the box, which clips both.
return rect {
    width = content:map(function(rect) return rect.width end),
    height = theme.item_height,
    align_h = "center",
    align_v = "center",
    clip = "box",
    animate = { width = theme.spring_tracking },
    children = app_id:map(function(key)
        return { row {
            id = key,
            geometry = content,
            height = "fill",
            align_v = "center",
            spacing = theme.spacing.xs,
            opacity = 1,
            translate = { y = 0 },
            animate = {
                opacity = swap(0),
                translate = swap({ y = theme.spacing.sm }),
                exit = { duration = theme.animation_fast_ms, easing = "in_quad", opacity = 0, translate = { y = -theme.spacing.sm } },
            },
            children = {
                -- The centre caption is the bar's one piece of prose, so its icon reads as an app.
                icon { name = icon_name, size = theme.control.sm, align_v = "center" },
                cell(util.bold(title), theme.FG, theme.font.sm, { align_v = "center", max_width = theme.title_width }),
            },
        } }
    end),
}
