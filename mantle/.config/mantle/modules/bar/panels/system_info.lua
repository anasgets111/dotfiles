-- The clock panel's system view: two graphs of up to the last minute and how full things are. A graph with more than
-- one thing to show turns to the next on a click, and a row says more under the pointer.
local theme = require("config.theme")
local util = require("lib.util")
local readings = require("lib.sysinfo")
local cell = require("components.cell")
local meter = require("components.meter")
local fade = require("components.fade")
local disclosure = require("lib.disclosure")
local clock_header = require("modules.bar.panels.clock_header")

local history, memory, boot = readings.history, readings.memory, readings.boot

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
    return sysinfo.gpu and sysinfo.gpu[field]
end

local function rate(bytes)
    return util.bytes(bytes or 0) .. "/s"
end

-- A scale's ceiling, whole numbers without their ".0".
local function ceiling(bytes)
    return (rate(bytes):gsub("%.0 ", " "))
end

-- Two rates in the larger one's unit, so they fit beside a name.
local function rates(first, second)
    local size, unit = math.max(first, second), 1
    while size >= 1024 and unit < 4 do size, unit = size / 1024, unit + 1 end
    local step = 1024 ^ (unit - 1)
    return (string.format("%.1f %.1f %s/s", first / step, second / step, ({ "B", "KiB", "MiB", "GiB" })[unit])
        :gsub("(%d%d%d?)%.%d", "%1"))
end

-- ponytail: `gpu.mem_total` should be `nil` for a GPU that shares system memory, but nvtop reports
-- Iris Xe's as all of RAM. Anything near `MemTotal` counts as shared until the engine says so.
local shared_gpu = computed({ mantle.sysinfo, memory }, function(sysinfo, m)
    local total = gpu_of(sysinfo, "mem_total")
    return gpu_of(sysinfo, "name") ~= nil and (total == nil or m.total > 0 and total >= m.total * 0.9)
end, false)

-- A btrfs root and its `/home` report the same filesystem, so equal partitions on one device merge.
-- `name` is the filesystem's label, else its mounts; an unlabelled root reads Root.
local function volumes(disk)
    local out, seen, mounts = {}, {}, {}
    for _, partition in ipairs(disk.partitions) do
        local key = string.format("%d:%d", partition.used_bytes, partition.total_bytes)
        local volume = seen[key]
        if not volume then
            volume = {
                -- Rounded as its row in the system view.
                percent = partition.used_bytes * 100 // math.max(1, partition.total_bytes),
                used = partition.used_bytes,
                total = partition.total_bytes,
            }
            seen[key], mounts[volume], out[#out + 1] = volume, {}, volume
        end
        table.insert(mounts[volume], partition.mount_point)
        volume.name = volume.name or partition.label
    end
    for _, volume in ipairs(out) do
        table.sort(mounts[volume])
        volume.mounts = table.concat(mounts[volume], " · ")
        volume.name = volume.name or volume.mounts == "/" and "Root" or volume.mounts
    end
    return out
end

-- Plain data, derived once: an activity tick leaves it equal, so its readers wait for a disk push.
local disk_volumes = mantle.sysinfo:map(function(sysinfo)
    return util.map(sysinfo.disks, function(disk) return { name = disk.name, volumes = volumes(disk) } end)
end, {})

local function each_volume(all, fn)
    for _, disk in ipairs(all) do
        for _, volume in ipairs(disk.volumes) do fn(volume) end
    end
end

-- ## Verdict
-- Red when any reading is past its red threshold, peach past its first, else nil.
local alarm = computed({ mantle.sysinfo, disk_volumes }, function(sysinfo, all)
    local tints = {
        [heat_tint(peak(sysinfo.temp_cores)) or 0] = true,
        [load_tint(sysinfo.cpu_percent) or 0] = true,
        [load_tint(sysinfo.ram_percent) or 0] = true,
        [load_tint(sysinfo.swap_percent) or 0] = true,
        [load_tint(gpu_of(sysinfo, "util_percent") or 0) or 0] = true,
        [heat_tint(gpu_of(sysinfo, "temp") or 0) or 0] = true,
    }
    each_volume(all, function(volume) tints[load_tint(volume.percent) or 0] = true end)
    return tints[theme.RED] and theme.RED or tints[theme.PEACH] and theme.PEACH or nil
end)

-- ## Glance
-- What the panel shows of all this from every view: one reading of each kind, the worst where there are several.
local RANK = { [theme.PEACH] = 1, [theme.RED] = 2 }

---@class Glance
---@field name string With "hot" or "full" once it is, so a colour never says it alone.
---@field value string
---@field level number 0 to 100, for a meter.
---@field tint? Color

---@return Glance
local function worst(list)
    local found
    for _, item in ipairs(list) do
        if not found or (RANK[item.tint] or 0) > (RANK[found.tint] or 0) then found = item end
    end
    return found
end

local function busy(name, percent)
    return {
        name = percent >= 90 and name .. " busy" or name,
        value = percent .. "%",
        level = percent,
        tint = load_tint(percent)
    }
end

-- `short` stands in for a long name beside "full".
local function filled(name, percent, short)
    return {
        name = percent >= 90 and (short or name) .. " full" or name,
        value = percent .. "%",
        level = percent,
        tint = load_tint(percent),
    }
end

-- The meter runs over the core strip's 30 to 105 degrees.
local function heat(name, celsius)
    local word = celsius >= 90 and "hot" or celsius >= 80 and "warm"
    return {
        name = word and name .. " " .. word or "Heat",
        value = celsius .. "°",
        level = (celsius - 30) / 0.75,
        tint = heat_tint(celsius),
    }
end

local GLANCE = { "cpu", "memory", "disk", "heat" }
local UNREAD = {
    cpu = { name = "CPU", value = "--", level = 0 },
    memory = { name = "Memory", value = "--", level = 0 },
    disk = { name = "Disk", value = "--", level = 0 },
    heat = { name = "Heat", value = "--", level = 0 },
}
local readings_now = computed({ mantle.sysinfo, disk_volumes }, function(sysinfo, all)
    local fullest, count = nil, 0
    each_volume(all, function(volume)
        count = count + 1
        if not fullest or volume.percent > fullest.percent then fullest = volume end
    end)
    -- By name once it matters which.
    local disk = fullest and count > 1 and load_tint(fullest.percent) and fullest.name or "Disk"
    local hottest, graphics = peak(sysinfo.temp_cores), gpu_of(sysinfo, "temp")
    return {
        cpu = worst { busy("CPU", sysinfo.cpu_percent), busy("GPU", gpu_of(sysinfo, "util_percent") or 0) },
        memory = worst { filled("Memory", sysinfo.ram_percent), filled("Swap", sysinfo.swap_percent) },
        disk = fullest and filled(disk, fullest.percent, #disk > 8 and "Disk" or nil) or UNREAD.disk,
        heat = worst(util.concat(hottest > 0 and { heat("CPU", hottest) } or not graphics and { UNREAD.heat } or {},
            { graphics and heat("GPU", graphics) })),
    }
end, UNREAD)

-- One signal per property, so a tick only repaints what it changed.
---@type table<string, { name: Signal<string>, value: Signal<string>, level: Signal<number>, tint: Signal<Color?> }>
local glance = {}
for _, key in ipairs(GLANCE) do
    local function field(name) return readings_now:map(function(all) return all[key][name] end) end
    glance[key] = { name = field("name"), value = field("value"), level = field("level"), tint = field("tint") }
end

-- The first card shows the graphics instead of the CPU.
local left = disclosure.state("sysinfo_left", 0)
local has_gpu = mantle.sysinfo:map(function(sysinfo) return sysinfo.gpu ~= nil end, false)
local turned = computed({ left, has_gpu }, function(at, on) return at == 1 and on end)

-- What the header says: how hot and busy the CPU is once that matters and its graph is turned away, and the uptime.
-- A card or a row says the rest.
local verdict = computed({ mantle.sysinfo, alarm, util.minute, boot, turned },
    function(sysinfo, tint, minute, info, away)
        local runs = {}
        local function say(text, color)
            if #runs > 0 then text = ", " .. text end
            runs[#runs + 1] = { text = #runs == 0 and text:gsub("^%l", string.upper) or text, color = color }
        end
        local hot = peak(sysinfo.temp_cores)
        if away and heat_tint(hot) then say(string.format("CPU peak %d°", hot), heat_tint(hot)) end
        if away and load_tint(sysinfo.cpu_percent) then
            say(string.format("CPU %d%%", sysinfo.cpu_percent),
                load_tint(sysinfo.cpu_percent))
        end
        local quiet = #runs == 0
        if not tint then say("all calm") end
        if info.started > 0 then
            say("up " .. util.duration(minute * 60 - info.started):gsub(" 0 [hm]$", ""))
        end
        -- The CPU needs the room.
        if quiet and info.duration then say("booted in " .. info.duration) end
        return runs
    end, { { text = "" } })

-- ## Room
-- Names only, so the list rebuilds when the layout changes and each row follows its own reading.
local rows = computed({ has_gpu, shared_gpu, mantle.sysinfo, memory, disk_volumes },
    function(on, shared, sysinfo, m, all)
        local out = { "memory" }
        if on then table.insert(out, 1, "gpu") end
        if m.swap_total > 0 then out[#out + 1] = "swap" end
        if not shared and gpu_of(sysinfo, "mem_total") then out[#out + 1] = "vram" end
        -- One filling up leads: the last ones can be below the fold.
        local filling, mounts = {}, {}
        each_volume(all, function(volume)
            local list = load_tint(volume.percent) and filling or mounts
            list[#list + 1] = "volume:" .. volume.mounts
        end)
        table.sort(filling)
        table.sort(mounts)
        return util.concat(out, util.concat(filling, mounts))
    end, {})

local ROW = theme.control.sm
local ROOM = theme.clock_view_height - theme.system_graph_height
    - theme.control.md - theme.spacing.sm - theme.spacing.xs
local list_height = rows:map(function(names) return math.min(#names * ROW, ROOM) end)
-- The graphs take what the rows leave.
local spare = list_height:map(function(height) return ROOM - height end)

-- ## Graphs
local PLOT = math.floor(theme.system_graph_height * 0.32)
local plot_height = spare:map(function(room) return PLOT + room end)
-- Two share the panel's width.
local PLOT_WIDTH = (theme.notification_panel_width - theme.spacing.lg * 2 - theme.spacing.sm) / 2
local AXIS = theme.section_header_height
-- Odd in an odd line, even in an even one, so it is centred on whole pixels.
local DOT = theme.spacing.xs + (theme.spacing.xs + AXIS) % 2
local PARTNER = theme.with_opacity(theme.FG, theme.opacity.disabled)

-- `values` at a minute's scale, however few, newest at the right edge, from `low` to `high`. `closed` drops it to the
-- baseline for the fill; the stroke stays open so a zero reads as no line at all.
local function trace(series, height, closed)
    local values, width = series.values, PLOT_WIDTH
    if #values < 2 then return {} end
    local inset, step = theme.border_width * 3, width / (readings.SAMPLES - 1)
    local first = width - (#values - 1) * step
    local commands = {}
    for index, value in ipairs(values) do
        local level = math.max(0, math.min(1, (value - series.low) / (series.high - series.low)))
        commands[index] = {
            op = index == 1 and "M" or "L",
            points = { first + (index - 1) * step, height - inset - (height - 2 * inset) * level }
        }
    end
    if closed then
        commands[#commands + 1] = { op = "L", points = { width, height - theme.border_width } }
        commands[#commands + 1] = { op = "L", points = { first, height - theme.border_width } }
        commands[#commands + 1] = { op = "Z", points = {} }
    end
    return commands
end

-- `high` may be a signal.
local function series(key, low, high)
    return computed({ history, high }, function(h, top) return { values = h[key] or {}, low = low, high = top } end)
end

local IO_FLOOR = 16 * 1024 * 1024
local NET_FLOOR = 1024 * 1024

-- The next 1, 1.25, 1.5 or 2 times a power of two above `value` with some headroom, so a spike never touches the top.
local function nice(value)
    local step = 2 ^ math.floor(math.log(value * 1.15, 2))
    for _, k in ipairs({ 1, 1.25, 1.5, 2 }) do
        if step * k >= value * 1.15 then return step * k end
    end
end

-- Two directions on one scale that rises with the traffic but never below `floor`.
local function traffic(main_key, partner_key, floor)
    local scale = history:map(function(h)
        return math.max(floor, nice(math.max(1, peak(h[main_key]), peak(h[partner_key]))))
    end)
    return series(main_key, 0, scale), series(partner_key, 0, scale), scale
end

---@class GraphFace
---@field name string
---@field note? Signal Dim, right after the name.
---@field value string|Bound
---@field caption string|Bound The small line under them.
---@field extra? Node Before `caption`.
---@field tint Signal The colour of a reading past its threshold, or nil.
---@field main Signal
---@field partner? Signal A thin line over it.

-- `turn` answers a click, when there is another face to show: a dot for each of `count`, the `at`th one bright.
---@param face GraphFace
local function card(slot, face, turn, at, count)
    local more = count:map(function(faces) return faces > 1 end)
    local function commands(source, closed)
        return computed({ source, plot_height }, function(s, height) return trace(s, height, closed) end)
    end
    local colour = util.lift(face.tint, function(tint) return tint or theme.FG end)
    local hovered = hover("sysinfo-card-" .. slot)
    local lines = {
        path { width = "fill", height = "fill", commands = commands(face.main, true),
            fill = util.lift(colour, function(c) return theme.with_opacity(c, theme.opacity.light) end) },
        path { width = "fill", height = "fill", commands = commands(face.main), stroke = colour,
            stroke_width = theme.border_width * 1.5, stroke_join = "round" },
        face.partner and path { width = "fill", height = "fill", commands = commands(face.partner), stroke = PARTNER,
            stroke_width = theme.border_width, stroke_join = "round" } or nil,
    }
    return rect {
        width = "fill",
        height = spare:map(function(room) return theme.system_graph_height + room end),
        radius = theme.radius.md,
        clip = "rounded",
        hover = hovered,
        background = computed({ hovered, more }, function(hot, on) return hot and on and theme.FILL or theme.WELL end),
        animate = { background = theme.motion.hover },
        on_click = util.on_left(function() if more:get() then turn() end end),
        children = {
            rect { width = "fill", height = plot_height, align_v = "end", margin = { bottom = AXIS }, children = lines },
            rect { width = "fill", height = theme.border_width, align_v = "end", margin = { bottom = AXIS },
                background = theme.LINE },
            row {
                width = "fill",
                height = AXIS,
                align_v = "end",
                padding = { left = theme.spacing.md, right = theme.spacing.md },
                children = {
                    cell(string.format("Last %d s", readings.SAMPLES - 1), theme.DIM, theme.font.xs, { width = "fill", align_v = "center" }),
                    cell("now", theme.DIM, theme.font.xs, { align_v = "center" }),
                },
            },
            row {
                height = AXIS,
                align_h = "center",
                align_v = "end",
                spacing = theme.spacing.xs,
                visible = more,
                children = count:map(function(faces)
                    local dots = {}
                    for index = 1, faces do
                        dots[index] = rect { width = DOT, height = DOT, align_v = "center",
                            radius = DOT / 2, background = index == at and theme.FG or PARTNER }
                    end
                    return dots
                end),
            },
            column {
                width = "fill",
                padding = { top = theme.spacing.sm, left = theme.spacing.md, right = theme.spacing.md },
                children = {
                    row { width = "fill", spacing = theme.spacing.sm, children = {
                        cell({ { text = face.name }, { text = face.note and face.note:map(function(note)
                            return "  " ..
                                note
                        end) or "",
                            color = theme.DIM } }, theme.FG, theme.font.sm, { width = "fill" }),
                        cell(face.value, colour, theme.font.sm, { bold = true }),
                    } },
                    row { width = "fill", spacing = theme.spacing.xs, children = util.concat({ face.extra }, {
                        cell(face.caption, theme.DIM, theme.font.xs, { width = "fill", align_v = "center" }),
                    }) },
                },
            },
        },
    }
end

local cores = mantle.sysinfo:map(function(sysinfo) return sysinfo.temp_cores end, {})
local cpu_load = mantle.sysinfo:map(function(sysinfo) return sysinfo.cpu_percent end, 0)
local cpu_temp = cores:map(peak)
-- A hot CPU speaks in degrees: its line and number switch from load to temperature together.
local cpu_hot = cpu_temp:map(function(celsius) return heat_tint(celsius) ~= nil end)

-- One bar per core on a fixed 30-105° scale, tinted as the verdict tints.
local core_strip = row {
    height = theme.spacing.md,
    spacing = theme.border_width,
    align_v = "center",
    children = cores:map(function(list) return #list end):map(function(count)
        local bars = {}
        for index = 1, count do
            local celsius = cores:map(function(list) return list[index] or 0 end)
            bars[index] = rect { width = theme.border_width * 2, height = "fill", children = { rect {
                width = "fill",
                height = celsius:map(function(c) return util.percent(math.max(0.15, (c - 30) / 75)) end),
                align_v = "end",
                background = celsius:map(function(c) return heat_tint(c) or theme.DIM end),
                animate = { height = theme.animation_ms },
            } } }
        end
        return bars
    end),
}

local cpu = {
    name = "CPU",
    note = computed({ cpu_hot, cpu_temp, cpu_load }, function(hot, celsius, load)
        return hot and string.format("load %d%%", load) or celsius > 0 and celsius .. "°" or ""
    end),
    value = computed({ cpu_hot, cpu_temp, cpu_load }, function(hot, celsius, load)
        return hot and celsius .. "°" or load .. "%"
    end),
    tint = computed({ cpu_temp, cpu_load }, function(celsius, load) return heat_tint(celsius) or load_tint(load) end),
    main = computed({ cpu_hot, series("cpu", 0, 100), series("temp", 30, 105) }, function(hot, load, temp)
        return hot and temp or load
    end),
    extra = core_strip,
    caption = computed({ cores, readings.core_count, mantle.sysinfo }, function(list, physical, sysinfo)
        if #list == 0 then return "Reading sensors" end
        local parts = { physical > 0 and physical .. " cores" or nil }
        if sysinfo.temp_source == "ccd" then parts[#parts + 1] = #list == 1 and "1 CCD" or #list .. " CCDs" end
        local low, high = math.min(table.unpack(list)), peak(list)
        parts[#parts + 1] = low == high and high .. "°" or string.format("%d to %d°", low, high)
        return table.concat(parts, ", ")
    end, ""),
}

local gpu_tint = mantle.sysinfo:map(function(sysinfo)
    return heat_tint(gpu_of(sysinfo, "temp") or 0) or load_tint(gpu_of(sysinfo, "util_percent") or 0)
end)
local gpu_load = mantle.sysinfo:map(function(sysinfo) return gpu_of(sysinfo, "util_percent") or 0 end, 0)
local gpu_heat = mantle.sysinfo:map(function(sysinfo)
    local temp = gpu_of(sysinfo, "temp")
    return temp and temp .. "°" or ""
end, "")
local gpu_name = computed({ mantle.sysinfo, shared_gpu }, function(sysinfo, shared)
    local name = gpu_of(sysinfo, "name") or ""
    name = (name:match("%((.-)%)") or name):gsub("%s*Graphics", "")
    local used = gpu_of(sysinfo, "mem_used")
    return shared and used and string.format("%s, %s of memory", name, util.bytes(used)) or name
end, "")
local gpu = {
    name = "Graphics",
    note = gpu_heat,
    value = gpu_load:map(function(load) return load .. "%" end),
    tint = gpu_tint,
    main = series("gpu", 0, 100),
    caption = gpu_name,
}

-- Two directions as one face; `first` and `second` go before their numbers.
local function flow(name, main_key, partner_key, floor, first, second)
    local main, partner, scale = traffic(main_key, partner_key, floor)
    return {
        name = name,
        value = history:map(function(h)
            local a, b = h[main_key], h[partner_key]
            -- Nothing is measured yet.
            if not (a and b) then return "" end
            local x, y, unit = rates(a[#a], b[#b]):match("^(%S+) (%S+) (.+)$")
            return string.format("%s %s %s %s %s", first, x, second, y, unit)
        end),
        tint = computed({}, function() return nil end),
        main = main,
        partner = partner,
        scale = scale,
        caption = scale:map(function(top) return "Scale " .. ceiling(top) end),
    }
end

local disk_names = disk_volumes:map(function(all) return util.map(all, function(disk) return disk.name end) end)
local right = disclosure.state("sysinfo_right", 0)
local left_faces = has_gpu:map(function(on) return on and 2 or 1 end)
local right_faces = disk_names:map(function(names) return #names + 1 end)

local cpu_card = card("cpu", cpu, function() left:set(1) end, 1, left_faces)
local gpu_card = card("gpu", gpu, function() left:set(0) end, 2, left_faces)
local net_card = card("net", flow("Network", "rx", "tx", NET_FLOOR, "↓", "↑"), function() right:set(1) end, 1,
    right_faces)

local graphs = row {
    width = "fill",
    spacing = theme.spacing.sm,
    homogeneous = true,
    children = {
        rect { width = "fill", children = turned:map(function(away)
            return { away and gpu_card or cpu_card }
        end) },
        rect { width = "fill", children = computed({ right, disk_names }, function(at, names)
            local name = names[at]
            if not name then return { net_card } end
            local busy = mantle.sysinfo:map(function(sysinfo)
                local disk = util.find(sysinfo.disks, function(d) return d.name == name end)
                return disk and disk.busy_percent or 0
            end, 0)
            -- Read and written.
            local face = flow("Disk", "read:" .. name, "write:" .. name, IO_FLOOR, "R", "W")
            face.caption = computed({ busy, face.scale }, function(percent, top)
                return string.format("%s%d%% busy, scale %s", #names > 1 and name .. ", " or "", percent, ceiling(top))
            end)
            return { card("disk-" .. name, face, function() right:set((at + 1) % (#names + 1)) end, at + 1,
                right_faces) }
        end) },
    },
}

-- ## Rows
local function share(part, whole) return whole > 0 and part / whole or 0 end

-- `percent` is a number signal, `room` what remains and `detail` what the pointer asks for, after the whole name.
---@param more? Signal<number> A second share of the bar, for what can be freed.
local function line(slot, name, percent, room, detail, tint, more)
    local hovered = hover("sysinfo-row-" .. slot)
    local level = more and row {
        width = "fill",
        height = theme.meter_height,
        align_v = "center",
        radius = theme.meter_height / 2,
        clip = "rounded",
        background = theme.TRACK,
        children = {
            rect { width = percent:map(function(p) return util.percent(p / 100) end), height = "fill",
                radius = theme.meter_height / 2, background = tint:map(function(t) return t or theme.FG end) },
            rect { width = more:map(util.percent), height = "fill", background = theme.with_opacity(theme.FG, theme.opacity.light) },
        },
    } or meter(percent, tint:map(function(t) return t or theme.FG end))
    local short = cell(name, theme.FG, theme.font.sm, { width = theme.system_name_width, align_v = "center" })
    short.opacity = util.choose(hovered, 0, 1)
    local whole = cell(name, theme.FG, theme.font.sm,
        { max_width = theme.notification_panel_width * 0.6, align_v = "center" })
    whole.min_width = theme.system_name_width
    return row {
        width = "fill",
        height = ROW,
        spacing = theme.spacing.md,
        hover = hovered,
        children = {
            rect { width = "fill", height = "fill", children = {
                row { width = "fill", height = "fill", spacing = theme.spacing.md, children = { short, row {
                    width = "fill", height = "fill", spacing = theme.spacing.md, opacity = util.choose(hovered, 0, 1),
                    animate = { opacity = theme.motion.hover }, children = {
                    level,
                    cell(room, theme.DIM, theme.font.sm, { width = theme.system_left_width, align = "end", align_v = "center" }),
                } } } },
                row { width = "fill", height = "fill", spacing = theme.spacing.md, visible = hovered, children = {
                    whole, cell(detail, theme.DIM, theme.font.sm, { width = "fill", align_v = "center" }),
                } },
            } },
            cell(percent:map(function(p) return p .. "%" end), tint:map(function(t) return t or theme.FG end), theme.font.sm,
                { bold = true, width = theme.system_percent_width, align = "end", align_v = "center" }),
        },
    }
end

local function used_line(slot, name, used, total, detail)
    local percent = computed({ used, total }, function(u, t) return math.floor(share(u, t) * 100) end)
    return line(slot, name, percent, computed({ used, total }, function(u, t) return util.bytes(t - u) .. " free" end),
        detail or
        computed({ used, total }, function(u, t) return util.bytes(u) .. " of " .. util.bytes(t) .. " used" end),
        percent:map(load_tint))
end

local memory_used = memory:map(function(m) return math.floor(share(m.total - m.available, m.total) * 100) end)
local ROWS = {
    gpu = function() return line("gpu", "Graphics", gpu_load, gpu_heat, gpu_name, gpu_tint) end,
    memory = function()
        return line("memory", "Memory", memory_used,
            memory:map(function(m) return util.bytes(m.available) .. " free" end),
            memory:map(function(m)
                return string.format("%s apps, %s cache", util.bytes(m.total - m.available),
                    util.bytes(m.available - m.free))
            end), memory_used:map(load_tint), memory:map(function(m) return share(m.available - m.free, m.total) end))
    end,
    swap = function()
        return used_line("swap", "Swap", memory:map(function(m) return m.swap_total - m.swap_free end),
            memory:map(function(m) return m.swap_total end))
    end,
    vram = function()
        return used_line("vram", "VRAM", mantle.sysinfo:map(function(s) return gpu_of(s, "mem_used") or 0 end, 0),
            mantle.sysinfo:map(function(s) return gpu_of(s, "mem_total") or 0 end, 0))
    end,
}
local function volume_row(mounts)
    local reading = disk_volumes:map(function(all)
        local found = { name = mounts, used = 0, total = 0 }
        each_volume(all, function(volume) if volume.mounts == mounts then found = volume end end)
        return found
    end)
    return used_line("volume-" .. mounts, reading:map(function(v) return v.name end),
        reading:map(function(v) return v.used end),
        reading:map(function(v) return v.total end),
        reading:map(function(v) return string.format("%s of %s, %s", util.bytes(v.used), util.bytes(v.total), mounts) end))
end

local LIST = "sysinfo_rows"
return {
    glance = util.map(GLANCE, function(key) return glance[key] end),
    view = column {
        width = "fill",
        children = {
            clock_header("system", "System", { cell(verdict, theme.DIM, theme.font.sm,
                { align_v = "center", max_width = theme.notification_panel_width * 0.6 }) }),
            graphs,
            fade(list {
                width = "fill",
                margin = { top = theme.spacing.xs },
                height = list_height,
                scroll = disclosure.scroll(LIST),
                animate = { scroll = theme.scroll_ease },
                items = rows,
                key = function(name) return name end,
                each = function(name) return ROWS[name] and ROWS[name]() or volume_row(name:sub(8)) end,
            }, { name = LIST, height = list_height, content = rows:map(function(names) return #names * ROW end) }),
        },
    },
}
