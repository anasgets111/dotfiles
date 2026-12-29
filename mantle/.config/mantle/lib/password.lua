-- One password attempt at the lock, login or polkit prompt: whether it is being checked, whether the last one
-- failed, the shake a failure plays, and the line that says so. The password itself never reaches Lua.
local util = require("lib.util")

-- A wrong password shakes the field left and right, damping out.
local SHAKE = {
    duration = 60,
    easing = "in_out_quad",
    keyframes = { { x = 0 }, { x = -10 }, { x = 10 }, { x = -6 }, { x = 6 }, { x = -2 }, { x = 0 } },
}
local ERROR_TEXT = {
    ["authentication failed"] = "Incorrect password. Try again.",
    ["too many attempts"] = "Too many attempts. Try again later.",
}

---@param capability "lock"|"polkit"|"greeter" Its state drives busy and failure.
---@param opts? { idle?: string, wrong?: string, status?: fun(state: table?): string? } `idle` is the line while waiting for input; `wrong` replaces the wrong password's words; `status` a message that outranks the default ones.
---@return { busy: Signal<boolean>, failed: Signal<boolean>, shake: Signal, feedback: Signal<string> } `shake` is the field's `animate.translate`.
return function(capability, opts)
    opts = opts or {}
    local function verdict(error)
        return error == "authentication failed" and opts.wrong or ERROR_TEXT[error]
    end
    local source = mantle[capability]
    local busy = source:map(function(state)
        return state.authenticating or (capability == "lock" and state.unlocking)
    end, false)
    local failed = source:map(function(state)
        return (capability == "greeter" or state.active) and not state.authenticating and
            not (capability == "lock" and state.unlocking) and
            state.error ~= ""
    end, false)
    -- Each failure ends an attempt, so the falling edge of `authenticating` replays the shake.
    local authenticating = source:map(function(state) return state.authenticating end, false)
    local shake = computed({ pulse(authenticating, SHAKE.duration * #SHAKE.keyframes), failed },
        function(fresh, error_shown)
            return fresh and error_shown and SHAKE or nil
        end)
    local feedback = source:map(function(state)
        local status = opts.status and opts.status(state)
        if status then
            return status
        end
        -- PAM's own lines, such as a lockout: its verdict alone reads as a typing mistake. A retry sends them again.
        local said, error = {}, state.error
        for _, message in ipairs(state.messages) do
            if not util.find(said, function(text) return text == message.text end) then said[#said + 1] = message.text end
        end
        if #said > 0 then
            if error ~= "" and not ERROR_TEXT[error] then said[#said + 1] = error end
            return table.concat(said, " ")
        end
        if state.authenticating then
            return "Checking…"
        end
        return verdict(error) or (error ~= "" and error) or opts.idle or ""
    end)
    return { busy = busy, failed = failed, shake = shake, feedback = feedback }
end
