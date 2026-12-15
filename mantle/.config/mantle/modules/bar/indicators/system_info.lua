-- The clock panel's system section. Its subtitle is the verdict; collapsed, four tiles glance at it;
-- expanded, activity draws the last minute as lines and capacity draws how full things are as bars.
-- It lives under `indicators/` but only `modules/bar/panels/notification_history.lua` uses it.
local theme = require("config.theme")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local icons = require("config.icons")
local notification_state = require("lib.notification_state")
local cell = require("components.cell")
local meter = require("components.meter")
local panel_row = require("components.panel_row")
local reveal = require("components.reveal")
local section_header = require("components.section_header")

local expanded = notification_state.system.expanded

-- Quiet until it matters: peach, then red as a reading climbs.
local function load_tint(percent)
    return percent >= 90 and theme.RED or percent >= 75 and theme.PEACH or nil
end

local function heat_tint(celsius)
    return celsius >= 90 and theme.RED or celsius >= 80 and theme.PEACH or nil
end

local function peak(list)
    return math.max(0, table.unpack(list or {}))
end

local function gpu_of(sysinfo, field)
    return sysinfo and sysinfo.gpu and sysinfo.gpu[field]
end

local function rate(bytes)
    return util.bytes(bytes or 0) .. "/s"
end

-- A scale's ceiling, whole numbers without their ".0".
local function ceiling(bytes)
    return (rate(bytes):gsub("%.0 ", " "))
end

-- ## History
-- The last minute of every activity reading, oldest first, keyed `cpu`, `temp`, `gpu`, `rx`, `tx`,
-- `read:<disk>` and `write:<disk>`. The pollers run only while the panel shows, so it starts empty on
-- every open and the lines grow in from the right.
local SAMPLES = 60
local history = state("sysinfo_history", {})

local function sample()
    local sysinfo = mantle.sysinfo:get()
    if not sysinfo then return end
    local was, now = history:get(), {}
    local function add(key, value)
        local list = was[key] or {}
        local kept = { table.unpack(list, math.max(1, #list - SAMPLES + 2)) }
        kept[#kept + 1] = value or 0
        now[key] = kept
    end
    add("cpu", sysinfo.cpu_percent)
    add("temp", peak(sysinfo.temp_cores))
    add("gpu", gpu_of(sysinfo, "util_percent"))
    add("rx", sysinfo.net_rx_bytes_sec)
    add("tx", sysinfo.net_tx_bytes_sec)
    for _, disk in ipairs(sysinfo.disks or {}) do
        add("read:" .. disk.name, disk.read_bytes_sec)
        add("write:" .. disk.name, disk.write_bytes_sec)
    end
    history:set(now)
end

-- This is the only module reading `sysinfo`, so its pollers run only while the notifications panel shows.
local sampler
local function sync_polling(on)
    local function every(seconds) return on and seconds or 0 end
    mantle.sysinfo:configure({
        cpu_interval = every(1),
        temp_interval = every(1),
        gpu_interval = every(1),
        io_interval = every(1),
        net_interval = every(1),
        ram_interval = every(5),
        disk_interval = every(30),
    })
    if sampler then sampler:cancel() end
    sampler = on and interval(1000, sample) or nil
end
local notifications_showing = ui_state.panel_showing("notifications")
notifications_showing:on_change(function(on)
    history:set({})
    sync_polling(on)
end)
sync_polling(notifications_showing:get())

local boot = state("sysinfo_boot", { started = 0 })
if boot:get().started == 0 then
    file.read("/proc/uptime", function(text)
        local seconds = text and tonumber(text:match("^([%d.]+)"))
        if seconds then boot:set(util.with(boot:get(), "started", os.time() - math.floor(seconds))) end
    end)
end
if not boot:get().duration then
    process.capture("systemd-analyze", { "time" }, function(text)
        local total = text and text:match("=%s*(.-)%s*\n")
        local seconds = total and tonumber(total:match("^([%d.]+)s$"))
        if total then
            boot:set(util.with(boot:get(), "duration", seconds and string.format("%.1f s", seconds) or total))
        end
    end)
end

-- ## Memory and disks
-- `ram_percent` alone cannot split cache from what apps hold, so the detail reads `/proc/meminfo`
-- while it shows, on each memory or swap change.
local memory = state("sysinfo_memory", { total = 0, available = 0, free = 0, swap_total = 0, swap_free = 0 })
local function read_memory(key)
    if not key then return end
    file.read("/proc/meminfo", function(text)
        if not text then return end
        local function bytes(field) return (tonumber(text:match(field .. ":%s+(%d+)")) or 0) * 1024 end
        memory:set({
            total = bytes("MemTotal"),
            available = bytes("MemAvailable"),
            free = bytes("MemFree"),
            swap_total = bytes("SwapTotal"),
            swap_free = bytes("SwapFree"),
        })
    end)
end
local memory_key = computed({ expanded, notifications_showing, mantle.sysinfo }, function(open, showing, sysinfo)
    return open and showing and sysinfo and string.format("%d:%d", sysinfo.ram_percent, sysinfo.swap_percent) or false
end, false)
memory_key:on_change(read_memory)
read_memory(memory_key:get())

-- ponytail: `gpu.mem_total` should be `nil` for a GPU that shares system memory, but nvtop reports
-- Iris Xe's as all of RAM. Anything near `MemTotal` counts as shared until the engine says so.
local shared_gpu = computed({ mantle.sysinfo, memory }, function(sysinfo, m)
    local total = gpu_of(sysinfo, "mem_total")
    return gpu_of(sysinfo, "name") ~= nil and (total == nil or m.total > 0 and total >= m.total * 0.9)
end, false)

-- A btrfs root and its `/home` report the same filesystem, so equal partitions on one device merge.
local function volumes(disk)
    local out, seen = {}, {}
    for _, partition in ipairs(disk.partitions) do
        local key = string.format("%d:%d", partition.used_bytes, partition.total_bytes)
        local mount = partition.mount_point
        if seen[key] then
            seen[key].mounts[#seen[key].mounts + 1] = mount
            seen[key].label = seen[key].label or partition.label
            table.sort(seen[key].mounts)
        else
            seen[key] = {
                mounts = { mount },
                label = partition.label,
                percent = partition.percent,
                used = partition.used_bytes,
                total = partition.total_bytes
            }
            out[#out + 1] = seen[key]
        end
    end
    return out
end

-- Plain data, derived once: an activity tick leaves it equal, so its readers wait for a disk push.
local disk_volumes = mantle.sysinfo:map(function(sysinfo)
    local out = {}
    for _, disk in ipairs(sysinfo and sysinfo.disks or {}) do
        out[#out + 1] = { name = disk.name, volumes = volumes(disk) }
    end
    return out
end, {})

local function each_volume(all, fn)
    for _, disk in ipairs(all) do
        for _, volume in ipairs(disk.volumes) do fn(volume) end
    end
end

local function mounts_of(volume)
    return table.concat(volume.mounts, " · ")
end

-- The filesystem's label, else its mounts; an unlabelled root reads Root.
local function name_of(volume)
    local mounts = mounts_of(volume)
    return volume.label or (mounts == "/" and "Root" or mounts)
end

-- ## Verdict
-- Every reading past its tint threshold, red before peach.
local faults = computed({ mantle.sysinfo, disk_volumes }, function(sysinfo, all)
    local out = {}
    local function check(tint, format, ...)
        if tint then out[#out + 1] = { text = string.format(format, ...), color = tint } end
    end
    local hot = peak(sysinfo.temp_cores)
    check(heat_tint(hot), "CPU peak %d°", hot)
    check(load_tint(sysinfo.cpu_percent), "CPU %d%%", sysinfo.cpu_percent)
    check(load_tint(sysinfo.ram_percent), "RAM %d%%", sysinfo.ram_percent)
    check(load_tint(sysinfo.swap_percent), "Swap %d%%", sysinfo.swap_percent)
    local gpu_load, gpu_temp = gpu_of(sysinfo, "util_percent") or 0, gpu_of(sysinfo, "temp") or 0
    check(load_tint(gpu_load), "GPU %d%%", gpu_load)
    check(heat_tint(gpu_temp), "GPU %d°", gpu_temp)
    each_volume(all, function(volume) check(load_tint(volume.percent), "%s %d%%", name_of(volume), volume.percent) end)
    local red = util.filter(out, function(fault) return fault.color == theme.RED end)
    return util.concat(red, util.filter(out, function(fault) return fault.color ~= theme.RED end))
end, {})

-- The two worst faults by name, the rest as a count, then the uptime that every state keeps.
local subtitle = computed({ faults, mantle.clock, boot, expanded }, function(list, clock, info, open)
    local runs = {}
    for index = 1, math.min(2, #list) do
        runs[#runs + 1] = index > 1 and { text = " · " } or nil
        runs[#runs + 1] = { text = list[index].text, color = list[index].color }
    end
    if #list > 2 then runs[#runs + 1] = { text = string.format(" · +%d", #list - 2), color = list[3].color } end
    if #runs == 0 then runs[1] = { text = "All calm" } end
    if clock and clock.time and info.started > 0 then
        runs[#runs + 1] = { text = " · up " .. util.duration(clock.time - info.started) }
    end
    if open and info.duration then runs[#runs + 1] = { text = " · booted in " .. info.duration } end
    return runs
end, { { text = "System" } })

-- ## Drawing
local TRACK = theme.SURFACE
-- Graphs sit in a well below the panel's surface, so an empty stretch reads as time not yet drawn.
local WELL = theme.with_opacity(theme.CRUST, 0.45)
-- WELL made opaque, so a ceiling label hides the trace under it.
local BADGE = theme.mix(theme.BG, theme.CRUST, 0.45)
local PARTNER = theme.with_opacity(theme.FG, theme.opacity.disabled)
local LABEL = theme.system_label_width
local VALUE = theme.system_value_width
local GAP = theme.spacing.sm

-- `values` across `box`, newest at the right edge, scaled from `low` to `high`. `closed` drops it to
-- the baseline for the fill; the stroke stays open so a zero reads as no line at all.
local function trace(series, box, closed)
    local values, width, height = series.values, box.width, box.height
    if width == 0 or #values < 2 then return {} end
    local inset, step = theme.border_width * 3, width / (SAMPLES - 1)
    local x0 = width - (#values - 1) * step
    local commands = {}
    for index, value in ipairs(values) do
        local level = math.max(0, math.min(1, (value - series.low) / (series.high - series.low)))
        commands[index] = {
            op = index == 1 and "M" or "L",
            points = { x0 + (index - 1) * step, height - inset - (height - 2 * inset) * level }
        }
    end
    if closed then
        commands[#commands + 1] = { op = "L", points = { width, height - theme.border_width } }
        commands[#commands + 1] = { op = "L", points = { x0, height - theme.border_width } }
        commands[#commands + 1] = { op = "Z", points = {} }
    end
    return commands
end

-- A line graph: `main` filled under its stroke, `partner` a thin line over it. Each is a signal of
-- `{ values, low, high }`; `ceiling` names the top of the scale.
local function graph(slot, height, colour, main, partner, ceiling)
    local box = geometry("sysinfo-graph-" .. slot)
    local function commands(series, closed)
        return computed({ series, box }, function(s, b) return trace(s, b, closed) end, {})
    end
    local children = {
        path { width = "fill", height = "fill", geometry = box, commands = commands(main, true),
            fill = util.lift(colour, function(c) return theme.with_opacity(c, theme.opacity.light) end) },
        path { width = "fill", height = "fill", commands = commands(main, false), stroke = colour,
            stroke_width = theme.border_width * 1.5, stroke_join = "round", stroke_cap = "round" },
    }
    table.insert(children, 1, rect { width = "fill", height = theme.border_width, align_v = "center",
        background = theme.BORDER_SUBTLE })
    if partner then
        children[#children + 1] = path { width = "fill", height = "fill", commands = commands(partner, false),
            stroke = PARTNER, stroke_width = theme.border_width, stroke_join = "round", stroke_cap = "round" }
    end
    if ceiling then
        children[#children + 1] = row { padding = { top = theme.border_width, left = theme.border_width * 2 }, children = { row {
            padding = { left = theme.spacing.xs, right = theme.spacing.xs },
            radius = theme.radius.sm,
            background = BADGE,
            children = { cell(ceiling, theme.TEXT_MUTED, theme.font.xs) },
        } } }
    end
    return rect { width = "fill", height = height, radius = theme.radius.sm, clip = "rounded", background = WELL,
        border_width = theme.border_width, border_color = theme.BORDER_SUBTLE, children = children }
end

-- Bars from empty to full: `parts` are `{ fraction, colour }` in order, a signal of that list.
local function bar(parts)
    return row {
        width = "fill",
        height = theme.meter_height,
        align_v = "center",
        radius = theme.meter_height / 2,
        clip = "rounded",
        background = TRACK,
        children = parts:map(function(list)
            local out = {}
            for index, part in ipairs(list) do
                out[index] = rect { width = util.percent(part[1]), height = "fill", background = part[2] }
            end
            return out
        end),
    }
end

local function caption(content)
    return cell(content, theme.DIM, theme.font.xs, { width = "fill", align_v = "center" })
end

-- A line swatch for a graph's stroke, or with `block` a bar segment's, on the bar's track.
local function swatch(colour, thin, block)
    if block then
        return rect { width = theme.spacing.md, height = theme.meter_height, radius = theme.meter_height / 2,
            clip = "rounded", background = TRACK, align_v = "center",
            children = { rect { width = "fill", height = "fill", background = colour } } }
    end
    return rect {
        width = theme.spacing.md,
        height = thin and theme.border_width or theme.border_width * 2,
        background = colour,
        align_v = "center",
    }
end

local function legend(parts)
    local children = {}
    for _, part in ipairs(parts) do
        children[#children + 1] = row { spacing = theme.spacing.xs, align_v = "center", children = {
            part.swatch, cell(part.text, theme.DIM, theme.font.xs, { align_v = "center" }),
        } }
    end
    return row { width = "fill", spacing = theme.spacing.sm, align_v = "center", children = children }
end

-- One row of either section: name, a visual, then an optional bold primary over a dim secondary.
-- Wide readings go `below`, under the visual, so the value column stays narrow.
local function line(name, visual, primary, secondary, tint, below)
    local values = {}
    if primary then
        values[1] = cell(util.bold(primary), util.lift(tint, function(t) return t or theme.FG end), theme.font.sm,
            { width = "fill", align = "end" })
    end
    if secondary then
        values[#values + 1] = cell(secondary, theme.DIM, theme.font.xs, {
            width = "fill",
            align = "end",
            visible = util.lift(secondary, function(text) return text ~= "" end)
        })
    end
    local main = row {
        width = "fill",
        spacing = GAP,
        align_v = "center",
        children = {
            cell(name, util.lift(tint, function(t) return t or theme.DIM end), theme.font.xs,
                { width = LABEL, align_v = "center" }),
            visual,
            column { width = VALUE, align_v = "center", children = values },
        },
    }
    if not below then return main end
    return column { width = "fill", spacing = theme.border_width * 2, children = {
        main,
        row { width = "fill", padding = { left = LABEL + GAP, right = VALUE + GAP }, children = { below } },
    } }
end

local function section(title, note, rows)
    -- The note copies `section_header`'s box so both texts share a baseline.
    local children = { row { width = "fill", children = {
        section_header(title),
        row { width = "fill", height = theme.section_header_height, padding = { top = theme.spacing.xs }, children = {
            cell(note, theme.DIM, theme.font.xs, { width = "fill", align = "end" }),
        } },
    } } }
    for _, item in ipairs(rows) do children[#children + 1] = item end
    return column { width = "fill", spacing = theme.spacing.sm, children = children }
end

-- ## Readings
local function series(key, low, high)
    return history:map(function(h) return { values = h[key] or {}, low = low, high = high } end)
end

local function latest(key)
    return history:map(function(h)
        local list = h[key] or {}
        return list[#list] or 0
    end)
end

local cores = mantle.sysinfo:map(function(sysinfo) return sysinfo and sysinfo.temp_cores or {} end, {})
local temp_source = mantle.sysinfo:map(function(sysinfo) return sysinfo and sysinfo.temp_source end)
local core_count = state("sysinfo_core_count", 0)
if core_count:get() == 0 then
    file.read("/proc/cpuinfo", function(text)
        local count = text and tonumber(text:match("cpu cores%s*:%s*(%d+)"))
        if count then core_count:set(count) end
    end)
end
local cpu_load = mantle.sysinfo:map(function(sysinfo) return sysinfo and sysinfo.cpu_percent or 0 end, 0)
local cpu_temp = cores:map(peak)
-- A hot CPU speaks in degrees: its line and number switch from load to temperature together.
local cpu_hot = cpu_temp:map(function(celsius) return heat_tint(celsius) ~= nil end)
local cpu_tint = computed({ cpu_temp, cpu_load }, function(celsius, load)
    return heat_tint(celsius) or load_tint(load)
end)
local cpu_series = computed({ cpu_hot, series("cpu", 0, 100), series("temp", 30, 105) }, function(hot, load, temp)
    return hot and temp or load
end)
local cpu_colour = cpu_tint:map(function(t) return t or theme.ACCENT end)
local cpu_value = computed({ cpu_hot, cpu_temp, cpu_load }, function(hot, celsius, load)
    return hot and string.format("%d°", celsius) or string.format("%d%%", load)
end)

local has_gpu = mantle.sysinfo:map(function(sysinfo) return sysinfo and sysinfo.gpu ~= nil end, false)
local gpu_load = mantle.sysinfo:map(function(sysinfo) return gpu_of(sysinfo, "util_percent") or 0 end, 0)
local gpu_tint = mantle.sysinfo:map(function(sysinfo)
    return heat_tint(gpu_of(sysinfo, "temp") or 0) or load_tint(gpu_of(sysinfo, "util_percent") or 0)
end)

local function share(part, whole) return whole > 0 and part / whole or 0 end

-- The fullest volume, for the collapsed tile.
local fullest = disk_volumes:map(function(all)
    local best
    each_volume(all, function(volume)
        if not best or volume.percent > best.percent then best = volume end
    end)
    return best or { mounts = { "Disk" }, percent = 0, used = 0, total = 0 }
end)

-- ## Collapsed
local SPARK = theme.system_spark_height

local function tile(name, value, tint, visual)
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            row { width = "fill", spacing = theme.spacing.xs, align_v = "center", children = {
                cell(name, theme.DIM, theme.font.xs, { width = "fill", align_v = "center" }),
                cell(util.bold(value), util.lift(tint, function(t) return t or theme.FG end), theme.font.sm),
            } },
            column { width = "fill", height = SPARK, align_v = "end", children = { visual } },
        },
    }
end

local function fill_tile(name, value, percent, tint)
    return tile(name, value, tint, meter(percent, function(p) return p end,
        util.lift(tint, function(t) return t or theme.ACCENT end), theme.spacing.sm))
end

local tiles_box = geometry("sysinfo-tiles")
local tiles = row {
    width = "fill",
    geometry = tiles_box,
    spacing = theme.spacing.xl,
    padding = { left = theme.icon.md + theme.spacing.sm, right = theme.spacing.xs },
    children = {
        -- The subtitle already names a hot CPU's temperature, so the tile keeps its load.
        tile("CPU", cpu_load:map(function(p) return p .. "%" end), cpu_tint,
            graph("cpu-tile", SPARK, cpu_colour, series("cpu", 0, 100))),
        rect { width = "fill", visible = has_gpu, children = {
            tile("GPU", gpu_load:map(function(p) return p .. "%" end), gpu_tint,
                graph("gpu-tile", SPARK, gpu_tint:map(function(t) return t or theme.TEAL end), series("gpu", 0, 100))),
        } },
        fill_tile("RAM", mantle.sysinfo:map(function(s) return (s and s.ram_percent or 0) .. "%" end, "0%"),
            mantle.sysinfo:map(function(s) return s and s.ram_percent or 0 end, 0),
            mantle.sysinfo:map(function(s) return load_tint(s and s.ram_percent or 0) end)),
        tile(fullest:map(name_of),
            fullest:map(function(v) return v.percent .. "%" end),
            fullest:map(function(v) return load_tint(v.percent) end),
            meter(fullest, function(v) return v.percent end,
                fullest:map(function(v) return load_tint(v.percent) or theme.ACCENT end), theme.spacing.sm)),
    },
}

-- ## Expanded: activity
local IO_FLOOR = 16 * 1024 * 1024
local NET_FLOOR = 1024 * 1024

-- The next 1, 2 or 5 step above `value` with some headroom, so a spike never touches the top.
local function nice(value)
    local step = 2 ^ math.floor(math.log(value * 1.15, 2))
    for _, k in ipairs({ 1, 1.25, 1.5, 2 }) do
        if step * k >= value * 1.15 then return step * k end
    end
    return step * 2
end

-- Two directions on one scale that rises with the traffic but never below `floor`.
local function traffic(main_key, partner_key, floor)
    local scale = history:map(function(h)
        return math.max(floor, nice(math.max(1, peak(h[main_key]), peak(h[partner_key]))))
    end)
    local function on_scale(key)
        return computed({ series(key, 0, 1), scale }, function(s, top)
            return { values = s.values, low = 0, high = top }
        end)
    end
    return on_scale(main_key), on_scale(partner_key), scale
end

-- One bar per core on a fixed 30-105° scale, tinted as the verdict tints.
local function core_strip(count)
    local bars = {}
    for index = 1, count do
        local celsius = cores:map(function(list) return list[index] or 0 end)
        bars[index] = rect {
            width = theme.border_width * 3,
            height = "fill",
            radius = theme.border_width,
            background = TRACK,
            clip = "rounded",
            children = { rect {
                width = "fill",
                height = celsius:map(function(c) return util.percent(math.max(0.15, (c - 30) / 75)) end),
                align_v = "end",
                background = celsius:map(function(c) return heat_tint(c) or theme.DIM end),
                animate = { height = theme.animation_ms },
            } },
        }
    end
    return bars
end

local cpu_line = line("CPU", graph("cpu", theme.system_graph_height, cpu_colour, cpu_series, nil,
        util.choose(cpu_hot, "105°", "100%")), cpu_value,
    computed({ cpu_hot, cpu_temp, cpu_load }, function(hot, celsius, load)
        return hot and string.format("load %d%%", load) or celsius > 0 and string.format("peak %d°", celsius) or ""
    end), cpu_tint,
    row { width = "fill", spacing = GAP, align_v = "center", children = {
        row { height = theme.spacing.md + theme.spacing.xs, spacing = theme.border_width, align_v = "end",
            children = cores:map(function(list) return #list end):map(core_strip) },
        caption(computed({ cores, core_count, temp_source }, function(list, physical, source)
            if #list == 0 then return "Reading sensors…" end
            local parts = { physical > 0 and physical .. " cores" or nil }
            if source == "ccd" then parts[#parts + 1] = #list == 1 and "1 CCD" or #list .. " CCDs" end
            local low, high = math.min(table.unpack(list)), peak(list)
            parts[#parts + 1] = low == high and high .. "°" or string.format("%d–%d°", low, high)
            return table.concat(parts, " · ")
        end)),
    } })

local gpu_line = rect { width = "fill", visible = has_gpu, children = {
    line("GPU", graph("gpu", theme.system_graph_height, gpu_tint:map(function(t) return t or theme.TEAL end),
            series("gpu", 0, 100), nil, "100%"), gpu_load:map(function(p) return p .. "%" end),
        mantle.sysinfo:map(function(s)
            local temp = gpu_of(s, "temp")
            return temp and temp .. "°" or ""
        end, ""), gpu_tint,
        caption(computed({ mantle.sysinfo, shared_gpu }, function(s, shared)
            local name = gpu_of(s, "name") or ""
            name = (name:match("%((.-)%)") or name):gsub("%s*Graphics", "")
            local used = gpu_of(s, "mem_used")
            return shared and used and string.format("%s · %s of RAM", name, util.bytes(used)) or name
        end, ""))),
} }

-- Each direction names its rate; an idle one dims.
local function io_legend(main, main_key, partner, partner_key)
    local function runs(label, key)
        return latest(key):map(function(v)
            return { { text = label .. " " }, { text = rate(v), color = v > 0 and theme.FG or theme.DIM } }
        end)
    end
    return legend({
        { swatch = swatch(theme.ACCENT),  text = runs(main, main_key) },
        { swatch = swatch(PARTNER, true), text = runs(partner, partner_key) },
    })
end

local disk_lines = list {
    width = "fill",
    spacing = theme.spacing.sm,
    items = disk_volumes:map(function(all)
        local names = {}
        for _, disk in ipairs(all) do names[#names + 1] = disk.name end
        return names
    end),
    key = function(name) return name end,
    each = function(name)
        local read, write, scale = traffic("read:" .. name, "write:" .. name, IO_FLOOR)
        local busy = mantle.sysinfo:map(function(s)
            local disk = util.find(s and s.disks or {}, function(d) return d.name == name end)
            return disk and disk.busy_percent or 0
        end, 0)
        return line(computed({ disk_volumes }, function(all) return #all == 1 and "Disk" or name end),
            graph("read-" .. name, theme.system_graph_height, theme.ACCENT, read, write, scale:map(ceiling)),
            busy:map(function(b) return b .. "%" end), "busy", nil,
            io_legend("read", "read:" .. name, "write", "write:" .. name))
    end,
}

local rx, tx, net_scale = traffic("rx", "tx", NET_FLOOR)
local net_line = line("Network", graph("net", theme.system_graph_height, theme.ACCENT, rx, tx, net_scale:map(ceiling)),
    nil, nil, nil, io_legend("down", "rx", "up", "tx"))

local axis = row {
    width = "fill",
    padding = { left = LABEL + GAP, right = VALUE + GAP, top = theme.spacing.xs },
    children = {
        cell("-60 s", theme.TEXT_MUTED, theme.font.xs, { width = "fill" }),
        cell("-30 s", theme.TEXT_MUTED, theme.font.xs, { width = "fill", align = "center" }),
        cell("now", theme.TEXT_MUTED, theme.font.xs, { width = "fill", align = "end" }),
    },
}

local activity = section("Activity", "last 60 s", { cpu_line, gpu_line, disk_lines, net_line, axis })

-- ## Expanded: capacity
local apps = memory:map(function(m) return share(m.total - m.available, m.total) end)
local cache = memory:map(function(m) return share(m.available - m.free, m.total) end)
local CACHE = theme.with_opacity(theme.ACCENT, theme.opacity.disabled)

local apps_tint = apps:map(function(used) return load_tint(used * 100) end)
local apps_colour = apps_tint:map(function(t) return t or theme.ACCENT end)

local memory_line = line("Memory",
    bar(computed({ apps, cache, apps_colour }, function(used, cached, colour)
        return { { used, colour }, { cached, CACHE } }
    end)),
    apps:map(function(used) return math.floor(used * 100) .. "%" end), nil, apps_tint,
    column { width = "fill", spacing = theme.border_width * 2, children = {
        legend({
            { swatch = swatch(apps_colour, false, true),
                text = memory:map(function(m) return "apps " .. util.bytes(m.total - m.available) end) },
            { swatch = swatch(CACHE, false, true),
                text = memory:map(function(m) return "cache " .. util.bytes(m.available - m.free) end) },
        }),
        caption(memory:map(function(m) return util.bytes(m.available) .. " avail" end)),
    } })

local function capacity_line(name, used, total, visible)
    local fraction = computed({ used, total }, share)
    local tint = fraction:map(function(f) return load_tint(f * 100) end)
    return rect { width = "fill", visible = visible, children = {
        line(name, bar(computed({ fraction, tint }, function(f, t) return { { f, t or theme.ACCENT } } end)),
            fraction:map(function(f) return math.floor(f * 100) .. "%" end), nil, tint,
            caption(computed({ used, total }, function(u, t) return util.bytes(t - u) .. " free" end))),
    } }
end

local swap_line = capacity_line("Swap", memory:map(function(m) return m.swap_total - m.swap_free end),
    memory:map(function(m) return m.swap_total end), memory:map(function(m) return m.swap_total > 0 end))

local vram_line = capacity_line("VRAM", mantle.sysinfo:map(function(s) return gpu_of(s, "mem_used") or 0 end, 0),
    mantle.sysinfo:map(function(s) return gpu_of(s, "mem_total") or 0 end, 0),
    computed({ shared_gpu, mantle.sysinfo }, function(shared, s) return not shared and gpu_of(s, "mem_total") ~= nil end,
        false))

-- Mounts only, so the list rebuilds when the layout changes; each row then follows its own reading.
local volume_lines = list {
    width = "fill",
    spacing = theme.spacing.sm,
    items = disk_volumes:map(function(all)
        local out = {}
        each_volume(all, function(volume) out[#out + 1] = mounts_of(volume) end)
        table.sort(out)
        return out
    end),
    key = function(mounts) return mounts end,
    each = function(mounts)
        local reading = disk_volumes:map(function(all)
            local found = { mounts = { mounts }, used = 0, total = 0 }
            each_volume(all, function(volume) if mounts_of(volume) == mounts then found = volume end end)
            return found
        end)
        return capacity_line(reading:map(name_of), reading:map(function(v) return v.used end),
            reading:map(function(v) return v.total end))
    end,
}

local capacity = section("Capacity", computed({ memory, disk_volumes }, function(m, all)
    local parts = { util.bytes(m.total) .. " RAM" }
    for _, disk in ipairs(all) do
        local total = 0
        for _, volume in ipairs(disk.volumes) do total = total + volume.total end
        parts[#parts + 1] = string.format("%s %s", disk.name, util.bytes(total))
    end
    return table.concat(parts, " · ")
end, ""), { memory_line, swap_line, vram_line, volume_lines })

local detail = column {
    width = "fill",
    spacing = theme.spacing.md,
    padding = { left = theme.icon.md + theme.spacing.sm, right = theme.spacing.xs, top = theme.spacing.xs },
    children = { activity, rect { width = "fill", height = theme.border_width, background = theme.BORDER_SUBTLE },
        capacity },
}

return column {
    width = "fill",
    spacing = theme.spacing.sm,
    children = {
        panel_row {
            slot = notification_state.system.slot,
            icon = icons.cpu,
            icon_color = computed({ faults }, function(list) return list[1] and list[1].color or theme.FG end),
            title = "System",
            subtitle = subtitle,
            expanded = expanded,
        },
        -- The tiles fold away on the details' curve, so the pair trades height instead of jumping.
        reveal(rect {
            width = "fill",
            height = computed({ expanded, tiles_box }, function(open, box) return open and 0 or box.height end),
            clip = "box",
            opacity = util.choose(expanded, 0, 1),
            animate = { height = { duration = theme.animation_ms, easing = "out_cubic" }, opacity = theme.animation_ms },
            children = { tiles },
        }, detail, expanded, { slot = notification_state.system.slot, spacing = 0 }),
    },
}
