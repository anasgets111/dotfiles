-- The developer tools of `config/dev_tools.lua`: which are installed, which a run takes, and running them.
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

function M.clear_log() M.log:set({}) end

-- One `session_process` runs the whole plan as a `sh` script that writes its own log, so a run outlives the reloads
-- that kill a `process.run` child. `M.read` reads the log back.
local runner = session_process { name = "updates-tools" }
local LOG = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/mantle-updates-tools.log"
-- The first line names the run, so the last one's log is never taken for it, and the last ends it.
local RUN, END = "■ run ", "■ finished"

local function quote(text)
    return "'" .. text:gsub("'", "'\\''") .. "'"
end

-- `▶ name`, what the tool prints, then `[ OK ]` or `[FAIL] <exit code> <command>` at the first command to fail.
-- Results start with a newline, since a tool may end without one. `$1` is the log.
function M.script(names, token)
    local lines = { 'exec >"$1" 2>&1 </dev/null', "echo " .. quote(RUN .. token) }
    for _, name in ipairs(names) do
        local tool = util.find(entries, function(entry) return entry.name == name end)
        local steps = util.map(tool and tool.run or {}, function(command)
            return string.format('%s || { printf "\\n[FAIL] $? %%s\\n" %s; exit; }',
                table.concat(util.map(command, quote), " "), quote(command[1]))
        end)
        lines[#lines + 1] = "echo " .. quote("▶ " .. name)
        lines[#lines + 1] = "(\n" .. table.concat(steps, "\n") .. "\nprintf '\\n[ OK ]\\n'\n)"
    end
    lines[#lines + 1] = "echo " .. quote(END)
    return table.concat(lines, "\n")
end

-- `token` names the run.
function M.start(names, token)
    runner:start("sh", { "-c", M.script(names, token), "sh", LOG })
end

-- Run `token`'s log as `{ lines, tool, failures, done }`, or nil while the file is another run's. `tool` is the last
-- one begun. `exited`: a tool without a result was stopped.
function M.parse(text, plan, exited, token)
    local first = text:match("^[^\n]*")
    if first ~= RUN .. token then return nil end
    local lines, failures, own, tool, open, done = {}, {}, {}, 0, false, exited
    for line in text:sub(#first + 2):gmatch("[^\n]+") do
        local code, command = line:match("^%[FAIL%] (%d+) (.+)$")
        local result
        if line == END then
            done = true
            break
        elseif line == "▶ " .. (plan[tool + 1] or "") then
            tool, open, own = tool + 1, true, {}
        elseif open and line == "[ OK ]" then
            open, result = false, "[ OK ] " .. plan[tool]
        elseif open and code then
            failures[#failures + 1] = { name = plan[tool], reason = model.tool_reason(tonumber(code), command, own) }
            open, result = false, "[FAIL] " .. plan[tool]
        else
            own[#own + 1] = line
        end
        lines[#lines + 1] = result or line
    end
    if done and open then
        failures[#failures + 1] = { name = plan[tool], reason = "Stopped before it finished" }
    end
    local shown = util.map({ table.unpack(lines, math.max(1, #lines - LOG_LINES + 1)) }, model.strip_ansi)
    return { lines = shown, tool = math.max(tool, 1), failures = failures, done = done }
end

-- Reads run `token`'s log into `M.log`, then `done(report)` as `M.parse` gives it.
function M.read(plan, token, done)
    -- Before the read, or the last lines could come between the two.
    local exited = runner.running:get() == false
    -- Not `file.read`, which refuses a log with a broken character.
    process.capture("cat", { LOG }, function(text, code)
        -- A reload stopped it.
        if code == nil then return end
        local report = M.parse(text, plan, exited, token)
        if report then
            M.log:set(report.lines)
        elseif exited then
            report = { tool = 1, done = true, failures = { { name = plan[1], reason = "It couldn't be started" } } }
        end
        done(report)
    end)
end

return M
