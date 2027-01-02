-- The clock panel's system view: the last hour of the processor, graphics, memory and network over one another, with
-- what each came to since the machine started, and how full the drives are. Under the pointer every line tells of that
-- moment instead. A click opens one graph for more, and the others make room.
local theme = require("config.theme")
local util = require("lib.util")
local icons = require("config.icons")
local store = require("lib.store")
local readings = require("lib.sysinfo")
local cell = require("components.cell")
local glyph = require("components.glyph")
local meter = require("components.meter")
local disclosure = require("lib.disclosure")
local clock_header = require("modules.bar.panels.clock_header")

local memory = readings.memory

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
                -- Rounded as its tile in the system view.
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

-- `short` stands in for a long name beside `word`.
local function gauge(name, percent, word, short)
    return {
        name = percent >= 90 and (short or name) .. " " .. word or name,
        value = percent .. "%",
        level = percent,
        tint = load_tint(percent),
    }
end

-- The meter runs from 30 to 105 degrees.
local function heat(name, celsius)
    local word = celsius >= 90 and "hot" or celsius >= 80 and "warm"
    return {
        name = word and name .. " " .. word or "Heat",
        value = celsius .. "°",
        level = (celsius - 30) / 0.75,
        tint = heat_tint(celsius),
    }
end

local UNREAD = util.map({ "CPU", "Memory", "Disk", "Heat" }, function(name)
    return { name = name, value = "--", level = 0 }
end)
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
        worst { gauge("CPU", sysinfo.cpu_percent, "busy"), gauge("GPU", gpu_of(sysinfo, "util_percent") or 0, "busy") },
        worst { gauge("Memory", sysinfo.ram_percent, "full"), gauge("Swap", sysinfo.swap_percent, "full") },
        fullest and gauge(disk, fullest.percent, "full", #disk > 8 and "Disk" or nil) or UNREAD[3],
        worst(util.concat(hottest > 0 and { heat("CPU", hottest) } or not graphics and { UNREAD[4] } or {},
            { graphics and heat("GPU", graphics) })),
    }
end, UNREAD)

-- One signal per property, so a tick only repaints what it changed.
local glance = {}
for index = 1, #UNREAD do
    local function field(name) return readings_now:map(function(all) return all[index][name] end) end
    glance[index] = { name = field("name"), value = field("value"), level = field("level"), tint = field("tint") }
end

-- ## Words
-- Three digits at most: "327 MiB", "17.1 GiB".
local function amount(bytes)
    local words = util.bytes(math.floor(bytes or 0))
    return (words:gsub("^(%d%d%d+)%.%d", "%1"):gsub("%.0 ", " "))
end
local function rate(bytes) return amount(bytes) .. "/s" end
local function percent(value) return string.format("%d%%", math.floor((value or 0) + 0.5)) end
local function fine(value) return value < 9.95 and string.format("%.1f%%", value) or percent(value) end

-- What is wrong, the worst first, as the title; false while all is well.
local trouble = computed({ mantle.sysinfo, memory, disk_volumes, readings.apps }, function(sysinfo, m, all, apps)
    local found
    local function add(rank, icon, words)
        if not found or rank > found.rank then found = { rank = rank, icon = icon, words = words } end
    end
    local function hot(name, celsius, by)
        if celsius >= 80 then
            add(celsius, icons.hot, name .. (celsius >= 90 and " hot" or " warm") .. (by or ""))
        end
    end
    local user, holder = apps.user, apps.holders[1]
    hot("CPU", peak(sysinfo.temp_cores), user and user.amount >= 20
        and string.format(", %s is using %s", user.name, percent(user.amount)))
    hot("Graphics", gpu_of(sysinfo, "temp") or 0)
    local used = m.total > 0 and (m.total - m.available) * 100 / m.total or 0
    if used >= 90 then
        add(used, icons.cpu, "Memory nearly full" .. (holder and ", " .. holder.name .. " holds the most" or ""))
    end
    each_volume(all, function(volume)
        if volume.percent >= 90 then add(volume.percent, icons.disk, volume.name .. " is nearly full") end
    end)
    return found or false
end, false)

-- ## The hour on show
-- One place for each half minute and one for now. `places` has only those that were recorded.
local PLACES = readings.SLOTS + 1
local hour = computed({ readings.hour, util.minute }, function(list, minute)
    local newest = list[#list] and list[#list].at or readings.time_of(0)
    -- The machine slept since: the recorder adds to it in a second.
    local now = math.max(newest, minute * 60 // readings.time_of(1) - 1)
    local out = { places = {}, first = PLACES, now = now, moments = {} }
    for _, moment in ipairs(list) do
        local place = moment.at - now + readings.SLOTS
        if place >= 1 and place < PLACES then
            out.places[place] = moment
            out.first = math.min(out.first, place)
            out.moments[#out.moments + 1] = moment
        end
    end
    return out
end)
local function when(now, place) return readings.time_of(now.now - readings.SLOTS + place) end

-- The highest `field` of the hour and when it was, or nil.
local function highest(now, field)
    local found
    for _, moment in ipairs(now.moments) do
        if moment[field] and (not found or moment[field] > found[field]) then found = moment end
    end
    return found and found[field], found and readings.time_of(found.at)
end

-- ## Sizes
local OUT = theme.spacing.lg
-- The graphs reach the panel's sides.
local WIDTH = theme.notification_panel_width
local LINE = theme.line_height(theme.font.sm)
local SMALL = theme.line_height(theme.font.xs)
local DRIVES = theme.spacing.md + LINE + SMALL * 2 + theme.meter_height + theme.spacing.xs * 3
local GRAPHS = theme.clock_view_height - theme.control.md - theme.spacing.sm - SMALL - DRIVES
-- Between a graph and the next one's words, which also lie as far from their own graph.
local GAP = theme.spacing.xs
-- One that made room.
local CLOSED = LINE + GAP * 2 + theme.spacing.md
-- The opened one's four values.
local DETAILS = LINE + SMALL + GAP

local has_gpu = mantle.sysinfo:map(function(sysinfo) return sysinfo.gpu ~= nil end, false)
local lanes_count = has_gpu:map(function(on) return on and 4 or 3 end)
local opened = disclosure.state("sysinfo_open", "")
-- While the graphs change size their dots go along; else they stay under the pointer.
local folding = state("sysinfo_folding", false)
if folding:get() then folding:set(false) end
local fold_timer
local function toggle(name)
    opened:set(opened:get() == name and "" or name)
    folding:set(true)
    if fold_timer then fold_timer:cancel() end
    fold_timer = timer(theme.motion.resize.duration, function() folding:set(false) end)
    if opened:get() == "gpu" then readings.read_graphics_holder() end
end

-- As much as all of them closed, so the panel keeps its height.
local function opened_height(count) return GRAPHS - GRAPHS % count - CLOSED * (count - 1) end
local function lane_height(name)
    return computed({ opened, lanes_count }, function(open, count)
        return open == "" and GRAPHS // count or open == name and opened_height(count) or CLOSED
    end)
end

-- ## Pointer
local at = pointer("sysinfo-hour")
-- The place under it, or 0. Before the first recorded one it stays on that.
local read = computed({ at, hour }, function(point, now)
    if not point then return 0 end
    local place = math.floor(point.x / WIDTH * (PLACES - 1) + 1.5)
    if place >= PLACES then return PLACES end
    place = math.max(place, now.first)
    -- Asleep then: the next one that was recorded.
    while place < PLACES and not now.places[place] do place = place + 1 end
    return place
end)
local reading = read:map(function(place) return place > 0 end)
local function x_of(place) return (place - 1) / (PLACES - 1) * WIDTH end

-- ## Lanes
---@class Lane
---@field id string
---@field name string
---@field field string Of a `Moment`.
---@field now Signal<number> Its reading now.
---@field top Signal<number> The value at the top of the graph.
---@field second? { field: string, now: Signal<number> } A thin line with it.
---@field show fun(value: number): string
---@field rest Signal<string> What it says while the pointer is elsewhere.
---@field told fun(moment: Moment): string The same of a moment.
---@field tint? Signal<Color?> The words' colour once a reading is past its threshold.
---@field details Signal<{ [1]: string, [2]: string }[]> Four values and what they are.

-- Cool to warm by height, as the weather's curve, and blue up to where a reading is nothing to look at.
local function ink(lane)
    return lane.second and theme.TEAL
        or { gradient = "linear", stops = { { 0.05, theme.PEACH }, { 0.25, theme.YELLOW }, { 0.5, theme.BLUE } } }
end
local MORPH = { commands = theme.motion.resize }

-- `closed` draws each stretch down to the floor. A stretch ends where the machine slept.
local function curve(now, field, live, top, height, closed)
    local commands = {}
    local inset = theme.border_width_medium
    local first, last
    local function add(op, x, y) commands[#commands + 1] = { op = op, points = { x, y } } end
    local function finish()
        if not (closed and first) then return end
        add("L", x_of(last), height)
        add("L", x_of(first), height)
        commands[#commands + 1] = { op = "Z", points = {} }
    end
    for place = now.first, PLACES do
        local moment = now.places[place]
        local value
        if place == PLACES then value = live elseif moment then value = moment[field] end
        if value then
            local joined = last and place - last <= 2
            if not joined then
                finish()
                first = place
            end
            add(joined and "L" or "M", x_of(place),
                height - inset - (height - inset * 2) * math.max(0, math.min(1, value / top)))
            last = place
        end
    end
    finish()
    return commands
end

local DOT = theme.spacing.sm
---@param lane Lane
local function graph(lane)
    local height = lane_height(lane.id)
    local hovered = hover("sysinfo-lane-" .. lane.id)
    local open = util.is(opened, lane.id)
    local plot = computed({ height, open }, function(tall, on)
        return tall - LINE - GAP * 2 - (on and DETAILS or 0)
    end)
    local function line(field, live, closed)
        return computed({ hour, live, lane.top, plot }, function(now, value, top, tall)
            return curve(now, field, value, top, tall, closed)
        end)
    end
    local moment = computed({ hour, read }, function(now, place) return now.places[place] or false end)
    local value = computed({ moment, lane.now }, function(then_, now)
        if then_ then return then_[lane.field] or false end
        return now
    end)
    local calm = lane.tint or opened:map(function() return nil end)
    local function tint(rest)
        return computed({ calm, moment }, function(own, then_) return not then_ and own or rest end)
    end
    local colour = ink(lane)
    local spot = computed({ read, value, lane.top, plot }, function(place, now, top, tall)
        local inset = theme.border_width_medium
        return {
            x = x_of(math.max(1, place)) - DOT / 2,
            y = tall - inset - (tall - inset * 2) * math.max(0, math.min(1, (now or 0) / top)) - DOT / 2,
        }
    end)
    return rect {
        id = "sysinfo-lane-" .. lane.id,
        width = "fill",
        height = height,
        clip = "box",
        hover = hovered,
        background = util.choose(hovered, theme.with_opacity(theme.FG, 0.04), theme.CLEAR),
        animate = { height = theme.motion.resize, background = theme.motion.hover },
        on_click = util.on_left(function() toggle(lane.id) end),
        children = {
            rect {
                width = "fill",
                height = plot,
                margin = { top = LINE + GAP },
                animate = { height = theme.motion.resize },
                children = {
                    rect { width = "fill", height = "fill", opacity = 0.16, children = {
                        path { width = "fill", height = "fill", fill = colour, animate = MORPH,
                            commands = line(lane.field, lane.now, true) },
                    } },
                    lane.second and path { width = "fill", height = "fill", stroke = theme.with_opacity(theme.FG, theme.opacity.disabled),
                        stroke_width = theme.border_width, stroke_join = "round", animate = MORPH,
                        commands = line(lane.second.field, lane.second.now) } or rect {},
                    path { width = "fill", height = "fill", stroke = colour, stroke_width = theme.border_width_medium,
                        stroke_join = "round", animate = MORPH, commands = line(lane.field, lane.now) },
                    rect {
                        width = theme.border_width,
                        height = "fill",
                        visible = reading,
                        background = theme.with_opacity(theme.FG, theme.opacity.medium),
                        translate = read:map(function(place) return { x = x_of(math.max(1, place)), y = 0 } end),
                    },
                    rect {
                        width = DOT,
                        height = DOT,
                        radius = DOT / 2,
                        background = theme.FG,
                        visible = computed({ reading, value }, function(on, now) return on and now ~= false end),
                        translate = spot,
                        animate = util.choose(folding, { translate = theme.motion.resize }, {}),
                    },
                },
            },
            row {
                width = "fill",
                spacing = theme.spacing.sm,
                padding = { left = OUT, right = OUT, top = GAP / 2 },
                children = {
                    cell(lane.name, tint(theme.FG), theme.font.sm, { bold = true }),
                    cell(computed({ lane.rest, moment }, function(rest, then_)
                        return then_ and lane.told(then_) or rest
                    end), tint(theme.DIM), theme.font.sm, { width = "fill" }),
                    cell(value:map(function(now) return now and lane.show(now) or "--" end), tint(theme.FG), theme.font.sm, { bold = true }),
                },
            },
            row {
                width = "fill",
                -- Where they stand once it is open, so the edge of a closing one goes over them.
                margin = { top = lanes_count:map(function(count) return opened_height(count) - DETAILS - GAP end) },
                padding = { left = OUT, right = OUT },
                opacity = util.choose(open, 1, 0),
                animate = { opacity = theme.motion.hover },
                children = util.map({ 1, 2, 3, 4 }, function(index)
                    local side = index == 1 and "start" or index == 4 and "end" or "center"
                    local fact = lane.details:map(function(all) return all[index] or { "", "" } end)
                    return column { width = "fill", children = {
                        cell(fact:map(function(one) return one[1] end), theme.FG, theme.font.sm,
                            { bold = true, width = "fill", align = side }),
                        cell(fact:map(function(one) return one[2] end), theme.DIM, theme.font.xs,
                            { width = "fill", align = side }),
                    } }
                end),
            },
        },
    }
end

local function peak_of(now, field, show, full, word)
    local value, time = highest(now, field)
    return value and { show(value), word .. ", " .. util.time(time, full) } or { "--", word }
end
local function degrees(celsius) return string.format("%d°", celsius) end
local WHOLE = opened:map(function() return 100 end)

local heat_now = mantle.sysinfo:map(function(sysinfo) return peak(sysinfo.temp_cores) end, 0)
local cpu_now = mantle.sysinfo:map(function(sysinfo) return sysinfo.cpu_percent end, 0)
local average = readings.processor:map(function(all) return all.busy * 100 / math.max(1, all.total) end)
local cpu = {
    id = "cpu",
    name = "CPU",
    field = "cpu",
    now = cpu_now,
    top = WHOLE,
    show = percent,
    rest = computed({ heat_now, average, readings.apps }, function(celsius, mean, apps)
        local heat = celsius > 0 and celsius .. "°" or nil
        -- One that keeps it busy is worth more than the average.
        if apps.user and apps.user.amount >= 10 then
            return string.format("%s is using %s", apps.user.name, percent(apps.user.amount)) ..
                (heat and ", " .. heat or "")
        end
        return percent(mean) .. " on average since start" .. (heat and ", " .. heat or "")
    end),
    told = function(moment)
        local words = {}
        if moment.app then words[1] = moment.app .. " " .. fine(moment.app_cpu) end
        if moment.temp then words[#words + 1] = degrees(moment.temp) end
        return table.concat(words, ", ")
    end,
    tint = computed({ heat_now, cpu_now }, function(celsius, load) return heat_tint(celsius) or load_tint(load) end),
    details = computed({ hour, average, readings.apps, store.clock_24h }, function(now, mean, apps, full)
        return {
            { percent(mean),                              "Since start" },
            peak_of(now, "cpu", percent, full, "Peak"),
            peak_of(now, "temp", degrees, full, "Hottest"),
            { apps.busiest and apps.busiest.name or "--", "Busiest app" },
        }
    end),
}

local gpu_heat = mantle.sysinfo:map(function(sysinfo) return gpu_of(sysinfo, "temp") or 0 end, 0)
local gpu_now = mantle.sysinfo:map(function(sysinfo) return gpu_of(sysinfo, "util_percent") or 0 end, 0)
local gpu_name = mantle.sysinfo:map(function(sysinfo)
    local name = gpu_of(sysinfo, "name") or ""
    return (name:match("%((.-)%)") or name):gsub("%s*Graphics", ""):gsub("^NVIDIA ", ""):gsub("^GeForce ", "")
end, "")
local gpu = {
    id = "gpu",
    name = "Graphics",
    field = "gpu",
    now = gpu_now,
    top = WHOLE,
    show = percent,
    rest = computed({ mantle.sysinfo, shared_gpu, gpu_name, gpu_heat }, function(sysinfo, shared, name, celsius)
        local used, total = gpu_of(sysinfo, "mem_used"), gpu_of(sysinfo, "mem_total")
        local words = used and total and not shared
            and string.format("%s of %s in use", amount(used), amount(total)) or name
        return celsius > 0 and words .. ", " .. degrees(celsius) or words
    end, ""),
    told = function(moment) return moment.gpu_temp and degrees(moment.gpu_temp) or "" end,
    tint = computed({ gpu_heat, gpu_now }, function(celsius, load) return heat_tint(celsius) or load_tint(load) end),
    details = computed({ hour, mantle.sysinfo, readings.graphics_holder, gpu_name, store.clock_24h },
        function(now, sysinfo, holder, name, full)
            local used = gpu_of(sysinfo, "mem_used")
            local sum, count = 0, 0
            for _, moment in ipairs(now.moments) do
                if moment.gpu then sum, count = sum + moment.gpu, count + 1 end
            end
            local mean = count > 0 and sum / count
            return {
                used and { amount(used), "Memory in use" } or { name, "Card" },
                peak_of(now, "gpu", percent, full, "Peak"),
                -- Graphics inside the processor have no heat of their own.
                highest(now, "gpu_temp") and peak_of(now, "gpu_temp", degrees, full, "Hottest")
                or { mean and percent(mean) or "--", "Average this hour" },
                holder.name ~= "" and { holder.name, "Holds " .. amount(holder.amount) }
                or used and { name, "Card" } or nil,
            }
        end, {}),
}

local memory_now = memory:map(function(m) return m.total > 0 and (m.total - m.available) * 100 / m.total or 0 end)
local ram = {
    id = "memory",
    name = "Memory",
    field = "memory",
    now = memory_now,
    top = WHOLE,
    show = percent,
    rest = computed({ memory, readings.apps }, function(m, apps)
        local holder = apps.holders[1]
        return amount(m.available) .. " free" ..
            (holder and string.format(", %s holds %s", holder.name, amount(holder.amount)) or "")
    end),
    told = function(moment) return moment.holder and moment.holder .. " held " .. amount(moment.held) or "" end,
    tint = memory_now:map(load_tint),
    details = computed({ hour, memory, readings.apps, store.clock_24h }, function(now, m, apps, full)
        local function holder(index)
            local one = apps.holders[index]
            return one and { amount(one.amount), one.name } or { "--", "" }
        end
        return {
            holder(1),
            holder(2),
            peak_of(now, "memory", percent, full, "Peak"),
            m.swap_total > 0 and { amount(m.swap_total - m.swap_free), "Swap in use" } or { amount(m.total), "In all" },
        }
    end),
}

local traffic = readings.traffic
local down_now = traffic:map(function(t) return t.down_rate end)
local up_now = traffic:map(function(t) return t.up_rate end)
-- A quiet hour stays flat.
local LEAST = 1024 * 1024
local network = {
    id = "network",
    name = "Network",
    field = "down",
    now = down_now,
    second = { field = "up", now = up_now },
    top = computed({ hour, down_now, up_now }, function(now, down, up)
        return math.max(LEAST, highest(now, "down") or 0, highest(now, "up") or 0, down, up) * 1.1
    end),
    show = function(value) return "↓ " .. rate(value) end,
    rest = traffic:map(function(t) return string.format("%s down, %s up since start", amount(t.down), amount(t.up)) end),
    told = function(moment) return moment.up and "↑ " .. rate(moment.up) or "" end,
    details = computed({ hour, traffic, store.clock_24h }, function(now, t, full)
        local sum = 0
        for _, moment in ipairs(now.moments) do sum = sum + (moment.down or 0) * readings.time_of(1) end
        return {
            { amount(t.down), "Down since start" },
            { amount(t.up),   "Up since start" },
            peak_of(now, "down", rate, full, "Fastest"),
            { amount(sum), "Down this hour" },
        }
    end),
}

local cpu_lane, gpu_lane, memory_lane, network_lane = graph(cpu), graph(gpu), graph(ram), graph(network)
local lanes = column {
    width = "fill",
    children = has_gpu:map(function(on)
        return on and { cpu_lane, gpu_lane, memory_lane, network_lane } or { cpu_lane, memory_lane, network_lane }
    end),
}

-- ## The times under them
local PILL = theme.spacing.xl * 2 + theme.spacing.sm
local function pill_x(place)
    return math.max(theme.spacing.sm, math.min(WIDTH - PILL - theme.spacing.sm, x_of(math.max(1, place)) - PILL / 2))
end
-- Gives way to the pill. `from` and `to` are the label's ends.
local function clear_of(from, to)
    return read:map(function(place)
        local x = pill_x(place)
        return place == 0 or x > to or x + PILL < from
    end)
end
local function faint(from, to) return util.choose(clear_of(from, to), theme.DIM, theme.with_opacity(theme.DIM, 0)) end
-- The recording began inside the hour, far enough from its start to say when.
local LATE = PLACES // 3
local axis = rect {
    width = "fill",
    height = SMALL,
    children = util.concat({
        cell(computed({ hour, store.clock_24h }, function(now, full)
            return now.first > LATE and
                (now.first < PLACES and "Recording since " .. util.time(when(now, now.first), full)
                    or "Recording starts now") or "1 h ago"
        end), faint(OUT, OUT * 4), theme.font.xs),
        cell("now", faint(WIDTH - OUT * 3, WIDTH), theme.font.xs, { align = "end" }),
        rect {
            width = PILL,
            height = SMALL,
            radius = SMALL / 2,
            visible = reading,
            background = theme.FILL_HOVER,
            translate = read:map(function(place) return { x = pill_x(place), y = 0 } end),
            children = { cell(computed({ read, hour, store.clock_24h }, function(place, now, full)
                return place >= PLACES and "now" or place > 0 and util.time(when(now, place), full) or ""
            end), theme.FG, theme.font.xs, { bold = true, width = "fill", align = "center" }) },
        },
    }, util.map({ 1, 2, 3 }, function(index)
        local place = index * readings.SLOTS / 4 + 1
        local middle, half = x_of(place), OUT * 2
        return rect {
            width = half * 2,
            translate = { x = middle - half, y = 0 },
            visible = hour:map(function(now) return now.first <= LATE or place >= now.first end),
            children = { cell(computed({ hour, store.clock_24h }, function(now, full)
                return util.time(when(now, place), full)
            end), faint(middle - half, middle + half), theme.font.xs, { width = "fill", align = "center" }) },
        }
    end)),
}
axis.children[1].margin = { left = OUT }
axis.children[2].margin = { right = OUT }

-- ## Drives
local MOST = 5
local pointed = state("sysinfo_drive", "")
-- The fullest first. Names only, so a tile outlasts a reading.
local drive_names = disk_volumes:map(function(all)
    local found = {}
    each_volume(all, function(volume) found[#found + 1] = volume end)
    table.sort(found, function(a, b)
        return a.percent > b.percent or a.percent == b.percent and a.mounts < b.mounts
    end)
    return util.map({ table.unpack(found, 1, MOST) }, function(volume) return volume.mounts end)
end)
local function volume_of(mounts)
    return disk_volumes:map(function(all)
        local found = { name = mounts, used = 0, total = 0, percent = 0 }
        each_volume(all, function(volume) if volume.mounts == mounts then found = volume end end)
        return found
    end)
end
local function drive_tile(mounts)
    local volume = volume_of(mounts)
    local hovered = hover("sysinfo-drive-" .. mounts)
    local tint = volume:map(function(one) return load_tint(one.percent) end)
    local function word(rest) return tint:map(function(own) return own or rest end) end
    return column {
        id = "sysinfo-drive-" .. mounts,
        width = "fill",
        padding = { left = theme.spacing.sm, right = theme.spacing.sm, top = GAP / 2, bottom = GAP / 2 },
        spacing = GAP / 2,
        radius = theme.radius.sm,
        hover = hovered,
        on_hover = util.track_hover(pointed, mounts),
        background = util.choose(hovered, theme.FILL, theme.CLEAR),
        animate = { background = theme.motion.hover },
        children = {
            cell(volume:map(function(one) return one.name end), word(theme.FG), theme.font.xs, { width = "fill" }),
            rect { width = "fill", height = theme.meter_height, children = {
                meter(volume:map(function(one) return one.percent end), word(theme.FG)),
            } },
            cell(volume:map(function(one) return one.percent .. "%" end), word(theme.DIM), theme.font.xs,
                { width = "fill" }),
        },
    }
end
local drives = column {
    width = "fill",
    padding = { top = theme.spacing.md },
    spacing = GAP / 2,
    visible = drive_names:map(function(names) return #names > 0 end),
    children = {
        row { width = "fill", spacing = theme.spacing.sm, children = {
            cell("Drives", theme.FG, theme.font.sm, { bold = true }),
            cell(computed({ pointed, disk_volumes, readings.drives }, function(mounts, all, moved)
                local found
                each_volume(all, function(volume) if volume.mounts == mounts then found = volume end end)
                return found and
                    string.format("%s free of %s on %s", amount(found.total - found.used), amount(found.total),
                        found.name)
                    or string.format("%s read, %s written since start", amount(moved.read), amount(moved.written))
            end, ""), theme.DIM, theme.font.sm, { width = "fill" }),
        } },
        row {
            width = "fill",
            homogeneous = true,
            margin = { left = -theme.spacing.sm, right = -theme.spacing.sm },
            children = drive_names:map(function(names) return util.map(names, drive_tile) end),
        },
    },
}

-- ## View
local header = clock_header("system", trouble:map(function(found) return found and found.words or "All calm" end), {},
    cell(computed({ readings.started, util.minute }, function(started, minute)
        return started > 0 and "up " .. util.duration(minute * 60 - started):gsub(" 0 [hm]$", "") or ""
    end), theme.DIM, theme.font.sm))
table.insert(header.children, 1,
    glyph(trouble:map(function(found) return found and found.icon or icons.check_circle end),
        trouble:map(function(found) return found and (found.rank >= 90 and theme.RED or theme.PEACH) or theme.GREEN end),
        theme.icon.lg,
        { align_v = "center", font_variations = theme.symbol_axes.filled }))

return {
    glance = glance,
    view = column {
        width = "fill",
        children = {
            header,
            column {
                width = "fill",
                margin = { left = -OUT, right = -OUT },
                pointer = at,
                children = { lanes, axis },
            },
            drives,
        },
    },
}
