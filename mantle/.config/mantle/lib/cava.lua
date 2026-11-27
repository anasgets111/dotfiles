-- Cava's spectrum while a player plays: `levels` holds BARS numbers in 0..1, zeros otherwise, and
-- `levels.frame` counts frames so a shader can move with the music and stop with it.
local cava = {}

local idle = require("lib.idle")

-- `config/cava` sets the same count; both `shaders/cava_*.frag` pack it four to a `vec4`.
cava.BARS = 256
local RETRY_MS = 3000
-- ponytail: the drift jumps once per wrap (55 min at 30 fps), so the shader's float32 phase keeps
-- sub-milliradian steps. A phase computed in Lua modulo each line's period is the upgrade.
local FRAME_WRAP = 100000

local ZERO = {}
for index = 1, cava.BARS do
    ZERO[index] = 0
end

-- A table seed never re-seeds, so a reload keeps the last frame until `sync` writes.
cava.levels = state("cava_levels", ZERO)

local function playing(mpris)
    for _, player in ipairs((mpris and mpris.players) or {}) do
        if player.play_state == "playing" then
            return true
        end
    end
    return false
end
cava.playing = mantle.mpris:map(playing, false)
local lock_active = mantle.lock:map(function(lock) return lock.active end, true)

-- Nothing shows the spectrum behind the lock or a blanked screen.
local active = computed({ cava.playing, idle.blanked, lock_active }, function(is_playing, blanked, locked)
    return is_playing and not blanked and not locked
end, false)

local child
local frames = 0
local silent = false

local function clear_levels()
    if not silent then
        silent = true
        cava.levels:set(ZERO)
    end
end

local function sync(on)
    if not on then
        if child then
            child:kill()
            child = nil
        end
        clear_levels()
        return
    end
    if child then
        return
    end
    local handle
    handle = process.run("cava", { "-p", mantle.config_dir .. "/config/cava" }, function(line, stream)
        if child ~= handle then
            return
        end
        if stream == "stderr" then
            log.warn("cava:", line)
            return
        end
        local frame, count, nonzero = {}, 0, false
        for digits in line:gmatch("%d+") do
            count = count + 1
            local level = tonumber(digits) / 1000
            frame[count] = level
            if level > 0 then
                nonzero = true
            end
        end
        if count == cava.BARS then
            if not nonzero then
                clear_levels()
                return
            end
            silent = false
            frames = frames % FRAME_WRAP + 1
            frame.frame = frames
            cava.levels:set(frame)
        end
    end, function(code)
        -- A killed child exits after `sync` cleared or replaced it.
        if child ~= handle then
            return
        end
        child = nil
        clear_levels()
        -- `nil` is a kill or a failed spawn, which the engine logs; a nonzero exit retries.
        if code ~= nil then
            log.warn("cava exited with", code)
            timer(RETRY_MS, function() sync(active:get()) end)
        end
    end)
    child = handle
end

active:on_change(sync)
sync(active:get())

return cava
