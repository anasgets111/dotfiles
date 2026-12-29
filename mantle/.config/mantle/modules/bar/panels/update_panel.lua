-- The update panel: one prebuilt view for each phase in `VIEWS`, switched through `children`; the rest share `idle`.
-- `lib/update_model.lua` words the state; `lib/updates.lua` runs it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local cell = require("components.cell")
local chip = require("components.chip")
local callout = require("components.callout")
local countdown = require("components.countdown")
local hero = require("components.hero")
local meter = require("components.meter")
local panel_header = require("components.panel_header")
local action_button = require("components.action_button")
local panel_action_icon = require("components.panel_action_icon")
local panel_row = require("components.panel_row")
local section_header = require("components.section_header")
local section_list = require("components.section_list")
local tooltip = require("components.tooltip")
local ui = require("lib.ui_state")
local disclosure = require("lib.disclosure")
local settings = require("lib.settings")
local service = require("lib.updates")
local model = require("lib.update_model")

local look, run, log_lines = service.look, service.run, service.log_lines
local subject = look:map(function(current) return current.hero end)
local LOG = "update_log"
local LOG_SCROLL = scroll(LOG)
local PACKAGE = "updates-package-"

local pacnew_open = disclosure.state("updates_pacnew_open", false)
local output_open = disclosure.state("updates_output_open", false)

local checking = mantle.updates:map(function(updates) return updates.checking end, false)
local restart_due = service.restart_due
local counting = service.restart_left:map(function(left) return left > 0 end)
local has_log = log_lines:map(function(lines) return #lines > 0 end)
local warning = look:map(function(current) return current.warning end)

local function check()
    mantle.updates:check()
end

-- Every install log line re-pushes `mantle.updates`; key by the check's stamp and count so the
-- scalar output suppresses downstream layout invalidation, and read the cached list from an upvalue
-- so the second `:map` does not subscribe directly to `mantle.updates`.
-- What a version column holds.
local ROOM = 8
local latest_packages = {}
local packages = mantle.updates:map(function(updates)
    latest_packages = updates.packages or {}
    return string.format("%s:%d", updates.last_successful_check, #latest_packages)
end, ""):map(function()
    local list = util.map(latest_packages, function(package)
        local name = package.name or "?"
        local old, new = model.short_versions(package.old_version or "", package.new_version or "", ROOM)
        return { key = name, package = package, old = old, new = new }
    end)
    table.sort(list, function(left, right) return left.key < right.key end)
    return list
end)
local has_packages = packages:map(function(list) return #list > 0 end)

-- ## Packages
-- The row under the pointer whose name or versions its columns cut, whole in a tooltip.
local cut_package = state("updates_cut_package", "")
local last_cut = util.hold(cut_package)

local function package_line(item)
    local package = item.package
    local restart, aur = model.needs_restart(item.key), package.repository == "aur"
    local tagged = restart or aur
    local cut = #item.key > (tagged and 14 or 22) or model.wide(item.old) > ROOM or model.wide(item.new) > ROOM or
        item.old:find("^…")
    local function version(text, color)
        return cell(text, color, theme.font.sm, { width = theme.update_version_width, align = "end", align_v = "center" })
    end
    return row {
        width = "fill",
        height = theme.control.md,
        spacing = theme.spacing.sm,
        hover = hover(PACKAGE .. item.key),
        on_hover = cut and util.track_hover(cut_package, item.key) or nil,
        children = {
            -- The tag follows a short name; a long one gives way to it.
            row {
                width = "fill",
                align_v = "center",
                spacing = theme.spacing.sm,
                children = {
                    cell(item.key, theme.FG, theme.font.sm, {
                        max_width = math.floor(theme.panel_width * (tagged and 0.3 or 0.45)), align_v = "center",
                    }),
                    -- AUR packages build without a PKGBUILD review.
                    tagged and chip(restart and "Restart" or "AUR", restart and "warn" or "dim") or nil,
                },
            },
            version(item.old, theme.DIM),
            cell("→", theme.DIM, theme.font.sm, { align_v = "center" }),
            version(item.new, theme.FG),
        },
    }
end

local package_tooltip = tooltip {
    slot = "updates-package",
    in_panel = true,
    anchor_rect = last_cut:map(function(name) return hover_rect(PACKAGE .. name):get() end),
    hovered = computed({ cut_package, ui.panel_showing(service.KIND) }, function(text, showing)
        return showing and text ~= ""
    end),
    text = last_cut,
    detail = computed({ last_cut, packages }, function(name, list)
        local item = util.find(list, function(entry) return entry.key == name end)
        return item and (item.package.old_version or "") .. " → " .. (item.package.new_version or "") or ""
    end),
}

local package_list = column {
    width = "fill",
    visible = has_packages,
    children = {
        section_header("Packages", {
            top = theme.spacing.xl,
            trailing = look:map(function(current) return current.download end),
        }),
        section_list(packages, "update_packages", package_line, {
            row_height = theme.control.md,
            -- The capability keeps packages through a refresh, so this height holds until results arrive.
            max_height = packages:map(function(list)
                return util.fit_height(list, theme.control.md * 6 + theme.list_peek, 0,
                    function() return theme.control.md end, theme.list_peek)
            end),
        }),
    },
}

-- ## Output
-- Failures stand out in two hundred lines of pacman output.
local function log_colour(line)
    local lowered = line:lower()
    -- Prefixes, not words: package names such as libgpg-error fill the transaction summary.
    return (lowered:find("error:", 1, true) or lowered:find("failed", 1, true) or lowered:find("[fail", 1, true))
        and theme.RED or lowered:find("warning:", 1, true) and theme.PEACH
        or (line:find("^▶") or line:find("^%[ OK %]") or line:find("^::")) and theme.FG or theme.DIM
end

local log_entries = log_lines:map(function(lines)
    local key_of = util.unique_keys()
    return util.map(lines, function(line) return { id = key_of(line), text = line } end)
end)

-- ponytail: the log follows its newest line even after a scroll back. The offset trails `reveal` by a
-- layout pass, so user scrolls are undetectable; needs an engine "wheel moved this viewport" signal.
log_lines:on_change(function(lines)
    if #lines > 0 then
        LOG_SCROLL:reveal(#lines)
    end
end)

-- An icon at the panel's edge: its blank side hangs past it.
local function at_edge(icon)
    icon.margin = { right = -(theme.control.sm - theme.icon.md) // 2 }
    return icon
end

local function copy_log(slot)
    return panel_action_icon(icons.copy, function()
        process.detach("wl-copy", { table.concat(log_lines:get(), "\n") })
    end, { slot = slot, visible = has_log })
end

-- The newest line at the bottom.
---@param height? integer Default: its lines, up to `theme.update_log_height`.
local function log_well(height)
    return rect {
        width = "fill",
        height = height,
        padding = theme.spacing.md,
        radius = theme.radius.md,
        background = theme.WELL,
        children = {
            cell("No output yet", theme.DIM, theme.font.sm, {
                align = "center", align_v = "center", visible = util.choose(has_log, false, true),
            }),
            -- Whatever has scrolled off the top fades out there.
            rect {
                width = "fill",
                height = height and "fill",
                visible = has_log,
                mask = LOG_SCROLL:map(function(offset)
                    return {
                        gradient = "linear",
                        stops = { { 0, theme.with_opacity("#000000", offset > 0 and 0.3 or 1) }, { 0.15, "#000000" }, { 1, "#000000" } },
                    }
                end),
                children = { list {
                    width = "fill",
                    max_height = theme.update_log_height - 2 * theme.spacing.md,
                    align_v = "end",
                    scroll = LOG_SCROLL,
                    items = log_entries,
                    key = function(entry) return entry.id end,
                    each = function(entry)
                        return cell(entry.text, log_colour(entry.text), theme.font.xs, {
                            width = "fill",
                            wrap = "word",
                            max_lines = 3,
                            font = theme.mono_font,
                            line_height = theme.update_log_line / theme.font.xs,
                        })
                    end,
                } },
            },
        },
    }
end

local function output(slot, height)
    local label = section_header("Output", { top = theme.spacing.xl, trailing = at_edge(copy_log(slot)) })
    -- The copy button comes with the first line; its room is there before.
    label.min_height = theme.control.sm + theme.spacing.xs
    return column { width = "fill", children = { label, log_well(height) } }
end

-- ## Shared by the views
local function header(trailing)
    return panel_header { title = "Updates", bottom = theme.spacing.lg, trailing = trailing }
end

-- A big number while there is one to give, a big name otherwise.
local numbered = subject:map(function(now) return now.number ~= nil end)
local function lead(opts)
    local function build(number)
        return hero {
            number = number and subject:map(function(now) return now.number or "" end),
            title = subject:map(function(now) return now.title end),
            detail = subject:map(function(now) return now.detail end),
            detail_lines = opts and opts.lines,
            bottom = opts and opts.bottom,
        }
    end
    local with, without = build(true), build(nil)
    return column {
        width = "fill",
        children = numbered:map(function(number) return { number and with or without } end),
    }
end

local function big(label, on_activate, slot, opts)
    opts = opts or {}
    opts.width, opts.height, opts.tone = "fill", theme.control.lg, opts.tone or "main"
    return action_button(label, on_activate, slot, opts)
end

-- ## What an update leaves to do
-- The button that asks, or the seconds left in its place.
local function restart_block()
    local waiting = { countdown {
        slot = "updates-restart",
        icon = icons.restart,
        label = "Restarting in",
        seconds = service.restart_left:map(function(left) return math.max(1, left) end),
        total = service.RESTART_SECONDS,
        on_now = service.restart_now,
        on_cancel = service.cancel_restart,
    } }
    local function ask(tone, name)
        return { big("Restart to finish", service.arm_restart, "updates-restart-" .. name, { tone = tone }) }
    end
    -- Updates that wait come first.
    local first, second = ask("main", "first"), ask("plain", "second")
    return column {
        width = "fill",
        margin = has_packages:map(function(more) return { bottom = more and 0 or theme.spacing.md } end),
        visible = restart_due,
        children = computed({ counting, has_packages }, function(on, more)
            return on and waiting or more and second or first
        end),
    }
end

local function merge()
    process.detach("xdg-terminal-exec", { "sh", "-c", "pacdiff --sudo; mantle call updates.scan_pacnew" })
    ui.close_panel()
end

local function pacnew_row(slot)
    return panel_row {
        icon = icons.command,
        title = service.pacnew:map(function(files) return model.plural(#files, "config file") .. " to merge" end),
        subtitle = "Pacman left new copies beside yours",
        visible = service.pacnew:map(function(files) return #files > 0 end),
        slot = slot,
        trailing = action_button("Merge", merge, slot .. "-merge"),
        expanded = pacnew_open,
        details = list {
            width = "fill",
            -- Under the name above them.
            padding = { left = theme.icon.lg + theme.spacing.xs + theme.spacing.sm },
            items = service.pacnew,
            key = function(path) return path end,
            each = function(path)
                return panel_row { title = path:match("[^/]+$"), subtitle = path:match("^(.*)/") or "/" }
            end,
        },
    }
end

local function settings_link(slot)
    return panel_row {
        icon = icons.settings,
        title = "Update settings",
        top = theme.spacing.md,
        slot = slot,
        chevron = true,
        on_activate = function() settings.open("updates", nil, "Sources") end,
    }
end

-- Updates that came in, or are still waiting, when a run ends badly.
local function pending_row(slot, action)
    return panel_row {
        icon = icons.updates,
        title = packages:map(function(list) return model.plural(#list, "update") .. " waiting" end),
        visible = has_packages,
        trailing = action and action_button("Update", service.install, slot, { disabled = service.busy }),
    }
end

-- ## Views
local function view(name, children)
    return column { id = "updates-" .. name, width = "fill", children = children }
end

-- "Update everything" takes the developer tools too, which are never checked: their own button is for when nothing else waits.
local tools_row = panel_row {
    icon = icons.command,
    title = "Developer tools",
    visible = service.runnable:map(function(names) return #names > 0 end),
    value = computed({ service.runnable, has_packages }, function(names, pending)
        if pending then return tostring(#names) end
        return ""
    end),
    trailing = action_button(service.runnable:map(function(names) return "Update " .. #names end),
        function() service.update_tools() end, "updates-tools-only",
        { visible = util.choose(has_packages, false, true), disabled = service.busy }),
}

local idle = view("idle", {
    header({ at_edge(panel_action_icon(icons.refresh, check, {
        slot = "updates-refresh", spinning = checking, disabled = service.busy,
    })) }),
    lead(),
    callout(warning, { tone = "neutral", bottom = theme.spacing.md }),
    -- A check drops the one an update asks for at its end, so the button waits for it.
    big(util.choose(checking, "Checking", "Update everything"), service.install, "updates-install",
        { visible = has_packages, disabled = service.busy }),
    column {
        width = "fill",
        margin = { bottom = theme.spacing.md },
        visible = util.is(service.phase, "check_failed"),
        children = { big("Try again", check, "updates-check-again", { disabled = service.busy }) },
    },
    column { width = "fill", height = theme.spacing.md, visible = computed({ restart_due, has_packages },
        function(due, pending) return due and pending end) },
    restart_block(),
    package_list,
    pacnew_row("updates-pacnew-idle"),
    tools_row,
    settings_link("updates-settings-idle"),
})

local running = view("running", {
    header({ cell("You can close this", theme.DIM, theme.font.xs) }),
    lead({ bottom = theme.spacing.md }),
    meter(service.progress:map(function(progress)
        return progress.total > 0 and 100 * progress.done / progress.total or 0
    end), theme.ACCENT, theme.control.sm, {
        radius = theme.radius.sm,
        indeterminate = service.progress:map(function(progress) return progress.count == "" end),
    }),
    -- One height from the first line to the last.
    output("updates-copy-running", theme.update_log_height),
})

local function answers(label, on_activate, slot)
    return row {
        width = "fill",
        spacing = theme.spacing.sm,
        margin = { bottom = theme.spacing.md },
        children = {
            big("Dismiss", service.dismiss, slot .. "-dismiss", { tone = "plain" }),
            big(label, on_activate, slot, { disabled = service.busy }),
        },
    }
end

-- A finished run's three views keep one `id`: a run separates any two of them.
local failed = view("result", {
    header(),
    lead({ lines = 3 }),
    answers("Try again", service.install, "updates-retry"),
    restart_block(),
    pending_row(),
    pacnew_row("updates-pacnew-failed"),
    output("updates-copy-failed"),
})

local issues = view("result", {
    header(),
    lead({ lines = 2 }),
    answers(run:map(function(current) return "Retry " .. model.plural(#(current.failures or {}), "tool") end),
        service.retry_tools, "updates-retry-tools"),
    restart_block(),
    list {
        width = "fill",
        items = run:map(function(current) return current.failures or {} end),
        key = function(failure) return failure.name end,
        each = function(failure)
            return panel_row { icon = icons.update_err, title = failure.name, subtitle = failure.reason }
        end,
    },
    pending_row("updates-install-pending", true),
    pacnew_row("updates-pacnew-issues"),
    output("updates-copy-issues"),
})

local done = view("result", {
    header(),
    lead(),
    restart_block(),
    pacnew_row("updates-pacnew-done"),
    -- A clean run's output is history, so it is folded.
    panel_row {
        icon = icons.log,
        title = "Output",
        visible = has_log,
        trailing = copy_log("updates-copy-done"),
        slot = "updates-output",
        expanded = output_open,
        details = log_well(),
    },
    settings_link("updates-settings-done"),
})

local VIEWS = { idle = idle, running = running, failed = failed, issues = issues, done = done }
local shown = service.phase:map(function(phase) return VIEWS[phase] and phase or "idle" end)

return {
    kind = service.KIND,
    spacing = 0,
    tooltips = { package_tooltip },
    -- Escape reaches the panel only with the keyboard, and takes back the restart first.
    keyboard = util.choose(counting, "exclusive", "none"),
    on_escape = function()
        local on = counting:get()
        service.cancel_restart()
        return on
    end,
    body = shown:map(function(name) return { VIEWS[name] } end),
}
