-- The clock panel's system section: a row, four meters always in view, and the detail it opens. It
-- lives under `indicators/` but only `modules/bar/panels/notification_history.lua` uses it.
local theme = require("config.theme")
local icons = require("config.icons")
local util = require("lib.util")
local ui_state = require("lib.ui_state")
local notification_state = require("lib.notification_state")
local cell = require("components.cell")
local glyph = require("components.glyph")
local meter = require("components.meter")
local panel_row = require("components.panel_row")
local reveal = require("components.reveal")
local section_header = require("components.section_header")

-- This is the only module reading `sysinfo`, so its pollers run only while the notifications panel shows.
local function sync_polling(on)
    local function every(seconds) return on and seconds or 0 end
    mantle.sysinfo:configure({
        cpu_interval = every(2),
        ram_interval = every(5),
        temp_interval = every(5),
        gpu_interval = every(2),
        disk_interval = every(30),
        net_interval = every(1),
    })
end
local notifications_showing = ui_state.panel_showing("notifications")
notifications_showing:on_change(sync_polling)
sync_polling(notifications_showing:get())

local boot = state("sysinfo_boot", { started = 0, duration = "" })
if boot:get().started == 0 then
    file.read("/proc/uptime", function(text)
        local seconds = text and tonumber(text:match("^([%d.]+)"))
        if seconds then boot:set(util.with(boot:get(), "started", os.time() - math.floor(seconds))) end
    end)
end
if boot:get().duration == "" then
    process.capture("systemd-analyze", { "time" }, function(text)
        local duration = text and text:match("=%s*([^%s]+)")
        if duration then boot:set(util.with(boot:get(), "duration", duration)) end
    end)
end

local function rate(bytes)
    return util.bytes(bytes or 0) .. "/s"
end

-- Quiet until it matters: the accent, then peach and red as a reading climbs.
local function load_tint(percent)
    return percent >= 90 and theme.RED or percent >= 75 and theme.PEACH or nil
end

local function heat_tint(celsius)
    return celsius >= 90 and theme.RED or celsius >= 80 and theme.PEACH or nil
end

local function gpu_of(sysinfo, field)
    return sysinfo and sysinfo.gpu and sysinfo.gpu[field]
end

-- A btrfs root and its `/home` report the same filesystem, so equal partitions on one device merge.
local function volumes(disk)
    local out, seen = {}, {}
    for _, partition in ipairs(disk.partitions) do
        local key = string.format("%d:%d", partition.used_bytes, partition.total_bytes)
        local mount = partition.mount_point
        if seen[key] then
            seen[key].mounts[#seen[key].mounts + 1] = mount
            table.sort(seen[key].mounts)
        else
            seen[key] = {
                mounts = { mount },
                percent = partition.percent,
                used = partition.used_bytes,
                total = partition.total_bytes
            }
            out[#out + 1] = seen[key]
        end
    end
    return out
end

-- Plain data, derived once: a network tick leaves it equal, so the disk readers wait for a disk push.
local disk_volumes = mantle.sysinfo:map(function(sysinfo)
    local out = {}
    for _, disk in ipairs(sysinfo and sysinfo.disks or {}) do
        out[#out + 1] = { name = disk.name, volumes = volumes(disk) }
    end
    return out
end, {})

-- The meters' disk: the fullest volume, named by a mount other than `/` when it has one.
local function fullest(all)
    local best
    for _, disk in ipairs(all) do
        for _, volume in ipairs(disk.volumes) do
            if not best or volume.percent > best.percent then best = volume end
        end
    end
    return best
end

local function mount_name(volume)
    local mount = util.find(volume.mounts, function(path) return path ~= "/" end)
    return mount and (mount:match("[^/]+$") or mount) or "Root"
end

---@param icon string
---@param read fun(sysinfo: table): string, integer, string, Color?
---@param source? Signal What `read` reads. Default `mantle.sysinfo`.
local function gauge(icon, read, source)
    local reading = (source or mantle.sysinfo):map(function(sysinfo)
        local label, percent, detail, detail_tint = read(sysinfo)
        return {
            label = label,
            percent = percent,
            detail = detail,
            detail_tint = detail_tint,
            tint = load_tint(percent)
        }
    end, { label = "", percent = 0, detail = "" })
    local tint = reading:map(function(r) return r.tint or theme.ACCENT end)
    return column {
        width = "fill",
        spacing = theme.spacing.xs,
        children = {
            row {
                width = "fill",
                align_v = "center",
                spacing = theme.spacing.xs,
                children = {
                    glyph(icon, reading:map(function(r) return r.tint or theme.DIM end), theme.icon.sm,
                        { align_v = "center" }),
                    cell(reading:map(function(r) return r.label end), theme.DIM, theme.font.xs,
                        { width = "fill", align_v = "center" }),
                    cell(util.bold(reading:map(function(r) return string.format("%d%%", r.percent) end)),
                        reading:map(function(r) return r.tint or theme.FG end), theme.font.sm, { align_v = "center" }),
                },
            },
            meter(reading, function(r) return r.percent end, tint, theme.spacing.xs),
            -- Only a hot reading speaks up: it is the one that explains a busy machine.
            cell(reading:map(function(r)
                    return r.detail_tint and { { text = r.detail, bold = true } } or r.detail
                end), reading:map(function(r) return r.detail_tint or theme.TEXT_MUTED end), theme.font.xs,
                { width = "fill" }),
        },
    }
end

local has_gpu = mantle.sysinfo:map(function(sysinfo) return sysinfo.gpu ~= nil end, false)

local gauges = row {
    width = "fill",
    spacing = theme.spacing.lg,
    padding = { left = theme.icon.md + theme.spacing.sm, right = theme.spacing.xs },
    children = {
        gauge(icons.cpu, function(sysinfo)
            local celsius = math.max(0, table.unpack(sysinfo and sysinfo.temp_cores or {}))
            return "CPU", sysinfo and sysinfo.cpu_percent or 0,
                celsius > 0 and string.format("%d°C", celsius) or "", heat_tint(celsius)
        end),
        gauge(icons.ram, function(sysinfo)
            local swap = sysinfo and sysinfo.swap_percent or 0
            return "RAM", sysinfo and sysinfo.ram_percent or 0,
                swap > 0 and string.format("Swap %d%%", swap) or "No swap"
        end),
        rect { width = "fill", visible = has_gpu, children = { gauge(icons.gpu, function(sysinfo)
            local used, temp = gpu_of(sysinfo, "mem_used"), gpu_of(sysinfo, "temp")
            return "GPU", gpu_of(sysinfo, "util_percent") or 0,
                temp and string.format("%d°C", temp) or used and util.bytes(used) .. " VRAM" or "",
                temp and heat_tint(temp)
        end) } },
        gauge(icons.disk, function(all)
            local volume = fullest(all)
            if not volume then return "Disk", 0, "" end
            return mount_name(volume), volume.percent, util.bytes(volume.total - volume.used) .. " free"
        end, disk_volumes),
    },
}

local expanded = notification_state.system.expanded

-- The detail's vessels share one rule: the width is the capacity, the level how full, a tint attention.
local TANK = mantle.config_dir .. "/shaders/tank.frag"
local WAVE = { progress = { duration = 6000, easing = "linear", keyframes = { 0, 1 }, loops = "infinite" } }
local TRACK = theme.rgba(theme.with_opacity(theme.FG, 0.07))
local MARK = theme.rgba(theme.TEAL)

---@return table<string, number|number[]>
local function liquid(fraction, colour, phase, upper, upper_fraction, mark_fraction)
    return {
        level = math.max(0, math.min(1, fraction)),
        fill = theme.rgba(theme.with_opacity(colour, theme.opacity.strong)),
        upper = upper and theme.rgba(theme.with_opacity(upper, 0.22)) or nil,
        upper_level = upper_fraction or 0,
        mark = MARK,
        mark_level = mark_fraction or 0,
        track = TRACK,
        phase = phase,
    }
end

-- Ink for text on `colour`'s liquid.
local function ink(colour)
    return theme.text_contrast(theme.with_opacity(colour, theme.opacity.strong), theme.CRUST, theme.FG)
end

-- A tank's text is drawn twice: in its own colours, and in the liquid's ink in a copy cut to the
-- level, so a label the surface crosses reads on both sides of it.
---@param params Bound
---@param level Signal<number>
---@param colour Color|Bound
---@param content fun(ink?: Bound): table[]
---@param height? integer|"fill"
local function tank(params, level, colour, content, height)
    local function layer(text_ink, layer_height)
        return column {
            width = "fill",
            height = layer_height,
            align_v = "end",
            padding = theme.spacing.xs,
            children = content(text_ink),
        }
    end
    return rect {
        width = "fill",
        height = height or "fill",
        radius = theme.radius.sm,
        clip = "rounded",
        children = {
            shader { width = "fill", height = "fill", source = TANK, params = params, animate = WAVE },
            layer(nil, "fill"),
            rect {
                width = "fill",
                height = level:map(util.percent),
                align_v = "end",
                clip = "box",
                children = {
                    layer(util.lift(colour, ink), level:map(function(fraction)
                        return string.format("%.2f%%", 100 / math.max(0.01, math.min(1, fraction)))
                    end)),
                },
            },
        },
    }
end

local function spacer()
    return rect { height = "fill" }
end

local function label(content, colour)
    return cell(util.bold(content), colour, theme.font.sm)
end

local function caption(content, colour)
    return cell(content, colour or theme.DIM, theme.font.xs, { width = "fill" })
end

-- A teal tank named inside, for the GPU's load and its VRAM.
local function gpu_tank(name, fraction, phase)
    return tank(fraction:map(function(f) return liquid(f, theme.TEAL, phase) end), fraction, theme.TEAL,
        function(text_ink)
            return { caption(name, text_ink), spacer(), label(fraction:map(function(f)
                return string.format("%d%%", math.floor(f * 100 + 0.5))
            end), text_ink or theme.FG) }
        end)
end

local cores = mantle.sysinfo:map(function(sysinfo) return sysinfo and sysinfo.temp_cores or {} end, {})
local hottest = cores:map(function(list)
    local hot = 1
    for at, celsius in ipairs(list) do
        if celsius > list[hot] then hot = at end
    end
    return hot
end)

local function core_cell(index)
    local celsius = cores:map(function(list) return list[index] or 0 end)
    return rect {
        width = "fill",
        height = "fill",
        radius = theme.radius.sm,
        background = celsius:map(function(c)
            local tint = heat_tint(c)
            return tint and theme.with_opacity(tint, 0.9) or
                theme.with_opacity(theme.INACTIVE, 0.35 + 0.35 * math.max(0, math.min(1, (c - 40) / 40)))
        end),
        children = {
            cell(util.bold(computed({ celsius, hottest }, function(c, hot) return hot == index and c .. "°" or "" end)),
                celsius:map(function(c)
                    local tint = heat_tint(c)
                    return tint and ink(tint) or theme.FG
                end), theme.font.sm,
                { align = "center", align_v = "center" }),
        },
    }
end

-- ponytail: `temp_cores` is a bare list with no core labels, so P-cores, E-core clusters and CCDs
-- share one grid. Group them once the engine reports each sensor's label.
local function core_grid(count)
    local columns = math.max(1, math.ceil(math.sqrt(count * 1.5)))
    local rows = {}
    for first = 1, count, columns do
        local cells = {}
        for index = first, first + columns - 1 do
            cells[#cells + 1] = index <= count and core_cell(index) or rect { width = "fill" }
        end
        rows[#rows + 1] = row { width = "fill", height = "fill", spacing = theme.spacing.xs, children = cells }
    end
    return rows
end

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
-- What the shared GPU holds of RAM, as a share of it.
local gpu_share = computed({ mantle.sysinfo, memory, shared_gpu }, function(sysinfo, m, shared)
    return shared and m.total > 0 and (gpu_of(sysinfo, "mem_used") or 0) / m.total or 0
end, 0)
local gpu_load = mantle.sysinfo:map(function(sysinfo) return (gpu_of(sysinfo, "util_percent") or 0) / 100 end, 0)
local vram = computed({ mantle.sysinfo, shared_gpu }, function(sysinfo, shared)
    local used, total = gpu_of(sysinfo, "mem_used"), gpu_of(sysinfo, "mem_total")
    return not shared and used and total and total > 0 and used / total or -1
end, -1)

local chip = rect {
    width = "fill",
    height = "fill",
    radius = theme.radius.md,
    background = theme.with_opacity(theme.CRUST, 0.5),
    border_width = theme.border_width,
    border_color = theme.BORDER_SUBTLE,
    padding = theme.spacing.sm,
    children = {
        row {
            width = "fill",
            height = "fill",
            spacing = theme.spacing.sm,
            children = {
                column {
                    width = "fill",
                    height = "fill",
                    spacing = theme.spacing.xs,
                    children = cores:map(function(list) return #list end):map(core_grid),
                },
                rect { width = theme.system_gpu_width, height = "fill", visible = shared_gpu, children = {
                    gpu_tank("GPU", gpu_load, 1),
                } },
            },
        },
    },
}

local vram_block = rect {
    width = theme.system_vram_width,
    height = "fill",
    visible = vram:map(function(fraction) return fraction >= 0 end),
    radius = theme.radius.md,
    background = theme.with_opacity(theme.CRUST, 0.5),
    padding = theme.spacing.sm,
    children = { gpu_tank("VRAM", vram, 2) },
}

local function share(part, whole) return whole > 0 and part / whole or 0 end
local apps = memory:map(function(m) return share(m.total - m.available, m.total) end)
local swap = memory:map(function(m) return share(m.swap_total - m.swap_free, m.swap_total) end)

local memory_tanks = row {
    width = theme.system_memory_width,
    height = "fill",
    spacing = theme.spacing.xs,
    children = {
        tank(computed({ apps, memory, gpu_share }, function(used, m, gpu)
                return liquid(used, load_tint(used * 100) or theme.ACCENT, 3, theme.ACCENT,
                    share(m.total - m.free, m.total), gpu)
            end, liquid(0, theme.ACCENT, 3)), apps,
            apps:map(function(used) return load_tint(used * 100) or theme.ACCENT end),
            function(text_ink)
                return {
                    label(memory:map(function(m) return util.bytes(m.available) end), text_ink or theme.FG),
                    caption("available", text_ink),
                    spacer(),
                    label(apps:map(function(used) return string.format("%d%%", math.floor(used * 100)) end),
                        text_ink or theme.FG),
                }
            end),
        column {
            width = "40%",
            height = "fill",
            visible = memory:map(function(m) return m.swap_total > 0 end),
            spacing = theme.spacing.xs,
            children = {
                spacer(),
                caption("Swap"),
                tank(swap:map(function(used) return liquid(used, theme.BLUE, 5) end), swap, theme.BLUE,
                    function(text_ink)
                        return { spacer(), label(swap:map(function(used)
                            return string.format("%d%%", math.floor(used * 100))
                        end), text_ink or theme.FG) }
                    end, theme.system_chip_height // 2),
            },
        },
    },
}

local NO_VOLUME = { percent = 0, used = 0, total = 0 }

local function drive_volumes(all, name)
    local disk = util.find(all, function(d) return d.name == name end)
    return disk and disk.volumes or {}
end

local function find_volume(all, drive, mounts)
    return util.find(drive_volumes(all, drive), function(v) return table.concat(v.mounts, " · ") == mounts end)
        or NO_VOLUME
end

-- Below this share of its drive a partition is a sliver: its reading moves to the line under it.
local SLIVER = 0.12

-- Names, sizes and mounts only, so the list rebuilds when that layout changes; each level then
-- follows its own reading.
local drives = disk_volumes:map(function(all)
    local out = {}
    for _, disk in ipairs(all) do
        local drive = { name = disk.name, total = 0, volumes = {} }
        for _, volume in ipairs(disk.volumes) do
            drive.total = drive.total + volume.total
            drive.volumes[#drive.volumes + 1] = { mounts = table.concat(volume.mounts, " · "), total = volume.total }
        end
        for _, volume in ipairs(drive.volumes) do volume.sliver = volume.total / drive.total < SLIVER end
        if #drive.volumes > 0 then out[#out + 1] = drive end
    end
    return out
end)

local function partition(drive, volume, index)
    local last = index == #drive.volumes
    local reading = disk_volumes:map(function(all) return find_volume(all, drive.name, volume.mounts) end)
    return rect {
        width = last and "fill" or util.percent(volume.total / drive.total),
        min_width = theme.spacing.lg,
        height = "fill",
        padding = { right = not last and theme.border_width * 2 or 0 },
        children = {
            tank(reading:map(function(r)
                    return liquid(r.percent / 100, load_tint(r.percent) or theme.ACCENT, index)
                end), reading:map(function(r) return r.percent / 100 end),
                reading:map(function(r) return load_tint(r.percent) or theme.ACCENT end), function(text_ink)
                    if volume.sliver then return {} end
                    return { spacer(), row {
                        width = "fill",
                        spacing = theme.spacing.xs,
                        children = {
                            label(reading:map(function(r) return r.percent .. "%" end), text_ink or theme.FG),
                            cell(volume.mounts, text_ink or theme.FG, theme.font.xs,
                                { width = "fill", align_v = "center" }),
                        },
                    } }
                end),
        },
    }
end

local storage = list {
    width = "fill",
    spacing = theme.spacing.sm,
    items = drives,
    key = function(drive) return drive.name end,
    each = function(drive)
        local tanks = {}
        for index, volume in ipairs(drive.volumes) do tanks[index] = partition(drive, volume, index) end
        local slivers = util.filter(drive.volumes, function(volume) return volume.sliver end)
        return column {
            width = "fill",
            spacing = theme.spacing.xs,
            children = {
                row {
                    width = "fill",
                    align_v = "center",
                    children = {
                        section_header("Storage"),
                        cell(util.label(disk_volumes, function(all)
                            local free = 0
                            for _, volume in ipairs(drive_volumes(all, drive.name)) do
                                free = free + volume.total - volume.used
                            end
                            return string.format("%s · %s · %s free", drive.name, util.bytes(drive.total),
                                util.bytes(free))
                        end), theme.DIM, theme.font.xs, { width = "fill", align = "end" }),
                    },
                },
                row { width = "fill", height = theme.system_drive_height, children = tanks },
                #slivers > 0 and caption(util.label(disk_volumes, function(all)
                    local parts = {}
                    for _, volume in ipairs(slivers) do
                        parts[#parts + 1] = string.format("%s %d%%", volume.mounts,
                            find_volume(all, drive.name, volume.mounts).percent)
                    end
                    return table.concat(parts, " · ")
                end)) or nil,
            },
        }
    end,
}

local detail = column {
    width = "fill",
    spacing = theme.spacing.sm,
    padding = { left = theme.icon.md + theme.spacing.sm, right = theme.spacing.xs, top = theme.spacing.xs },
    children = {
        row {
            width = "fill",
            height = theme.system_chip_height,
            spacing = theme.spacing.sm,
            children = { chip, vram_block, memory_tanks },
        },
        row {
            width = "fill",
            spacing = theme.spacing.sm,
            children = {
                caption(cores:map(function(list)
                    if #list == 0 then return "Reading sensors…" end
                    local low, high = math.min(table.unpack(list)), math.max(table.unpack(list))
                    local count = #list == 1 and "1 sensor" or #list .. " cores"
                    return low == high and string.format("%s · %d°", count, high) or
                        string.format("%s · %d–%d°", count, low, high)
                end)),
                cell(computed({ memory, gpu_share }, function(m, gpu)
                    if m.total == 0 then return "" end
                    local line = string.format("%s apps · %s cache", util.bytes(m.total - m.available),
                        util.bytes(m.available - m.free))
                    return gpu > 0 and line .. " · " .. util.bytes(gpu * m.total) .. " GPU" or line
                end, ""), theme.DIM, theme.font.xs),
            },
        },
        storage,
        caption(computed({ mantle.sysinfo, boot }, function(sysinfo, info)
            local seconds = tonumber(info.duration:match("^([%d.]+)s$"))
            local booted = info.duration ~= "" and
                "booted in " .. (seconds and string.format("%.1f s", seconds) or info.duration) or nil
            local name = gpu_of(sysinfo, "name")
            return name and booted and name .. " · " .. booted or name or booted or ""
        end, "")),
    },
}

return column {
    width = "fill",
    spacing = theme.spacing.sm,
    children = {
        panel_row {
            slot = notification_state.system.slot,
            icon = icons.cpu,
            title = "System",
            subtitle = computed({ mantle.clock, boot, mantle.sysinfo }, function(system, info, sysinfo)
                local up = system and system.time and info.started > 0 and
                    ("Up " .. util.duration(system.time - info.started))
                    or "System"
                return sysinfo and
                    (up .. " · ↓" .. rate(sysinfo.net_rx_bytes_sec) .. " ↑" .. rate(sysinfo.net_tx_bytes_sec))
                    or up
            end, ""),
            expanded = expanded,
        },
        reveal(gauges, detail, expanded, { slot = notification_state.system.slot, spacing = theme.spacing.sm }),
    },
}
