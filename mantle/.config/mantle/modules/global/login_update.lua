-- Offers to copy a newer login screen over the installed one, which root owns and no update reaches. One button, one
-- password; the next restart shows it. "Not now" lasts until the next login.
local theme = require("config.theme")
local util = require("lib.util")
local cell = require("components.cell")
local top_card = require("components.top_card")
local spinner = require("components.spinner")
local action_button = require("components.action_button")
local new_screen = require("modules.global.new_screen")

-- The number in the checkout this folder is a link into, then the installed one: 0 for a copy from before the
-- numbers. Silent where this login screen is not the one in use.
local NUMBERS = [[
[ "$(readlink -f /etc/systemd/system/display-manager.service)" = /usr/lib/systemd/system/greetd.service ] || exit
grep -qs /etc/greetd/start /etc/greetd/config.toml && [ -e /etc/greetd/mantle/components/lock_scene.lua ] || exit
cat "$(readlink -f "$1")/../../../login/version.lua"
cat /etc/greetd/mantle/version.lua 2>/dev/null || echo return 0
]]

local UPDATE = [[exec pkexec "$(readlink -f "$(readlink -f "$1")/../../../login/setup.sh")" "$(command -v mantle)"]]

-- `NONE` until read, and on a machine that should not be asked. `READING` is from the press until the result is in.
local NONE, READING = -1, -2
local wanted, have = state("login_update_wanted", NONE), state("login_update_have", NONE)
-- The card put away for this login, and the number last tried.
local later, tried = state("login_update_later", ""), state("login_update_tried", NONE)
-- Outlives a reload, which a colour change alone brings.
local runner = session_process { name = "login-update" }
local run = mantle.processes:map(function(processes)
    return processes.sessions["login-update"] or { running = false }
end, { running = false })

local function read()
    process.capture("sh", { "-c", NUMBERS, "sh", mantle.config_dir }, function(out)
        local numbers = {}
        for number in (out or ""):gmatch("return (%d+)") do numbers[#numbers + 1] = tonumber(number) end
        wanted:set(numbers[1] or NONE)
        have:set(numbers[2] or NONE)
    end)
end
run:on_change(function(now, before)
    -- One that ends at once is never seen running.
    if before and not now.running and (before.running or now.started_at ~= before.started_at
            or now.start_error ~= before.start_error) then
        have:set(READING)
        read()
    end
end)
read()

local function start()
    tried:set(wanted:get())
    have:set(READING)
    runner:start("sh", { "-c", UPDATE, "sh", mantle.config_dir })
end

-- pkexec's own answer when the password card is closed.
local CANCELLED = 126
local phase = computed({ have, wanted, tried, later, run },
    function(has, newest, last, put_off, now)
        if now.running or has == READING then return "running" end
        if has < 0 then return "" end
        local name = has < newest and (last == newest and now.exit_code ~= CANCELLED and "failed" or "ask")
            or last == newest and "done" or ""
        return put_off == name .. newest and "" or name
    end, "")

local WORDS = {
    ask = {
        title = "The login screen has an update",
        detail = "Takes your password and a restart",
        verb = "Update",
        run = start,
    },
    running = { title = "Updating the login screen", detail = "It goes on by itself once your password is in" },
    failed = { title = "The login screen did not change", detail = "The one you have still works", verb = "Try again", run = start },
    done = { title = "The login screen is updated", detail = "It shows after the next restart", verb = "OK" },
}

-- After the cards that stand in the same place and do not wait.
local asking = mantle.outputs:map(function(outputs) return outputs.pending ~= nil end, false)
local shown = computed({ phase, new_screen.shown, asking, state("screen_change_failed", false) },
    function(name, plugged, changed, failed)
        return name ~= "" and not plugged and not changed and not failed
    end, false)
-- Held, so the card keeps its words while it fades.
local held = util.hold(phase:map(function(name) return name ~= "" and name or nil end), "ask")

return top_card {
    id = "login_update",
    output = "active",
    shown = shown,
    children = held:map(function(name)
        local words = WORDS[name]
        local function close() later:set(name .. wanted:get()) end
        return { row {
            width = "fill",
            align_v = "center",
            spacing = theme.spacing.sm,
            children = util.concat({ column { width = "fill", align_v = "center", children = {
                cell(words.title, theme.FG, theme.font.md, { bold = true, width = "fill" }),
                cell(words.detail, theme.DIM, theme.font.sm, { width = "fill", wrap = "word", max_lines = 2 }),
            } } }, util.concat(words.run and { action_button("Not now", close, "login-update-later", { tone = "text" }) } or {},
                { words.verb and action_button(words.verb, words.run or close, "login-update-go", { tone = "main" })
                or spinner(util.is(phase, "running"), theme.icon.md, theme.DIM) })),
        } }
    end),
}
