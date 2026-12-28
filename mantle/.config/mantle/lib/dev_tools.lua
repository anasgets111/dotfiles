-- The developer tools of `config/dev_tools.lua`: which are installed, which a run takes, and running one.
local util = require("lib.util")
local model = require("lib.update_model")
local entries = require("config.dev_tools")

-- As many as the Supervisor's `install_log` tail.
local LOG_LINES = 200

local M = {}

-- Which `requires` binaries are on `PATH`; named state keeps the last answer while a reload re-probes.
M.present = state("updates_tools_present", {})
-- Output of the last run's tools, apart from the run so a line does not rerun every map of it.
M.log = state("updates_tool_log", {})

function M.probe()
    local args = { "-c", 'for n; do command -v "$n" >/dev/null && echo "$n"; done', "sh" }
    for _, tool in ipairs(entries) do
        args[#args + 1] = tool.requires
    end
    util.lines("sh", args, function(found)
        local present = {}
        for _, name in ipairs(found) do present[name] = true end
        M.present:set(present)
    end)
end

-- Ticked (absent counts as ticked) and on `PATH`; with `only`, the tools it names, ticked or not.
function M.runnable(flags, present, only)
    local names = {}
    for _, tool in ipairs(entries) do
        if present[tool.requires] and (only and only[tool.name] or not only and flags[tool.name] ~= false) then
            names[#names + 1] = tool.name
        end
    end
    return names
end

local buffer = util.concat(M.log:get())
local flush_timer

local function flush()
    if not flush_timer then
        return
    end
    flush_timer:cancel()
    flush_timer = nil
    M.log:set(util.concat(buffer))
end

local function append(line)
    buffer[#buffer + 1] = model.strip_ansi(line)
    if #buffer > LOG_LINES then
        table.remove(buffer, 1)
    end
    if not flush_timer then
        flush_timer = timer(100, flush)
    end
end

function M.clear_log()
    flush()
    buffer = {}
    M.log:set({})
end

-- Stops at the first non-zero exit. `env` turns a command missing from `PATH` into exit 127, so
-- `nil` is a signal or a reload's kill.
local function run_commands(commands, index, done)
    local command = commands[index]
    if command == nil then
        return done(0)
    end
    process.run("env", util.concat({ "--" }, command), append, function(code)
        if code ~= 0 then
            return done(code, command)
        end
        run_commands(commands, index + 1, done)
    end)
end

-- Runs the tool called `name`, then `done(code, reason)`; `reason` is set when it exited non-zero.
-- ponytail: `process.run` dies with every reload, which ends the run at that tool. `session_process`
-- survives reloads but captures no output; needs one that does.
function M.run(name, done)
    local tool = util.find(entries, function(entry) return entry.name == name end)
    append("▶ " .. name)
    flush()
    run_commands(tool and tool.run or {}, 1, function(code, command)
        local reason = code and code ~= 0 and model.tool_reason(code, command, buffer) or nil
        append((code == 0 and "[ OK ] " or "[FAIL] ") .. name)
        flush()
        done(code, reason)
    end)
end

return M
