-- Shared panel and modal navigation; domain modules own their contents.
local M = {}

local disclosure = require("lib.disclosure")
local util = require("lib.util")

-- The bar host centres its card on x and width, then clamps it to the output.
M.popup_anchor = state("popup_anchor", { x = 0, y = 0, width = 70, height = 24 })

M.panel_open = state("panel_open", false)
M.panel_kind = state("panel_kind", "")
M.panel_instance = state("panel_instance", 0)
-- Opened by the pointer resting on its button: it goes when the pointer does, never takes the keyboard and lets
-- clicks through beside it. Any other opening pins it.
M.panel_peek = state("panel_peek", false)
-- The screen whose bar the pointer was last on, and the one the panel opened from; "" is every screen.
M.pointer_output = state("pointer_output", "")
M.panel_output = state("panel_output", "")

-- One string permits only one modal and makes `mantle toggle modal launcher` a single keybind.
M.active_modal = state("modal", "")
-- The pointer over the whole modal surface, which no card's open animation moves.
M.modal_pointer = pointer("modal_host")

function M.panel_is(kind)
    return M.panel_open:get() and M.panel_kind:get() == kind
end

function M.close_panel()
    M.panel_open:set(false)
    M.panel_peek:set(false)
end

-- Its screen unplugged: nothing unseen may stay open and hold the keyboard.
mantle.screens:on_change(function(screens)
    local on = M.panel_output:get()
    if on ~= "" and not util.find(screens, function(screen) return screen.name == on end) then
        M.close_panel()
    end
end)

function M.open_panel(kind, rect)
    local screen = util.find(mantle.screens:get() or {}, function(item) return item.name == M.pointer_output:get() end)
    M.panel_output:set(screen and screen.name or "")
    M.panel_peek:set(false)
    local was_open = M.panel_open:get()
    if was_open and M.panel_kind:get() == kind then
        M.popup_anchor:set(rect)
        return
    end
    disclosure.reset()
    -- A panel and a modal never share the screen.
    M.active_modal:set("")
    M.popup_anchor:set(rect)
    M.panel_kind:set(kind)
    if not was_open then
        M.panel_instance:set(M.panel_instance:get() + 1)
    end
    M.panel_open:set(true)
end

--- A bar button's pill on one screen, whose clickable box may reach further.
---@param slot string
---@param output string
function M.bar_rect(slot, output)
    return geometry("bar-" .. slot .. "-" .. output)
end

--- Set by a click that closed what was open: the button under the pointer has nothing to say until the pointer comes
--- back to it.
M.tooltip_quiet = state("tooltip_quiet", false)

local function something_open() return M.panel_open:get() or M.active_modal:get() ~= "" end

--- Runs what a click on the bar does.
---@param run fun()
function M.on_bar_click(run)
    local was = something_open()
    run()
    if was and not something_open() then M.tooltip_quiet:set(true) end
end

-- The bar button a panel hangs from, where it is not named as the panel is.
local SLOTS = { audio = "volume", notifications = "clock" }

--- Opens a panel under its own button, asked for from elsewhere: on the screen of the panel it replaces, else on
--- the one in use.
function M.open_from_bar(kind)
    local output = M.panel_open:get() and M.panel_output:get() or ""
    if output == "" then output = util.focused_output(mantle.workspaces:get()) end
    local rect = M.bar_rect(SLOTS[kind] or kind, output):get()
    if rect.width <= 1 then
        -- Its button is hidden: near the end most of them sit at.
        local screens = mantle.screens:get() or {}
        local screen = util.find(screens, function(item) return item.name == output end) or screens[1]
        rect = { x = (screen and screen.width or 1920) * 0.85, y = 0, width = 1, height = 1 }
    end
    M.pointer_output:set(output)
    M.open_panel(kind, rect)
end

--- Never takes the place of a panel or a modal.
function M.peek_panel(kind, rect)
    if M.panel_open:get() or M.active_modal:get() ~= "" then return end
    M.open_panel(kind, rect)
    M.panel_peek:set(true)
end

function M.toggle_panel(kind, rect)
    local on = M.panel_output:get()
    -- From another screen's bar it moves there.
    local here = on == "" or on == M.pointer_output:get()
    if M.panel_is(kind) and here and not M.panel_peek:get() then
        M.close_panel()
        return
    end
    M.open_panel(kind, rect)
end

-- A bar button's `on_buttons` handler for its panel.
function M.panel_toggler(kind)
    return function(rect) M.toggle_panel(kind, rect) end
end

function M.panel_showing(kind)
    return computed({ M.panel_open, M.panel_kind }, function(open, current)
        return open and current == kind
    end)
end

function M.modal_showing(kind)
    return util.is(M.active_modal, kind)
end

-- Includes modal changes made through `mantle toggle`.
M.active_modal:on_change(function(kind)
    if kind ~= "" and M.panel_open:get() then
        M.close_panel()
    end
end)

-- Closing includes Escape, a click, `mantle toggle`, and replacement by another modal.
function M.on_modal_close(kind, fn)
    M.active_modal:on_change(function(_, before)
        if before == kind then
            fn()
        end
    end)
end

-- A delayed close must not dismiss a later modal.
function M.close_modal(kind)
    if M.active_modal:get() == kind then
        M.active_modal:set("")
    end
end

-- What the launcher's next open has in its search.
M.launcher_text = state("launcher_text", "")

---From another modal's click or key.
---@param kind "launcher"|"wallpaper_picker"
---@param text? string
function M.open_launcher(kind, text)
    M.launcher_text:set(text or "")
    M.active_modal:set(kind)
    focus_target("launcher_search"):request()
end

function M.toggle_modal(kind)
    M.active_modal:set(M.active_modal:get() == kind and "" or kind)
end

return M
