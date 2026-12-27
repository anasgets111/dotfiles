-- The login screen, drawn like `modules/global/lock.lua`: clock, identity and password card over a
-- frosted wallpaper. `config`, `components`, `lib` and `shaders` are the desktop shell's own; its
-- current picture and colours come through `synced.lua`.
fonts { "CaskaydiaCove Nerd Font Propo", "Noto Sans", "Noto Color Emoji" }

local theme           = require("config.theme")
local icons           = require("config.icons")
local util            = require("lib.util")
local cell            = require("components.cell")
local glyph           = require("components.glyph")
local panel_card      = require("components.panel_card")
local password_prompt = require("components.password_prompt")
local scrim           = require("components.scrim")
local synced          = require("synced")

local STAGGER         = 90

local greeter         = mantle.greeter
-- The one directory the greeter's account can write to.
local saved           = persistent_table { path = "~/state/login-screen.json", defaults = { user = "", session = "" } }

-- People who can log in, `{ user, name }`, and the one shown.
local people          = state("people", {})
local shown           = state("shown", "")

local function choose(user)
    shown:set(user)
    -- Starts nothing by itself: PAM starts at the first submit.
    if greeter:get().user ~= user then
        greeter:login(user)
    end
end

process.capture("getent", { "passwd" }, function(out)
    local found = {}
    for line in (out or ""):gmatch("[^\n]+") do
        local user, uid, gecos = line:match("^([^:]*):[^:]*:(%d+):[^:]*:([^,:]*)")
        uid = tonumber(uid)
        if uid and uid >= 1000 and uid < 60000 then
            found[#found + 1] = { user = user, name = gecos ~= "" and gecos or user }
        end
    end
    people:set(found)
    local last = util.find(found, function(person) return person.user == saved.user:get() end) or found[1]
    if last and shown:get() == "" then
        choose(last.user)
    end
end)

local host = state("host", "")
process.capture("uname", { "-n" }, function(out) host:set(util.trim(out)) end)

local function next_person()
    local all = people:get()
    for index, person in ipairs(all) do
        if person.user == shown:get() and #all > 1 then
            return choose((all[index + 1] or all[1]).user)
        end
    end
end

local full_name = computed({ people, shown }, function(all, user)
    local person = util.find(all, function(one) return one.user == user end)
    return person and person.name or user
end)
local initials = full_name:map(function(name)
    local letters = ""
    for word in name:gmatch("%S+") do
        local stop = utf8.offset(word, 2)
        letters = #letters < 2 and letters .. word:sub(1, stop and stop - 1 or #word):upper() or letters
    end
    return letters ~= "" and letters or "U"
end)

-- The remembered session while it is still installed, else the first.
local function chosen(sessions)
    for index, session in ipairs(sessions) do
        if session.id == saved.session:get() then return session, index end
    end
    return sessions[1], 1
end

greeter:on_change(function(login)
    local session = chosen(login.sessions)
    if login.authenticated and not login.starting and login.error == "" and session then
        saved:set("user", login.user)
        saved:set("session", session.id)
        greeter:start_session(session.id)
    end
end)

-- What PAM said, such as a lockout or a fingerprint hint, stays beside any error.
local function login_status(login)
    if login == nil then return nil end
    if login.starting then return "Starting…" end
    if #login.sessions == 0 then return "No desktop is installed." end
    if #login.messages == 0 then return nil end
    local said = {}
    for _, message in ipairs(login.messages) do said[#said + 1] = message.text end
    if login.error ~= "" then said[#said + 1] = login.error end
    return table.concat(said, "\n")
end

local function entering(props, order, offset, scale)
    local delay = order * STAGGER
    props.opacity, props.translate, props.scale = 1, { y = 0 }, scale and 1 or nil
    props.animate = {
        opacity = { duration = theme.animation_slow_ms, easing = "out_cubic", delay = delay, from = 0 },
        translate = { duration = theme.animation_very_slow_ms, easing = "out_cubic", delay = delay, from = { y = offset } },
        scale = scale and { duration = theme.animation_very_slow_ms, easing = "out_cubic", delay = delay, from = 0.94 } or
            nil,
    }
    return props
end

local function status_item(icon_glyph, label, visible)
    return row {
        spacing = theme.spacing.xs,
        visible = visible,
        align_v = "center",
        children = {
            glyph(icon_glyph, theme.DIM, theme.icon.md, { align_v = "center" }),
            cell(label, theme.FG, theme.font.md, { align_v = "center" }),
        },
    }
end

local function clock_runs(time)
    local now = os.date("*t", time)
    local hour = now.hour % 12
    return {
        { text = tostring(hour == 0 and 12 or hour), bold = true },
        { text = string.format(":%02d", now.min) },
    }
end

-- The initials; with more than one person, a click shows the next and a small mark says so.
local several = people:map(function(all) return #all > 1 end)
local function avatar(slot)
    local hovered = hover(slot)
    return rect {
        width = "fill",
        height = "fill",
        radius = theme.control.xl / 2,
        hover = hovered,
        on_click = next_person,
        cursor = util.choose(several, "pointer", "default"),
        border_width = theme.border_width_medium,
        border_color = computed({ several, hovered }, function(many, over)
            return many and over and theme.ACCENT or theme.CLEAR
        end),
        animate = { border_color = theme.animation_ms },
        children = {
            cell(util.bold(initials), theme.FG, theme.font.lg, { width = "fill", align = "center", align_v = "center" }),
            rect {
                width = theme.icon.md,
                height = theme.icon.md,
                align_h = "end",
                align_v = "end",
                radius = theme.icon.md / 2,
                background = theme.ACCENT,
                visible = several,
                children = { glyph(icons.player_switch, theme.text_contrast(theme.ACCENT), theme.icon.sm,
                    { align = "center", align_v = "center" }) },
            },
        },
    }
end

-- The desktop to start: its name in a pill, which opens the list above it when there is a choice.
local choosing = state("choosing", false)
local sessions = greeter:map(function(login) return login.sessions end, {})
local choice = sessions:map(function(all) return #all > 1 end)
local NONE = { id = "", name = "No desktop" }
local current = computed({ greeter, saved.session }, function(login)
    return login and chosen(login.sessions) or NONE
end, NONE)

local function pill(slot, props)
    local hovered = hover(slot)
    props.hover, props.radius = hovered, props.height / 2
    props.background = computed({ hovered, props.lit or false }, function(over, lit)
        return (over or lit) and theme.GLASS_CONTROL_HOVER or props.rest
    end)
    props.lit, props.rest = nil, nil
    props.animate = { background = theme.animation_ms }
    return row(props)
end

local function desktop_button(slot)
    return pill(slot, {
        height = theme.control.md,
        align_v = "center",
        spacing = theme.spacing.sm,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        rest = theme.GLASS_CONTROL,
        lit = choosing,
        border_width = theme.border_width,
        border_color = theme.GLASS_BORDER,
        cursor = util.choose(choice, "pointer", "default"),
        -- A click focuses a named node, and nothing in Lua can focus a secure field. Losing the name as the
        -- list opens gives the keys back to the password, and Tab still reaches it while closed.
        accessible_name = computed({ choice, choosing }, function(many, open)
            return many and not open and "Desktop" or ""
        end),
        on_click = function() choosing:set(choice:get() and not choosing:get()) end,
        children = {
            glyph(icons.display, theme.FG, theme.icon.md, { align_v = "center" }),
            cell(current:map(function(session) return session.name end), theme.FG, theme.font.md, { align_v = "center" }),
            glyph(util.choose(choosing, icons.chevron_down, icons.chevron_up), theme.DIM, theme.icon.md,
                { align_v = "center", visible = choice }),
        },
    })
end

local function desktop_row(slot, session)
    local chosen_now = current:map(function(now) return now.id == session.id end)
    return pill(slot .. session.id, {
        width = "fill",
        height = theme.control.lg,
        spacing = theme.spacing.sm,
        padding = { left = theme.spacing.md, right = theme.spacing.md },
        rest = theme.CLEAR,
        cursor = "pointer",
        accessible_name = session.name,
        on_click = function()
            saved:set("session", session.id)
            choosing:set(false)
        end,
        children = {
            cell(session.name, util.choose(chosen_now, theme.ACCENT, theme.FG), theme.font.md,
                { width = "fill", align_v = "center" }),
            glyph(icons.check, util.choose(chosen_now, theme.ACCENT, theme.CLEAR), theme.icon.md, { align_v = "center" }),
        },
    })
end

-- Fills the screen, so a click anywhere else closes the list.
local function desktop_list(slot)
    return rect {
        width = "fill",
        height = "fill",
        visible = choosing,
        on_click = function() choosing:set(false) end,
        children = { panel_card(sessions:map(function(all)
            local rows = {}
            for index, session in ipairs(all) do rows[index] = desktop_row(slot, session) end
            return rows
        end), {
            width = theme.dialog_width * 2 // 3,
            align_h = "center",
            align_v = "end",
            glass = true,
            padding = theme.spacing.sm,
            background = theme.GLASS,
            radius = theme.radius.lg,
            effect = { backdrop = { blur = theme.blur.card } },
        }) },
        padding = { bottom = theme.spacing.xl * 2 + theme.control.md + theme.spacing.md },
    }
end

local function content(output)
    local time = column(entering({
        align_h = "center",
        spacing = theme.spacing.xs,
        children = {
            cell(mantle.clock:map(function(system) return clock_runs(system.time) end, clock_runs()),
                theme.FG, theme.lock_clock, { align = "center" }),
            cell(util.label(mantle.clock, function(system)
                return string.format("%s %d", os.date("%A, %B", system.time), os.date("*t", system.time).day)
            end), theme.DIM, theme.font.xl, { align = "center" }),
        },
    }, 0, -theme.spacing.md))

    local card = panel_card({
        password_prompt({
            capability = "greeter",
            slot = "login-" .. output,
            idle = "Press Enter to log in",
            status = login_status,
            badge = avatar("avatar-" .. output),
            title = full_name,
            title_size = theme.font.xl,
            subtitle = computed({ shown, host }, function(user, name) return user .. "@" .. name end),
        }),
    }, {
        width = theme.dialog_width,
        align_h = "center",
        padding = theme.spacing.xl,
        background = theme.with_opacity(theme.ELEVATED, theme.opacity.medium),
        glass = true,
        radius = theme.radius.xl,
        effect = { backdrop = { blur = theme.blur.card } },
    })

    local status = row(entering({
        align_h = "center",
        align_v = "end",
        margin = { bottom = theme.spacing.xl * 2 },
        spacing = theme.spacing.xl,
        children = {
            desktop_button("desktop-" .. output),
            status_item(mantle.battery:map(util.battery_glyph, util.battery_glyph()),
                util.label(mantle.battery, function(battery) return string.format("%d%%", battery.percent) end),
                mantle.battery:map(function(battery) return battery.present end, false)),
            status_item(mantle.network:map(util.network_glyph, util.network_glyph()),
                util.label(mantle.network, function(network) return network.ssid or "Offline" end)),
        },
    }, 2, theme.spacing.md))

    return rect {
        width = "fill",
        height = "fill",
        background = theme.BG,
        children = {
            image { source = synced.wallpaper, fit = synced.fit, width = "fill", height = "fill", async = true },
            scrim(nil, {
                effect = { backdrop = { blur = theme.blur.wallpaper } },
                animate = { effect = { duration = theme.animation_slow_ms, easing = "out_cubic", from = {} } },
            }),
            column {
                align_h = "center",
                align_v = "center",
                spacing = theme.spacing.xl * 2,
                children = {
                    time,
                    column(entering({ align_h = "center", children = { card } }, 1, -theme.spacing.md, true)),
                },
            },
            status,
            desktop_list("desktops-" .. output),
        },
    }
end

return {
    panel {
        id = "login",
        layer = "top",
        anchor = { top = true, bottom = true, left = true, right = true },
        keyboard_interactivity = "exclusive",
        background = theme.BG,
        child = content,
    },
}
