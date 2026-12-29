-- The waiting packages or the running install, and what an update takes in. `lib/updates.lua` does the work.
local theme = require("config.theme")
local icons = require("config.icons")
local dev_tools = require("config.dev_tools")
local util = require("lib.util")
local store = require("lib.store")
local settings = require("lib.settings")
local service = require("lib.updates")
local tools = require("lib.dev_tools")
local model = require("lib.update_model")
local cell = require("components.cell")
local chip = require("components.chip")
local fade = require("components.fade")
local meter = require("components.meter")
local toggle = require("components.toggle")
local callout = require("components.callout")
local segmented = require("components.segmented")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local parts = require("modules.global.settings.parts")

local PAGE = "updates"
local SOURCES = "Sources"
local ROW_HEIGHT = theme.control.md + theme.spacing.xs
local VERSION_WIDTH = theme.tile_tall + theme.spacing.sm
local SIZE_WIDTH = theme.settings_gap + theme.spacing.lg

local phase, look, log_lines = service.phase, service.look, service.log_lines
local names = computed({ store.updates_dev_tools, tools.present }, tools.runnable)
local running = util.is(phase, "running")
-- Something to read on the first tab: packages, an install, or how one went.
local busy = phase:map(function(now)
    return now == "pending" or now == "running" or now == "failed" or now == "issues"
end)
local can_restart = computed({ service.restart_due, phase }, function(due, now)
    return due and (now == "done" or now == "idle")
end)

-- Keyed by the check's stamp and count: every install log line pushes `mantle.updates` again.
local latest = {}
local packages = mantle.updates:map(function(updates)
    latest = updates.packages or {}
    return string.format("%s:%d", updates.last_successful_check, #latest)
end, ""):map(function()
    local list = util.concat(latest)
    table.sort(list, function(left, right) return (left.name or "") < (right.name or "") end)
    return list
end)

-- ## The state in words: `{ title, detail, live }`.
local function tools_words(list)
    return #list > 0 and "and " .. model.plural(#list, "developer tool") or nil
end

local words = computed({ phase, look, mantle.updates, service.progress, names, service.run },
    function(now, seen, updates, progress, runnable, run)
        if now == "pending" then
            local count = #updates.packages
            return { model.plural(count, "update"), tools_words(runnable) or "", count .. " waiting" }
        elseif now == "running" then
            local at = progress.count
            local step = at ~= "" and (run.stage == "tools" and "Developer tool " or "Installing ") .. at
            return { "Updating now", step or "Getting ready", step or "Updating" }
        elseif updates.reboot_required and (now == "done" or now == "idle") then
            return { "Updated", "Restart to finish", "Restart to finish" }
        end
        local detail = now == "failed" and run.reason or now == "check_failed" and seen.warning or seen.detail
        return { seen.title, detail, seen.title }
    end, { "Updates", "", "" })

-- ## Buttons
local function shown_in(...)
    local phases = {}
    for _, name in ipairs({ ... }) do phases[name] = true end
    return phase:map(function(now) return phases[now] == true end)
end

local checking = mantle.updates:map(function(updates) return updates.checking end, false)

local buttons = row {
    spacing = theme.spacing.sm,
    children = {
        action_button(util.choose(checking, "Checking", "Check now"), function() mantle.updates:check() end, "settings-updates-check",
            { disabled = service.busy, visible = shown_in("pending", "idle", "done", "checking", "check_failed") }),
        action_button("Update everything", service.install, "settings-updates-install",
            { tone = "main", disabled = service.busy, visible = shown_in("pending") }),
        action_button("Try again", service.install, "settings-updates-retry",
            { tone = "main", disabled = service.busy, visible = shown_in("failed") }),
        action_button(service.run:map(function(run)
                return #(run.failures or {}) == 1 and "Try it again" or
                    "Try those again"
            end),
            service.retry_tools, "settings-updates-retry-tools",
            { tone = "main", disabled = service.busy, visible = shown_in("issues") }),
        -- The panel holds the countdown, which stops when it is closed.
        action_button("Restart", service.arm_restart, "settings-updates-restart",
            { tone = "main", visible = can_restart }),
    },
}

-- ## Waiting
local function package_row(package)
    local name = package.name or "?"
    local old, new = model.short_versions(package.old_version or "", package.new_version or "")
    local function version(text, ink, align)
        return cell(text, ink, theme.font.sm, { width = VERSION_WIDTH, align = align, align_v = "center" })
    end
    local label = { cell(name, theme.FG, theme.font.sm, { max_width = VERSION_WIDTH * 1.6, align_v = "center" }) }
    if model.needs_restart(name) then label[#label + 1] = chip("Restart", "warn") end
    if package.repository == "aur" then label[#label + 1] = chip("AUR") end
    return row {
        width = "fill",
        height = ROW_HEIGHT,
        align_v = "center",
        spacing = theme.spacing.sm,
        children = {
            row { width = "fill", spacing = theme.spacing.sm, align_v = "center", children = label },
            version(old, theme.DIM, "end"),
            cell("→", theme.DIM, theme.font.sm, { align_v = "center" }),
            version(new, theme.FG, "start"),
            cell(model.size(package.download_size), theme.DIM, theme.font.sm, { width = SIZE_WIDTH, align = "end", align_v = "center" }),
        },
    }
end

local function tool_row(tool)
    return row {
        width = "fill",
        height = ROW_HEIGHT,
        align_v = "center",
        spacing = theme.spacing.sm,
        children = {
            cell(tool.name, theme.FG, theme.font.sm, { width = "fill", align_v = "center" }),
            cell(tool.about, theme.DIM, theme.font.sm, { align_v = "center" }),
        },
    }
end

local list_content = geometry("settings_packages-content")
local package_list = fade(column {
    width = "fill",
    height = "fill",
    scroll = scroll("settings_packages"),
    animate = { scroll = theme.scroll_ease },
    children = { column {
        width = "fill",
        geometry = list_content,
        padding = { bottom = theme.spacing.xl },
        children = {
            list {
                width = "fill", items = packages, each = package_row,
                key = function(package) return package.name or "?" end,
            },
            parts.section("Developer tools", { visible = names:map(function(list) return #list > 0 end) }),
            list {
                width = "fill",
                items = names:map(function(list)
                    return util.map(list, function(name)
                        return util.find(dev_tools, function(tool) return tool.name == name end)
                    end)
                end),
                key = function(tool) return tool.name end,
                each = tool_row,
            },
        },
    } },
}, { name = "settings_packages", content = list_content:map(function(rect) return rect.height end) })
package_list.height = "fill"

local waiting = parts.view(column {
    id = "waiting",
    width = "fill",
    height = "fill",
    children = {
        parts.section("Packages", { first = true, trailing = packages:map(function(list)
            local size = 0
            for _, package in ipairs(list) do size = size + (package.download_size or 0) end
            return size > 0 and model.size(size) .. " to download" or ""
        end) }),
        package_list,
    },
})

-- ## A run
local LOG_SCROLL = scroll("settings_update_log")
log_lines:on_change(function(lines)
    if #lines > 0 then LOG_SCROLL:reveal(#lines) end
end)

local log = rect {
    width = "fill",
    height = "fill",
    margin = { bottom = theme.spacing.xl },
    padding = theme.spacing.md,
    radius = theme.radius.md,
    background = theme.WELL,
    children = { list {
        width = "fill",
        height = "fill",
        scroll = LOG_SCROLL,
        items = log_lines:map(function(lines)
            local key_of = util.unique_keys()
            return util.map(lines, function(text) return { id = key_of(text), text = text } end)
        end),
        key = function(entry) return entry.id end,
        each = function(entry)
            local bad = entry.text:lower():find("error:", 1, true) or entry.text:lower():find("[fail", 1, true)
            return cell(entry.text, bad and theme.RED or theme.DIM, theme.font.xs,
                { width = "fill", font = theme.mono_font })
        end,
    } },
}

-- What is being installed; the count is in the title's line.
local subject = computed({ look, mantle.updates }, function(seen, updates)
    local package = updates.install_current_package or ""
    return seen.hero.detail == "Installing " .. package and package or seen.hero.detail
end, "")

local run_view = parts.view(column {
    id = "run",
    width = "fill",
    height = "fill",
    children = {
        column {
            width = "fill",
            visible = running,
            children = {
                meter(service.progress:map(function(progress)
                    return progress.total > 0 and 100 * progress.done / progress.total or 0
                end), theme.ACCENT, theme.control.sm, {
                    indeterminate = service.progress:map(function(progress) return progress.count == "" end),
                    track = 2 * parts.CONTROL + theme.settings_gap,
                }),
                row { width = "fill", margin = { top = theme.spacing.sm }, align_v = "center", children = {
                    cell(subject, theme.DIM, theme.font.sm, { width = "fill" }),
                    cell("You can close this", theme.DIM, theme.font.xs, { align_v = "center" }),
                } },
            },
        },
        list {
            width = "fill",
            visible = util.is(phase, "issues"),
            items = service.run:map(function(current) return current.failures or {} end),
            key = function(failure) return failure.name end,
            each = function(failure)
                return callout(failure.name .. ": " .. failure.reason, { tone = "neutral", bottom = theme.spacing.xs })
            end,
        },
        parts.section("Output", { first = util.is(phase, "failed"), trailing = panel_action_icon(icons.copy, function()
            process.detach("wl-copy", { table.concat(log_lines:get(), "\n") })
        end, { slot = "settings-updates-copy" }) }),
        log,
    },
})

-- ## Sources
local function included(name, on, about, locked, flip, inline)
    local switch = toggle(on, function() if not locked:get() then flip() end end, "settings-source-" .. name)
    switch.opacity = util.choose(locked, theme.opacity.disabled, 1)
    return parts.line(PAGE, name, switch,
        {
            sub = about,
            tab = SOURCES,
            inline = inline,
            words = name == "AUR packages" and "paru, yay" or
                "developer tools"
        })
end

local function tool_line(tool)
    local on = store.updates_dev_tools:map(function(flags) return flags[tool.name] ~= false end)
    -- Read when a run starts, so only a run locks it.
    return included(tool.name, on, tool.about, running, function()
        store:set("updates_dev_tools", util.with(store.updates_dev_tools:get(), tool.name, not on:get()))
    end, tools.present:map(function(present) return present[tool.requires] == true end))
end
local tool_lines = {}
for _, tool in ipairs(dev_tools) do tool_lines[tool.name] = tool_line(tool) end

local sources = parts.view(column {
    id = "sources",
    width = "fill",
    children = {
        parts.section("Packages", { first = true }),
        parts.pair(
            parts.line(PAGE, "Official packages", cell("Always", theme.DIM, theme.font.sm),
                { sub = "Tested by Arch", tab = SOURCES, words = "pacman" }),
            -- A check asked for during another is dropped, so this waits for it too.
            included("AUR packages", store.updates_aur, mantle.updates:map(function(updates)
                return updates.aur_helper and "Made by the community, through " .. updates.aur_helper or
                    "No AUR helper found"
            end, ""), service.busy, function()
                local on = not store.updates_aur:get()
                store:set("updates_aur", on)
                mantle.updates:configure({ interval = service.CHECK_INTERVAL, aur = on })
                mantle.updates:check()
            end)),
        parts.section("Developer tools", { visible = tools.present:map(function(present) return next(present) ~= nil end) }),
        column { width = "fill", children = tools.present:map(function(present)
            local here = util.filter(dev_tools, function(tool) return present[tool.requires] == true end)
            return util.map(util.chunk(here, 2), function(two)
                return parts.pair(tool_lines[two[1].name], two[2] and tool_lines[two[2].name])
            end)
        end) },
    },
})

-- ## The page
-- With nothing waiting there is one tab's worth to show, so no tabs.
local first_tab = phase:map(function(now)
    return now == "pending" and "Waiting" or now == "running" and "Progress" or "Result"
end)
local tab = computed({ settings.tabs, busy, first_tab }, function(tabs, more, first)
    return more and tabs[PAGE] ~= SOURCES and first or SOURCES
end)

local tabs = segmented {
    slot = "settings-updates-tab",
    options = first_tab:map(function(first) return { first, SOURCES } end),
    value = tab,
    on_select = function(name) settings.tabs:set(util.with(settings.tabs:get(), PAGE, name)) end,
    width = theme.settings_sidebar_width * 0.72 // 1,
}

return {
    live = words:map(function(held) return held[3] end),
    node = parts.page(PAGE, {
        title = words:map(function(held) return held[1] end),
        detail = words:map(function(held) return held[2] end),
        action = buttons,
    }, {
        rect { width = "fill", visible = busy, margin = { bottom = theme.spacing.lg }, children = { tabs } },
        callout(computed({ look, phase }, function(seen, now) return now ~= "check_failed" and seen.warning or "" end),
            { tone = "neutral", bottom = theme.spacing.lg }),
        rect {
            width = "fill",
            height = "fill",
            children = computed({ tab, phase }, function(name, now)
                return { name == SOURCES and sources or now == "pending" and waiting or run_view }
            end),
        },
    }, { fill = true }),
}
