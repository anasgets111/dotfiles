-- The update panel: one prebuilt view per `service.view`, switched through `children`.
-- `lib/update_model.lua` words the state; `lib/updates.lua` runs it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local checkbox = require("components.checkbox")
local callout = require("components.callout")
local meter = require("components.meter")
local panel_card = require("components.panel_card")
local panel_empty_state = require("components.panel_empty_state")
local panel_header = require("components.panel_header")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local panel_row = require("components.panel_row")
local section_header = require("components.section_header")
local store = require("lib.store")
local ui = require("lib.ui_state")
local disclosure = require("lib.disclosure")
local service = require("lib.updates")
local tools = require("lib.dev_tools")
local model = require("lib.update_model")
local dev_tools = require("config.dev_tools")

local look, run, log_lines = service.look, service.run, service.log_lines
local LOG_SCROLL = scroll("update_log")
-- Disclosed rows start under their parent's title.
local INDENT = { left = theme.icon.md + theme.spacing.sm }

local settings_open = disclosure.state("updates_settings_expanded", false)
local pacnew_open = disclosure.state("updates_pacnew_open", false)
local output_open = disclosure.state("updates_output_open", false)

local checking = mantle.updates:map(function(updates) return updates.checking end, false)
local installing = service.phase:map(function(phase) return phase == "running" end)
local reboot = mantle.updates:map(function(updates) return updates.reboot_required end, false)
local has_pacnew = service.pacnew:map(function(files) return #files > 0 end)
local has_log = log_lines:map(function(lines) return #lines > 0 end)
local log_entries = log_lines:map(function(lines)
    local out, seen = {}, {}
    for index, line in ipairs(lines) do
        local count = (seen[line] or 0) + 1
        seen[line] = count
        out[index] = { id = count == 1 and line or (line .. "#" .. tostring(count)), text = line }
    end
    return out
end)
local warning = look:map(function(current) return current.warning end)
local tools_runnable = computed({ store.updates_dev_tools, tools.present }, tools.runnable)

local function check()
    mantle.updates:check()
end

-- Packages whose new version only runs after a reboot; tagged in the list.
local REBOOT = { systemd = true, glibc = true, ["amd-ucode"] = true, ["intel-ucode"] = true }

local function needs_reboot(name)
    if name:find("%-headers$") or name:find("%-docs$") then
        return false
    end
    return REBOOT[name] == true or name:find("^linux") ~= nil or name:find("^nvidia") ~= nil
end

-- Every install log line re-pushes `mantle.updates`; key by the check's stamp and count so the
-- scalar output suppresses downstream layout invalidation, and read the cached list from an upvalue
-- so the second `:map` does not subscribe directly to `mantle.updates`.
local latest_packages = {}
local sorted_packages = mantle.updates:map(function(updates)
    latest_packages = updates.packages or {}
    return string.format("%s:%d", updates.last_successful_check, #latest_packages)
end, ""):map(function()
    local list = util.concat(latest_packages)
    table.sort(list, function(left, right) return (left.name or "") < (right.name or "") end)
    return list
end)
local has_packages = sorted_packages:map(function(list) return #list > 0 end)

-- A word beside a package name: what the list's tint alone could not say.
local function tag(label, color)
    return rect {
        align_v = "center",
        radius = theme.radius.sm,
        border_width = theme.border_width,
        border_color = theme.with_opacity(color, theme.opacity.medium),
        padding = { left = theme.spacing.xs, right = theme.spacing.xs },
        children = { cell(label, color, theme.font.xs) },
    }
end

-- Versions keep fixed columns, so a hundred rows scan; they wrap after their separators to a
-- second line rather than hide their tail.
local function package_line(package)
    local function version(text, color, align)
        return cell((text:gsub("[.+:-]", "%0\u{200B}")), color, theme.font.xs,
            { width = theme.update_version_width, align = align, align_v = "center", wrap = "word", max_lines = 2 })
    end
    local name = package.name or "?"
    local children = { cell(name, theme.FG, theme.font.sm, { width = "fill", align_v = "center", elide = "end" }) }
    if needs_reboot(name) then
        children[#children + 1] = tag("restart", theme.PEACH)
    end
    -- AUR packages build without a PKGBUILD review.
    if package.repository == "aur" then
        children[#children + 1] = tag("aur", theme.DIM)
    end
    children[#children + 1] = version(package.old_version or "", theme.DIM, "end")
    children[#children + 1] = cell("→", theme.DIM, theme.font.xs, { align_v = "center" })
    children[#children + 1] = version(package.new_version or "", theme.ACCENT, "start")
    return row {
        width = "fill",
        min_height = theme.control.sm,
        align_v = "center",
        spacing = theme.spacing.sm,
        children = children,
    }
end

local package_card = panel_card({
    list {
        width = "fill",
        -- The capability keeps packages through a refresh, so this height holds until results arrive.
        height = sorted_packages:map(function(list)
            return util.fit_height(list, theme.update_list_height, theme.spacing.xs,
                function() return theme.control.sm end)
        end),
        scroll = disclosure.scroll("update_packages"),
        animate = { scroll = theme.scroll_ease },
        spacing = theme.spacing.xs,
        items = sorted_packages,
        each = package_line,
        key = function(package) return package.name or "?" end,
    },
}, { width = "fill", visible = has_packages })

-- Failures stand out in two hundred lines of pacman output.
local function log_colour(line)
    local lowered = line:lower()
    -- Prefixes, not words: package names such as libgpg-error fill the transaction summary.
    return (lowered:find("error:", 1, true) or lowered:find("failed", 1, true) or lowered:find("[fail", 1, true))
        and theme.RED or lowered:find("warning:", 1, true) and theme.PEACH
        or (line:find("^▶") or line:find("^%[ OK %]") or line:find("^::")) and theme.FG or theme.DIM
end

-- ponytail: the log follows its newest line even after a scroll back. The offset trails `reveal` by a
-- layout pass, so user scrolls are undetectable; needs an engine "wheel moved this viewport" signal.
log_lines:on_change(function(lines)
    if #lines > 0 then
        LOG_SCROLL:reveal(#lines)
    end
end)

local function copy_log(slot)
    return panel_action_icon(icons.copy, function()
        process.detach("wl-copy", { table.concat(log_lines:get(), "\n") })
    end, { slot = slot, visible = has_log })
end

-- `height` fixes the running view's box; a result's grows with its lines up to the same height.
local function log_card(height)
    return panel_card({
        list {
            width = "fill",
            height = height and "fill",
            max_height = height == nil and theme.update_log_height or nil,
            visible = has_log,
            scroll = LOG_SCROLL,
            items = log_entries,
            key = function(entry) return entry.id end,
            spacing = theme.spacing.xs,
            each = function(entry)
                return cell(entry.text, log_colour(entry.text), theme.font.xs, {
                    width = "fill", wrap = "word", max_lines = 3, font = theme.mono_font,
                })
            end,
        },
        panel_empty_state("No output yet", log_lines:map(function(lines) return #lines == 0 end)),
    }, { width = "fill", height = height })
end

local function output(height)
    local label = section_header("Output")
    label.width = "fill"
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        visible = height ~= nil or has_log,
        children = {
            row { width = "fill", align_v = "center", children = { label, copy_log("updates-copy-log") } },
            log_card(height),
        },
    }
end

-- The whole row toggles inclusion; the checkbox is its readback. Locked while `locked` holds.
local function include_row(on, locked, opts)
    local toggle = opts.on_activate
    opts.height = theme.control.md
    opts.opacity = util.choose(locked, theme.opacity.disabled, 1)
    opts.on_activate = function()
        if not locked:get() then
            toggle()
        end
    end
    opts.trailing = checkbox(on)
    return panel_row(opts)
end

local function settings_row()
    local rows = {
        -- Its re-check is dropped while one runs, so it waits for the check too.
        include_row(store.updates_aur, service.busy, {
            title = "AUR packages",
            subtitle = mantle.updates:map(function(updates)
                return updates.aur_helper and ("Through " .. updates.aur_helper) or "No AUR helper found"
            end, ""),
            on_activate = function()
                local on = not store.updates_aur:get()
                store:set("updates_aur", on)
                mantle.updates:configure({ interval = service.CHECK_INTERVAL, aur = on })
                check()
            end,
        }),
    }
    for _, tool in ipairs(dev_tools) do
        local included = store.updates_dev_tools:map(function(ticked) return ticked[tool.name] ~= false end)
        -- A tool's inclusion is read when a run starts, so only a run locks it.
        rows[#rows + 1] = include_row(included, installing, {
            title = tool.name,
            visible = tools.present:map(function(present) return present[tool.requires] == true end),
            on_activate = function()
                store:set("updates_dev_tools", util.with(store.updates_dev_tools:get(), tool.name, not included:get()))
            end,
        })
    end
    return panel_row {
        icon = icons.settings,
        title = "Include in updates",
        subtitle = computed({ store.updates_aur, tools_runnable }, function(aur, names)
            return (aur and "AUR and " or "Repositories and ") .. model.plural(#names, "developer tool")
        end),
        expanded = settings_open,
        details = column { width = "fill", padding = INDENT, children = rows },
    }
end

local function pacnew_row()
    return panel_row {
        icon = icons.warning,
        icon_color = theme.PEACH,
        title = service.pacnew:map(function(files) return model.plural(#files, "config file") .. " to merge" end),
        subtitle = "Pacman left new or saved copies beside your configs",
        visible = has_pacnew,
        expanded = pacnew_open,
        details = list {
            width = "fill",
            padding = INDENT,
            items = service.pacnew,
            key = function(path) return path end,
            each = function(path)
                return panel_row { title = path:match("[^/]+$"), subtitle = path:match("^(.*)/") or "/" }
            end,
        },
    }
end

-- A failure's line is its reason; a finished run's body states its detail, so its line is the title.
local function header(trailing, result)
    return panel_header {
        title = "Updates",
        icon = look:map(function(current) return current.icon end),
        accent = look:map(function(current) return current.color end),
        subtitle = computed({ look, service.phase }, function(current, phase)
            if result and phase == "failed" then
                return current.detail
            end
            return (current.detail == "" or result and phase == "done") and current.title
                or (current.title .. " · " .. current.detail)
        end),
        trailing = trailing,
    }
end

local function primary(label, on_activate, slot, opts)
    opts.width = "fill"
    return action_button(label, on_activate, slot, opts)
end

local function quiet(label, on_activate, slot, glyph, opts)
    opts = opts or {}
    opts.tone, opts.glyph, opts.width = "quiet", glyph, "fill"
    return action_button(label, on_activate, slot, opts)
end

-- Merge configs and Restart… when they apply, then `extra` while `extra_shown`; Restart… asks first.
local function followups(extra, extra_shown)
    local merge = quiet("Merge configs", function()
        process.detach("xdg-terminal-exec", { "sh", "-c", "pacdiff --sudo; mantle call updates.scan_pacnew" })
        ui.close_panel()
    end, "updates-merge", icons.command)
    local restart = primary("Restart…", function() service.restart_asked:set(true) end, "updates-restart",
        { glyph = icons.restart })
    local confirm = {
        quiet("Cancel", function() service.restart_asked:set(false) end, "updates-restart-cancel"),
        primary("Restart now", function() process.detach("systemctl", { "reboot" }) end, "updates-restart-confirm",
            { tone = "danger", glyph = icons.restart }),
    }
    local nodes = computed(
        { has_pacnew, reboot, service.restart_asked, extra_shown or false },
        function(files, restart_on, asked, more)
            if restart_on and asked then
                return confirm
            end
            local list = {}
            if files then list[#list + 1] = merge end
            if restart_on then list[#list + 1] = restart end
            if more then list[#list + 1] = extra end
            return list
        end)
    local shown = nodes:map(function(list) return #list > 0 end)
    return row { width = "fill", spacing = theme.spacing.sm, visible = shown, children = nodes }, shown
end

local function view(name, children)
    return column { id = "updates-" .. name, width = "fill", spacing = theme.spacing.md, children = children }
end

-- Idle and pending: Check now until there are packages, then Update all with a refresh beside the title.
local idle = view("idle", {
    header({ panel_action_icon(icons.refresh, check, {
        slot = "updates-refresh", spinning = checking, disabled = service.busy, visible = has_packages,
    }) }),
    -- A check drops Update all's re-check, so the button waits for it.
    primary(computed({ checking, has_packages }, function(on, pending)
        return on and "Checking…" or pending and "Update all" or "Check now"
    end), function()
        if has_packages:get() then service.install() else check() end
    end, "updates-install", {
        glyph = has_packages:map(function(pending) return pending and icons.download or icons.refresh end),
        spinning = checking,
        disabled = service.busy,
    }),
    callout(icons.warning, warning, { tone = "neutral" }),
    package_card,
    pacnew_row(),
    settings_row(),
    (followups(quiet(tools_runnable:map(function(names) return "Update " .. model.plural(#names, "developer tool") end),
        function() service.update_tools(tools_runnable:get()) end, "updates-tools-only", icons.download,
        { disabled = service.busy }), computed({ tools_runnable, has_packages }, function(names, pending)
        return #names > 0 and not pending
    end))),
})

local running = view("running", {
    header(),
    panel_card({
        meter(service.progress, function(progress)
            return progress.total > 0 and 100 * progress.done / progress.total or 0
        end, theme.ACCENT, nil, {
            indeterminate = service.progress:map(function(progress) return progress.count == "" end),
        }),
    }, { width = "fill" }),
    output(theme.update_log_height),
})

local outcome = run:map(model.outcome)
local done_actions, done_shown = followups()
local ACTIONS = {
    failed = primary("Retry update", service.install, "updates-retry", { glyph = icons.refresh, disabled = service.busy }),
    issues = row { width = "fill", spacing = theme.spacing.sm, children = {
        primary(run:map(function(current) return "Retry " .. model.plural(#(current.failures or {}), "tool") end),
            service.retry_tools, "updates-retry-tools", { glyph = icons.refresh, disabled = service.busy }),
        primary("Update all", service.install, "updates-install-pending",
            { glyph = icons.download, disabled = service.busy, visible = has_packages }),
    } },
    done = done_actions,
}
-- A clean run's output is history; a failed one's holds the reason.
local OUTPUTS = {
    failed = output(),
    done = panel_row {
        icon = icons.command,
        title = "Output",
        visible = has_log,
        trailing = copy_log("updates-copy-folded"),
        expanded = output_open,
        details = log_card(),
    },
}
OUTPUTS.issues = OUTPUTS.failed
local summary = run:map(function(current) return model.summary(current) or "" end)

local result = view("result", {
    header(nil, true),
    column {
        width = "fill",
        -- Merge configs and Restart… are a clean run's only actions, and either may not apply.
        visible = computed({ outcome, done_shown }, function(name, any) return name ~= "done" or any end),
        children = outcome:map(function(name) return { ACTIONS[name] } end),
    },
    list {
        width = "fill",
        visible = run:map(function(current) return #(current.failures or {}) > 0 end),
        items = run:map(function(current) return current.failures or {} end),
        key = function(failure) return failure.name end,
        each = function(failure)
            return panel_row { icon = icons.warning, icon_color = theme.PEACH, title = failure.name, subtitle = failure.reason }
        end,
    },
    panel_row {
        icon = icons.check,
        icon_color = theme.GREEN,
        title = summary,
        subtitle = run:map(function(current) return current.finished_at and ("Took " .. model.took(current)) or "" end),
        visible = summary:map(function(text) return text ~= "" end),
    },
    panel_row {
        icon = icons.updates,
        icon_color = theme.ACCENT,
        title = mantle.updates:map(function(updates) return model.plural(#updates.packages, "update") .. " available" end, ""),
        visible = has_packages,
    },
    pacnew_row(),
    column { width = "fill", children = outcome:map(function(name) return { OUTPUTS[name] } end) },
    row {
        width = "fill",
        align_h = "end",
        -- The restart confirmation is its own conclusion.
        visible = computed({ outcome, reboot, service.restart_asked }, function(name, restart_on, asked)
            return not (name == "done" and restart_on and asked)
        end),
        children = {
            action_button(outcome:map(function(name) return name == "done" and "Done" or "Dismiss" end), function()
                if outcome:get() == "done" then ui.close_panel() else service.dismiss() end
            end, "updates-conclude", { tone = "quiet" }),
        },
    },
})

local VIEWS = { idle = idle, running = running, result = result }

return {
    kind = service.KIND,
    width = theme.update_panel_width,
    body = service.view:map(function(name) return { VIEWS[name] } end),
}
