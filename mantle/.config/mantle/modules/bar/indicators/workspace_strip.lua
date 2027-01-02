-- One circle per workspace, collapsing to the active one a moment after the pointer leaves. An accent disc
-- glides under the active one; a populated circle has a ground, an empty one only its number. A circle draws
-- its latest window's icon when `applications` knows the `app_id`, else its `number`, the keybind's target. A
-- named workspace has none, so it shows its name's first two letters.
--
-- It collapses to the focused output's `active_workspace`, else the first's, on every bar alike.
--
-- Hyprland lists no empty workspaces and creates a numbered one on focus, so this pads to ten dimmed
-- slots, then lists named workspaces after them; Niri keeps a trailing empty workspace and needs none.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local preview = require("modules.bar.workspace_preview")

local PADDED_SLOTS = 10
-- A press held this long becomes a drag.
local HOLD_MS = 200
-- The circles slide in under a pointer that only came to look, so nothing answers until it has moved this far.
local WAKE_PX = 4
local COLLAPSE_MS = 120
local SIZE, PITCH = theme.workspace_size, theme.workspace_pitch

local function output_of(workspaces)
    return util.find(workspaces.outputs, function(output) return output.focused_workspace ~= nil end)
        or workspaces.outputs[1]
end

-- Pad up to `PADDED_SLOTS` or the highest number in use. On Hyprland a numbered workspace's `id` is
-- its number as a string, and focusing a missing one creates it, so a padded entry carries the `id` a
-- real one would. Named workspaces have no number and follow the padded range.
local function workspaces_of(workspaces)
    if workspaces.compositor ~= "hyprland" then
        local out = output_of(workspaces)
        return out and out.workspaces or {}
    end
    -- Ids are global on Hyprland, so one strip holds every screen's.
    local listed = {}
    for _, output in ipairs(workspaces.outputs) do
        listed = util.concat(listed, output.workspaces)
    end
    local by_number, named, highest = {}, {}, PADDED_SLOTS
    for _, workspace in ipairs(listed) do
        if workspace.number then
            by_number[workspace.number] = workspace
            highest = math.max(highest, workspace.number)
        else
            named[#named + 1] = workspace
        end
    end
    local padded = {}
    for number = 1, highest do
        padded[number] = by_number[number] or { id = tostring(number), number = number, populated = false }
    end
    for _, workspace in ipairs(named) do
        padded[#padded + 1] = workspace
    end
    return padded
end

local function glyph_of(workspace)
    return workspace.number and tostring(workspace.number) or util.first_letters(workspace.name or "", 2)
end

-- The workspace being dragged, by id; `nil` while a press is still only a click.
local dragging_from = state("workspace_drag_from", nil)
local drag_target = state("workspace_drag_target", nil)
local drag_pos = state("workspace_drag_pos", { x = -200, y = -200 })
local drag_icon = state("workspace_drag_icon", "")
local drag_glyph = state("workspace_drag_glyph", "")
local is_dragging = dragging_from:map(function(from)
    return from ~= nil
end)

local active_id = mantle.workspaces:map(function(workspaces)
    local out = output_of(workspaces)
    return out and out.active_workspace
end)
local listed = mantle.workspaces:map(workspaces_of, {})
local over = state("workspace-pill-pointer", false)
local lingering = util.linger(over, COLLAPSE_MS)
local expanded = computed({ lingering, is_dragging, preview.holds_strip }, function(open, dragging, held)
    return open or dragging or held
end)

local awake = preview.awake
local travelled, last = 0, nil
computed({ expanded, pointer("workspace-pill") }, function(open, at)
    travelled = open and travelled + (at and last and math.abs(at.x - last.x) + math.abs(at.y - last.y) or 0) or 0
    last = at
    return travelled > WAKE_PX
end):on_change(function(moved) awake:set(moved) end)

-- The id of the workspace whose circle is nearest a point, `nil` when none is within a circle's width.
local function circle_near(x, y)
    local nearest, best = nil, PITCH
    for _, workspace in ipairs(listed:get()) do
        local rect = geometry("workspace-btn-" .. workspace.id):get()
        local distance = math.abs(x - rect.x - rect.width / 2)
        if rect.width > 0 and distance < best and math.abs(y - rect.y - rect.height / 2) < PITCH then
            nearest, best = workspace.id, distance
        end
    end
    return nearest
end

local press = { at = 0, x = 0, y = 0 }

-- A click runs `focus`; a press held for HOLD_MS and then moved carries the window to another circle.
local function drag_handler(workspace, focus)
    return function(rect, pointer, phase)
        if not awake:get() then return end
        local x, y = rect.x + pointer.x, rect.y + pointer.y
        if phase == "start" then
            dragging_from:set(nil)
            press = { at = mantle.clock:now(), x = x, y = y }
        elseif phase == "move" then
            if dragging_from:get() == nil then
                local moved = math.max(math.abs(x - press.x), math.abs(y - press.y)) > theme.spacing.sm
                if not moved or mantle.clock:now() - press.at < HOLD_MS / 1000 then
                    return
                end
                dragging_from:set(workspace.id)
                drag_icon:set(util.app_icon(workspace):get() or "")
                drag_glyph:set(glyph_of(workspace))
            end
            drag_pos:set({ x = x - SIZE / 2, y = y - SIZE / 2 })
            drag_target:set(circle_near(x, y))
        else
            local dragged, target = dragging_from:get() ~= nil, drag_target:get()
            dragging_from:set(nil)
            local on_source = x >= rect.x and x < rect.x + rect.width and y >= rect.y and y < rect.y + rect.height
            if dragged and target and target ~= workspace.id then
                mantle.windows:move_to_workspace(workspace.window_id, target)
            elseif on_source or dragged and target == workspace.id then
                focus()
            end
        end
    end
end

local function workspace_button(workspace)
    local id = workspace.id
    local slot = "workspace-" .. tostring(id)
    local is_active = util.is(active_id, id)
    local is_drop_target = computed({ dragging_from, drag_target }, function(from, target)
        return target == id and from ~= nil and from ~= id
    end)
    local kept = computed({ expanded, is_active }, function(open, active) return open or active end)
    local function focus_workspace()
        if not awake:get() then return end
        preview.dismiss()
        if not is_active:get() then
            mantle.workspaces:focus(id)
        end
    end

    -- A populated one focuses as its drag ends; adding on_click would send the same focus twice.
    local draggable = workspace.populated and workspace.window_id ~= nil
    local ink = is_active:map(function(active)
        return active and theme.text_contrast(theme.ACCENT, theme.BG, theme.FG) or workspace.populated and theme.FG
            or theme.TEXT_MUTED
    end)
    return rect {
        width = util.choose(kept, PITCH, 0),
        height = "fill",
        clip = "box",
        opacity = util.choose(kept, 1, 0),
        animate = { width = theme.animation_ms, opacity = theme.animation_ms },
        hover = hover(slot),
        cursor = workspace.populated and util.choose(is_dragging, "grabbing", "pointer") or nil,
        accessible_name = workspace.number and ("Workspace " .. workspace.number) or (workspace.name or "Workspace"),
        on_drag = draggable and drag_handler(workspace, focus_workspace) or nil,
        on_click = not draggable and util.on_left(focus_workspace) or nil,
        children = { rect {
            geometry = geometry("workspace-btn-" .. tostring(id)),
            width = SIZE,
            height = SIZE,
            align_h = "center",
            align_v = "center",
            radius = SIZE / 2,
            background = computed({ is_active, hover(slot), is_drop_target }, function(active, hot, drop)
                return active and theme.CLEAR or (drop or hot) and theme.FILL_HOVER
                    or workspace.populated and theme.FILL or theme.CLEAR
            end),
            border_width = theme.border_width_medium,
            border_color = util.choose(is_drop_target, theme.ACCENT, theme.CLEAR),
            opacity = dragging_from:map(function(from) return from == id and theme.opacity.medium or 1 end),
            animate = { background = theme.motion.hover, border_color = theme.motion.hover, opacity = theme.motion.hover },
            children = computed({ util.app_icon(workspace), is_active }, function(art, active)
                -- The one in use says its number, which is all the collapsed strip shows.
                return { art ~= "" and not active and icon {
                    name = art, size = theme.icon.md, align_h = "center", align_v = "center",
                } or cell(glyph_of(workspace), ink, theme.font.sm, { bold = true, align = "center", align_v = "center" }) }
            end),
        } },
    }
end

local active_index = computed({ listed, active_id }, function(entries, id)
    for index, workspace in ipairs(entries) do
        if workspace.id == id then return index end
    end
end)

local disc = rect {
    width = SIZE,
    height = SIZE,
    align_v = "center",
    margin = { left = (PITCH - SIZE) / 2 },
    radius = SIZE / 2,
    background = theme.ACCENT,
    opacity = active_index:map(function(index) return index and 1 or 0 end),
    translate = computed({ active_index, expanded }, function(index, open)
        return { x = open and index and (index - 1) * PITCH or 0, y = 0 }
    end),
    animate = { translate = theme.animation_ms, opacity = theme.animation_ms },
}

local strip = rect {
    height = "fill",
    geometry = geometry("workspace-pill"),
    pointer = pointer("workspace-pill"),
    hover = hover("workspace-pill"),
    on_hover = function(inside) over:set(inside) end,
    children = { disc, list {
        direction = "horizontal",
        height = "fill",
        items = listed,
        each = workspace_button,
        key = function(workspace) return tostring(workspace.id) end,
    } },
}

local drag_ghost = rect {
    width = SIZE,
    height = SIZE,
    visible = is_dragging,
    cursor = "grabbing",
    translate = drag_pos,
    children = computed({ drag_icon, drag_glyph }, function(name, glyph)
        local child = (name and name ~= "") and icon {
            name = name,
            size = theme.icon.lg,
            align_h = "center",
            align_v = "center",
            shadows = { { color = theme.workspace_drag_shadow, blur = theme.workspace_drag_icon_blur, offset = { x = 0, y = theme.workspace_drag_shadow_y } } },
        } or text {
            content = glyph or "",
            font_size = theme.font.sm,
            foreground = theme.FG,
            align_h = "center",
            align_v = "center",
            shadows = { { color = theme.workspace_drag_shadow, blur = theme.workspace_drag_text_blur, offset = { x = 0, y = theme.workspace_drag_shadow_y } } },
        }
        return { child }
    end),
}

return {
    -- Where the strip is heading: `center_side.lua` makes room before the ease reaches it.
    width = computed({ expanded, listed }, function(open, entries) return (open and #entries or 1) * PITCH end),
    geometry = geometry("workspace-pill"),
    indicator = strip,
    drag_ghost = drag_ghost,
    tooltips = { preview.popup },
}
