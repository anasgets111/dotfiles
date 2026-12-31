-- Passwords are typed in the first layout: the lock screen and the polkit dialog switch to it, and the last of
-- them to close brings the other one back. Not in `lib/`: reading `mantle.polkit` registers the agent, and the
-- login screen loads `lib/`.
local layout_before = state("layout_before_prompt", 0)
-- niri keeps a layout per window, so the switch back can land on the closing prompt: checked again once focus is back.
local SETTLE_MS = 400
---@type TimerHandle?
local settling = nil

local prompting = computed({
    mantle.polkit:map(function(polkit) return polkit.active end, false),
    mantle.lock:map(function(lock) return lock.active end, false),
}, function(asking, locked) return asking or locked end)

prompting:on_change(function(open)
    if settling then settling:cancel() end
    settling = nil
    local keyboard = mantle.keyboard:get()
    local index = open and keyboard and keyboard.active_layout_index or 0
    if index > 0 then
        mantle.keyboard:switch_layout(0)
    elseif not open and layout_before:get() > 0 then
        local back = layout_before:get()
        mantle.keyboard:switch_layout(back)
        settling = timer(SETTLE_MS, function()
            settling = nil
            if mantle.keyboard:get().active_layout_index ~= back then mantle.keyboard:switch_layout(back) end
        end)
    end
    layout_before:set(index)
end)
