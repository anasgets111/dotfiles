-- The clock panel's system readings: the pollers and their last minute, boot time, memory and core count.
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local notification_state = require("lib.notification_state")

local readings = {}

-- The last minute of every activity reading, oldest first, keyed `cpu`, `temp`, `gpu`, `rx`, `tx`,
-- `read:<disk>` and `write:<disk>`, one a second. The pollers run only while the panel shows, so it starts
-- empty on every open.
readings.SAMPLES = 61
readings.history = state("sysinfo_history", {})

local function sample()
    local sysinfo = mantle.sysinfo:get()
    if not sysinfo then return end
    local was, now = readings.history:get(), {}
    local function add(key, value)
        local list = was[key] or {}
        local kept = { table.unpack(list, math.max(1, #list - readings.SAMPLES + 2)) }
        kept[#kept + 1] = value or 0
        now[key] = kept
    end
    add("cpu", sysinfo.cpu_percent)
    add("temp", math.max(0, table.unpack(sysinfo.temp_cores or {})))
    add("gpu", sysinfo.gpu and sysinfo.gpu.util_percent)
    add("rx", sysinfo.net_rx_bytes_sec)
    add("tx", sysinfo.net_tx_bytes_sec)
    for _, disk in ipairs(sysinfo.disks or {}) do
        add("read:" .. disk.name, disk.read_bytes_sec)
        add("write:" .. disk.name, disk.write_bytes_sec)
    end
    readings.history:set(now)
end

-- Only the clock panel reads `sysinfo`, so the pollers run only while the notifications panel shows.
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
    -- An empty history is a fresh open, whose rates are the last open's for up to two seconds.
    local stale = next(readings.history:get()) == nil and 2 or 0
    sampler = on and interval(1000, function()
        if stale > 0 then stale = stale - 1 else sample() end
    end) or nil
end
local notifications_showing = ui_state.panel_showing("notifications")
notifications_showing:on_change(function(on)
    -- Not on the way out, where the graphs still show.
    if on then readings.history:set({}) end
    sync_polling(on)
end)
sync_polling(notifications_showing:get())

readings.boot = state("sysinfo_boot", { started = 0 })
if readings.boot:get().started == 0 then
    file.read("/proc/uptime", function(text)
        local seconds = text and tonumber(text:match("^([%d.]+)"))
        if seconds then readings.boot:set(util.with(readings.boot:get(), "started", os.time() - math.floor(seconds))) end
    end)
end
if not readings.boot:get().duration then
    process.capture("systemd-analyze", { "time" }, function(text)
        local total = text and text:match("=%s*(.-)%s*\n")
        local seconds = total and tonumber(total:match("^([%d.]+)s$"))
        if total then
            readings.boot:set(util.with(readings.boot:get(), "duration",
                seconds and string.format("%.1f s", seconds) or total))
        end
    end)
end

-- `ram_percent` alone cannot split cache from what apps hold, so the detail reads `/proc/meminfo`
-- while it shows, on each memory or swap change.
readings.memory = state("sysinfo_memory", { total = 0, available = 0, free = 0, swap_total = 0, swap_free = 0 })
local function read_memory(key)
    if not key then return end
    file.read("/proc/meminfo", function(text)
        if not text then return end
        local function bytes(field) return (tonumber(text:match(field .. ":%s+(%d+)")) or 0) * 1024 end
        readings.memory:set({
            total = bytes("MemTotal"),
            available = bytes("MemAvailable"),
            free = bytes("MemFree"),
            swap_total = bytes("SwapTotal"),
            swap_free = bytes("SwapFree"),
        })
    end)
end
local memory_key = computed({ notification_state.view, notifications_showing, mantle.sysinfo },
    function(view, showing, sysinfo)
        return view == "system" and showing and string.format("%d:%d", sysinfo.ram_percent, sysinfo.swap_percent) or
            false
    end, false)
memory_key:on_change(read_memory)
read_memory(memory_key:get())

readings.core_count = state("sysinfo_core_count", 0)
if readings.core_count:get() == 0 then
    file.read("/proc/cpuinfo", function(text)
        local count = text and tonumber(text:match("cpu cores%s*:%s*(%d+)"))
        if count then readings.core_count:set(count) end
    end)
end

return readings
