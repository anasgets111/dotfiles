-- What a wheel handler does with its steps. A touchpad sends fractions of a notch, and natural scrolling
-- reverses them, which suits a page but not a level.
local wheel = {}

--- The whole notches in `steps` and what `held.rest` kept of earlier ones, `0` until they make one.
---@param held { rest: number }
---@param steps number
---@return integer
function wheel.whole(held, steps)
    -- Starts over on a reversal; 1e-4 rounds f32 0.9999... up.
    local total = (held.rest * steps < 0 and 0 or held.rest) + steps
    local whole = math.modf(total + (total < 0 and -1e-4 or 1e-4))
    held.rest = total - whole
    return math.tointeger(whole) or 0
end

--- `wheel.whole` for a level: fingers or wheel moving up raise it, whatever the scroll direction setting.
---@param held { rest: number }
---@param steps number
---@param scroll? WheelScroll
---@return integer
function wheel.level(held, steps, scroll)
    -- Hyprland never reports `inverted`; `hypr/config/input.lua` has natural scrolling on for touchpads alone.
    local inverted = scroll and (scroll.inverted
        or scroll.source == "finger" and (mantle.workspaces:get() or {}).compositor == "hyprland")
    return wheel.whole(held, inverted and -steps or steps)
end

return wheel
