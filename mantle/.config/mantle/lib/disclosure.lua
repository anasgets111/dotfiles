-- Bar panels share an always-mapped surface, so reset_on_close cannot reset their disclosures.
-- Reset on the next open; closing must leave the current content intact through its exit tween.
local disclosure = {}
local entries, scrolls = {}, {}

---@generic T
---@param name string
---@param initial T
---@return StateSignal<T>
function disclosure.state(name, initial)
    local signal = state(name, initial)
    entries[#entries + 1] = { signal, initial }
    return signal
end

-- A list's scroll, back at the top on the next open.
function disclosure.scroll(name)
    local signal = scroll(name)
    scrolls[#scrolls + 1] = signal
    return signal
end

function disclosure.reset()
    for _, signal in ipairs(scrolls) do
        signal:scroll_to(0)
    end
    for _, entry in ipairs(entries) do
        local signal, initial = entry[1], entry[2]
        if type(initial) ~= "table" or next(signal:get()) ~= nil then
            signal:set(initial)
        end
    end
end

return disclosure
