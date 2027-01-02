-- The clock panel's system readings: the last hour in half minutes, recorded while the shell runs, what was moved
-- since the machine started, and the apps behind it.
--
-- The hour comes from the kernel's own counters, read once per half minute, so each point is a true average however
-- seldom it is read. `mantle.sysinfo` adds heat and graphics, and polls each second only while the panel shows.
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local app_usage = require("lib.app_usage")

local readings = {}

local SLOT = 30
-- An hour of them; one more stands for now.
readings.SLOTS = 120

---@class Moment
---@field at integer The half minute, in `SLOT`s since 1970.
---@field cpu? number 0 to 100, as `gpu` and `memory`.
---@field app? string What used the processor most, and its part of the whole.
---@field app_cpu? number
---@field temp? integer The hottest of it.
---@field gpu? number
---@field gpu_temp? integer
---@field memory? number
---@field holder? string What held the most memory, and how much.
---@field held? number
---@field down? number Bytes a second.
---@field up? number

-- Oldest first. `state`, so a reload keeps it.
---@type StateSignal<Moment[]>
readings.hour = state("sysinfo_hour", {})

local showing = ui_state.panel_showing("notifications")
-- On battery the graphics are only read while the panel shows, since asking can wake a card that sleeps.
local on_mains = mantle.power:map(function(power) return not power.on_battery end, true)

-- ## Memory
-- `ram_percent` alone cannot split cache from what apps hold.
readings.memory = state("sysinfo_memory", { total = 0, available = 0, swap_total = 0, swap_free = 0 })
local function read_memory(on_done)
    file.read("/proc/meminfo", function(text)
        if text then
            local function bytes(field) return (tonumber(text:match(field .. ":%s+(%d+)")) or 0) * 1024 end
            readings.memory:set({
                total = bytes("MemTotal"),
                available = bytes("MemAvailable"),
                swap_total = bytes("SwapTotal"),
                swap_free = bytes("SwapFree"),
            })
        end
        if on_done then on_done() end
    end)
end

-- ## Network
-- Only the connection the internet is on: `mantle.sysinfo` adds up every interface, so what goes through a VPN counts
-- twice. `down` and `up` go on over a change of connection; the first one counts from the machine's start.
readings.traffic = state("sysinfo_traffic", { time = 0, rx = 0, tx = 0, down = 0, up = 0, down_rate = 0, up_rate = 0 })

-- The default route with the lowest metric.
local function online_interface(routes)
    local found, least
    for name, destination, metric, mask in (routes or ""):gmatch(
        "(%S+)%s+(%x+)%s+%x+%s+%x+%s+%d+%s+%d+%s+(%d+)%s+(%x+)[^\n]*") do
        metric = tonumber(metric)
        if destination == "00000000" and mask == "00000000" and (not least or metric < least) then
            found, least = name, metric
        end
    end
    return found
end

-- Two readings at once can end in the other order, which would look like a counter that started again.
local asked, answered = 0, 0
local function read_traffic(on_done)
    asked = asked + 1
    local turn = asked
    file.read("/proc/net/route", function(routes)
        file.read("/proc/net/dev", function(text)
            if turn < answered then
                if on_done then on_done() end
                return
            end
            answered = turn
            local name = online_interface(routes)
            local was, now = readings.traffic:get(), mantle.clock:now()
            local next_reading = {
                name = name or was.name,
                time = now,
                rx = was.rx,
                tx = was.tx,
                down = was.down,
                up = was.up,
                down_rate = 0,
                up_rate = 0
            }
            for interface, numbers in (text or ""):gmatch("(%S+):%s*([%d ]+)") do
                if interface == name then
                    local rx, tx = numbers:match("^(%d+)" .. ("%s+%d+"):rep(7) .. "%s+(%d+)")
                    rx, tx = tonumber(rx) or 0, tonumber(tx) or 0
                    next_reading.rx, next_reading.tx = rx, tx
                    if was.name == nil then
                        next_reading.down, next_reading.up = rx, tx
                    elseif was.name == name then
                        -- A card that was plugged in again counts from zero.
                        local down, up = rx - was.rx, tx - was.tx
                        if down < 0 or up < 0 then down, up = rx, tx end
                        local seconds = math.max(0.5, now - was.time)
                        next_reading.down, next_reading.up = was.down + down, was.up + up
                        next_reading.down_rate, next_reading.up_rate = down / seconds, up / seconds
                    end
                end
            end
            readings.traffic:set(next_reading)
            if on_done then on_done() end
        end)
    end)
end

-- ## Drives
-- Read and written since the machine started, over the drives with something mounted.
readings.drives = state("sysinfo_drives", { read = 0, written = 0 })
local SECTOR = 512
local function read_drives()
    local sysinfo = mantle.sysinfo:get()
    if not sysinfo then return end
    file.read("/proc/diskstats", function(text)
        local total = { read = 0, written = 0 }
        for name, sectors, out in (text or ""):gmatch("%d+%s+%d+%s+(%S+)%s+%d+%s+%d+%s+(%d+)%s+%d+%s+%d+%s+%d+%s+(%d+)[^\n]*") do
            if util.find(sysinfo.disks, function(disk) return disk.name == name end) then
                total.read, total.written = total.read + sectors * SECTOR, total.written + out * SECTOR
            end
        end
        readings.drives:set(total)
    end)
end

-- ## Apps
---@class AppsNow
---@field user? { name: string, amount: number } What uses the processor most, in percent of the whole.
---@field holders { name: string, amount: number }[] The two that hold the most memory.
---@field busiest? { name: string, amount: number } What used the processor most of all that still run.
---@type StateSignal<AppsNow>
readings.apps = state("sysinfo_apps", { holders = {} })
-- The last reading, to take the next from.
local before

-- Busy and whole time of the processor since the machine started, in ticks.
readings.processor = state("sysinfo_processor", { busy = 0, total = 0 })
local function read_processor(on_done)
    file.read("/proc/stat", function(text)
        local total, idle, index = 0, 0, 0
        for number in (text and text:match("^cpu%s+([%d ]+)") or ""):gmatch("%d+") do
            index = index + 1
            -- The last two are guests, which the first two hold already.
            if index <= 8 then total = total + tonumber(number) end
            if index == 4 or index == 5 then idle = idle + tonumber(number) end
        end
        if total > 0 then readings.processor:set({ busy = total - idle, total = total }) end
        if on_done then on_done() end
    end)
end

readings.threads = state("sysinfo_threads", 0)
if readings.threads:get() == 0 then
    file.read("/proc/cpuinfo", function(text)
        local _, count = (text or ""):gsub("processor%s*:", "")
        readings.threads:set(math.max(1, count))
    end)
end

local function part(microseconds, seconds)
    return microseconds / 1e4 / math.max(0.5, seconds) / math.max(1, readings.threads:get())
end

local function read_apps(on_done)
    app_usage.read(function(apps)
        local now = mantle.clock:now()
        if apps then
            local user = before and app_usage.top(apps, "cpu", before.apps)[1]
            readings.apps:set({
                user = user and { name = user.name, amount = part(user.amount, now - before.time) },
                holders = app_usage.top(apps, "memory"),
                busiest = app_usage.top(apps, "cpu")[1],
            })
            before = { apps = apps, time = now }
        end
        if on_done then on_done(apps) end
    end)
end

-- What holds the graphics memory, which only NVIDIA's own tool says. "" without it.
readings.graphics_holder = state("sysinfo_graphics_holder", { name = "", amount = 0 })
function readings.read_graphics_holder()
    process.capture("sh", { "-c", "command -v nvidia-smi >/dev/null && nvidia-smi pmon -c 1 -s m" }, function(text)
        local most = { name = "", amount = 0 }
        for megabytes, command in (text or ""):gmatch("\n%s*%d+%s+%d+%s+%S+%s+(%d+)%s+%S+%s+(%S+)") do
            local amount = tonumber(megabytes) * 1024 * 1024
            if amount > most.amount then most = { name = app_usage.name(command), amount = amount } end
        end
        readings.graphics_holder:set(most)
    end)
end

-- ## The hour
-- Heat and graphics over the running half minute, looked at each second.
local heat, graphics
-- When polling of the graphics began. What is there before its first answer is the last reading, however old.
local polled_from
local function watch(sysinfo)
    if not sysinfo then return end
    heat = math.max(heat or 0, table.unpack(sysinfo.temp_cores or {}))
    local gpu = polled_from and mantle.clock:now() - polled_from >= 2 and sysinfo.gpu
    if gpu then
        graphics = graphics or { sum = 0, count = 0, temp = 0 }
        graphics.sum, graphics.count = graphics.sum + (gpu.util_percent or 0), graphics.count + 1
        graphics.temp = math.max(graphics.temp, gpu.temp or 0)
    end
end

-- The counters as the running half minute began.
local mark = state("sysinfo_mark", { time = 0 })
local mark_apps

local function record(at)
    local hot, drawn = heat, graphics
    heat, graphics = nil, nil
    local apps
    local waiting = 4
    local function done()
        waiting = waiting - 1
        if waiting > 0 then return end
        local was, now = mark:get(), mantle.clock:now()
        local cpu, traffic, memory = readings.processor:get(), readings.traffic:get(), readings.memory:get()
        mark:set({
            time = now,
            busy = cpu.busy,
            total = cpu.total,
            down = traffic.down,
            up = traffic.up,
            online = traffic
                .name ~= nil
        })
        local apps_before = mark_apps
        mark_apps = apps
        if was.time == 0 then return end
        local seconds = math.max(1, now - was.time)
        local user = apps and apps_before and app_usage.top(apps, "cpu", apps_before)[1]
        local holder = apps and app_usage.top(apps, "memory")[1]
        ---@type Moment
        local moment = {
            at = at,
            cpu = (cpu.busy - was.busy) * 100 / math.max(1, cpu.total - was.total),
            app = user and user.name,
            app_cpu = user and part(user.amount, seconds),
            temp = hot and hot > 0 and hot or nil,
            gpu = drawn and drawn.sum / drawn.count,
            gpu_temp = drawn and drawn.temp > 0 and drawn.temp or nil,
            memory = (memory.total - memory.available) * 100 / math.max(1, memory.total),
            holder = holder and holder.name,
            held = holder and holder.amount,
            -- The first connection brings all it moved since the machine started.
            down = was.online and (traffic.down - was.down) / seconds or nil,
            up = was.online and (traffic.up - was.up) / seconds or nil,
        }
        -- A clock set back leaves moments to come.
        local kept = util.filter(readings.hour:get(),
            function(one) return one.at > at - readings.SLOTS and one.at < at end)
        kept[#kept + 1] = moment
        readings.hour:set(kept)
    end
    read_processor(done)
    read_memory(done)
    read_traffic(done)
    read_apps(function(read)
        apps = read
        done()
    end)
end

---When the half minute `at` began.
function readings.time_of(at) return at * SLOT end

local last = state("sysinfo_slot", 0)
mantle.clock:on_change(function(system)
    if not system then return end
    watch(mantle.sysinfo:get())
    local at = system.time // SLOT
    if at ~= last:get() then
        last:set(at)
        -- The one that just ended.
        record(at - 1)
    elseif showing:get() then
        read_traffic()
        if system.time % 3 == 0 then
            read_apps()
            read_drives()
        end
    end
end)

local function sync_polling()
    local on = showing:get()
    local function every(seconds) return on and seconds or 0 end
    polled_from = (on or on_mains:get()) and (polled_from or mantle.clock:now()) or nil
    mantle.sysinfo:configure({
        cpu_interval = every(1),
        temp_interval = on and 1 or 10,
        gpu_interval = on and 1 or on_mains:get() and 10 or 0,
        io_interval = 0,
        net_interval = 0,
        ram_interval = every(5),
        disk_interval = every(30),
    })
end
showing:on_change(function(on)
    sync_polling()
    if on then
        read_memory()
        read_processor()
        read_traffic()
        read_apps()
        read_drives()
    end
end)
on_mains:on_change(sync_polling)
-- The first open asks before the drives are known.
mantle.sysinfo:map(function(sysinfo) return #sysinfo.disks end, 0)
    :on_change(function() if showing:get() then read_drives() end end)
sync_polling()

-- Since the last reading of it, which the panel asks for every five seconds.
mantle.sysinfo:map(function(sysinfo) return sysinfo.ram_percent * 1000 + sysinfo.swap_percent end, 0)
    :on_change(function() if showing:get() then read_memory() end end)

readings.started = state("sysinfo_started", 0)
if readings.started:get() == 0 then
    file.read("/proc/uptime", function(text)
        local seconds = text and tonumber(text:match("^([%d.]+)"))
        if seconds then readings.started:set(os.time() - math.floor(seconds)) end
    end)
end

return readings
