--[[
Caspian UI - Admin Control Center (/admin).
Dashboard, player management, staff hierarchy, factions, command permissions,
fleet, tickets, audit trail and world tools. Every number in this panel comes
from the server snapshot (admin / ticket / bank / vehicle databases); nothing is
hard-coded. The server re-checks duty, tier and capability for every action.
]]

local UI = CaspianUI
local theme = UI.theme

local function scale(value)
    return value * (UI.scale or 1)
end

-- Field pool ----------------------------------------------------------------
-- UI.editField keeps a single shared GUI element, so the control center keeps
-- its own pool and only leaves the fields drawn this frame clickable.
local fieldPool = {}
local fieldsThisFrame = {}
local lastSection = 0

local function editField(key, x, y, width, height, placeholder, maxLength)
    local element = fieldPool[key]
    if not isElement(element) then
        element = guiCreateEdit(0, 0, 10, 10, "", false)
        guiSetAlpha(element, 0)
        fieldPool[key] = element
        addEventHandler("onClientGUIFocus", element, function()
            UI.editActive = true
            UI.focusedField = element
        end)
        addEventHandler("onClientGUIBlur", element, function()
            if UI.focusedField == element then
                UI.editActive = false
                UI.focusedField = nil
            end
        end)
    end
    fieldsThisFrame[key] = true
    guiSetVisible(element, true)
    guiSetPosition(element, x + UI.px(10), y + UI.px(7), false)
    guiSetSize(element, math.max(24, width - UI.px(20)), math.max(18, height - UI.px(14)), false)
    guiEditSetMaxLength(element, maxLength or 64)
    local focused = UI.focusedField == element
    UI.roundRect(x, y, width, height, UI.px(6), tocolor(8, 12, 22, 235), true)
    UI.outline(x, y, width, height, focused and theme.gold or theme.line, 1, true)
    local value = guiGetText(element)
    if value == "" then
        UI.text(placeholder or "", x + UI.px(12), y, width - UI.px(24), height, theme.dim,
            scale(0.72), "default", "right", "center", true, true)
    else
        UI.text(value, x + UI.px(12), y, width - UI.px(24), height, theme.text,
            scale(0.72), "default-bold", "right", "center", true, true)
    end
    UI.click(x, y, width, height)
    return value
end

local function releaseFields()
    for key, element in pairs(fieldPool) do
        if isElement(element) and not fieldsThisFrame[key] then
            guiSetVisible(element, false)
            if UI.focusedField == element then
                UI.focusedField = nil
                UI.editActive = false
            end
        end
    end
    fieldsThisFrame = {}
end

local function fieldValue(key)
    local element = fieldPool[key]
    if isElement(element) then
        return guiGetText(element)
    end
    return ""
end

local function clearFields()
    for _, element in pairs(fieldPool) do
        if isElement(element) then
            guiSetText(element, "")
            guiSetVisible(element, false)
        end
    end
end

-- State ---------------------------------------------------------------------
local sections = {
    { id = "overview", label = "داشبورد" },
    { id = "players", label = "بازیکنان" },
    { id = "staff", label = "تیم ادمین" },
    { id = "factions", label = "فکشن‌ها" },
    { id = "commands", label = "دستورات" },
    { id = "vehicles", label = "خودرو" },
    { id = "reports", label = "گزارش‌ها" },
    { id = "logs", label = "لاگ" },
    { id = "tools", label = "ابزار" },
}

local activeSection = 1
local selectedName
local filters = { "همه", "در Duty", "کارکنان", "زندانی" }
local playerFilter = 1
local scrolls = {}

local function scrollOf(key)
    scrolls[key] = scrolls[key] or 0
    return scrolls[key]
end

local function setScroll(key, value)
    scrolls[key] = math.max(0, value)
end

local function wheelFor(key, maxScroll, rowHeight)
    if UI.wheel ~= 0 then
        setScroll(key, math.min(maxScroll, scrollOf(key) + UI.wheel * rowHeight))
        UI.wheel = 0
    end
    setScroll(key, math.min(maxScroll, scrollOf(key)))
    return scrollOf(key)
end

-- Shared table body: clamps the wheel offset and returns the y of a visible row
-- (nil when the row is scrolled out) so every list only draws its own cells.
local function rowWalker(key, card, count, rowHeight, topOffset)
    local scroll = wheelFor(key, math.max(0, count * rowHeight - card.h), rowHeight)
    local origin = card.y + UI.px(topOffset or 12)
    return function(index)
        local y = origin + (index - 1) * rowHeight - scroll
        if y + rowHeight > card.y + UI.px(6) and y < card.y + card.h then
            if index % 2 == 0 then
                UI.rect(card.x, y, card.w, rowHeight - 2, tocolor(24, 33, 51, 130), true)
            end
            return y
        end
        return nil
    end
end

-- Single source of truth for "may this player see the control center": staff
-- above tier 0 who have turned admin duty on. /admin itself is gated by the
-- server, which answers off-duty staff with a chat message.
local function onAdminDuty()
    return UI.tier() > 0 and getElementData(localPlayer, "caspian:admin:duty") == true
end

-- Formatting ----------------------------------------------------------------
local function clock(stamp)
    local time = getRealTime(tonumber(stamp) or 0)
    return string.format("%02d:%02d", time.hour, time.minute)
end

local function dateTime(stamp)
    local time = getRealTime(tonumber(stamp) or 0)
    return string.format("%04d/%02d/%02d  %02d:%02d", time.year, time.month + 1,
        time.monthday, time.hour, time.minute)
end

local function money(value)
    return UI.money(tonumber(value) or 0)
end

local function compact(value)
    local number = tonumber(value) or 0
    if math.abs(number) >= 1000000 then
        return string.format("%.1fM", number / 1000000)
    elseif math.abs(number) >= 1000 then
        return string.format("%.1fK", number / 1000)
    end
    return tostring(math.floor(number))
end

local function pill(label, x, y, color, width, alignLeft)
    local w = width or (UI.textW(label, scale(0.62), "default-bold") + UI.px(16))
    local h = UI.px(17)
    UI.roundRect(x, y, w, h, UI.px(4), tocolor(color[1], color[2], color[3], 55), true)
    UI.text(label, x, y, w, h, color, scale(0.6), "default-bold",
        alignLeft and "left" or "center", "center", true, true)
end

local statusColor = {
    open = { 241, 186, 88 },
    in_progress = { 88, 155, 246 },
    closed = { 83, 205, 149 },
}

local statusLabel = {
    open = "باز",
    in_progress = "در بررسی",
    closed = "بسته",
}

local priorityColor = {
    urgent = { 238, 105, 115 },
    important = { 241, 186, 88 },
    normal = { 157, 170, 193 },
}

local priorityLabel = {
    urgent = "فوری",
    important = "مهم",
    normal = "عادی",
}

-- Blocks --------------------------------------------------------------------
local function statCard(x, y, width, height, label, value, hint, accent)
    UI.roundRect(x, y, width, height, UI.px(9), tocolor(16, 24, 39, 245), true)
    UI.outline(x, y, width, height, theme.line, 1, true)
    UI.roundRect(x + width - UI.px(4), y + UI.px(8), UI.px(3), height - UI.px(16), UI.px(1.5),
        accent or theme.gold, true)
    UI.text(label, x + UI.px(12), y + UI.px(8), width - UI.px(24), UI.px(16), theme.dim,
        scale(0.68), "default", "right", "center", true, true)
    UI.text(UI.fa(tostring(value)), x + UI.px(12), y + UI.px(24), width - UI.px(24), UI.px(26),
        theme.text, scale(1.05), "default-bold", "right", "center", true, true)
    if hint then
        UI.text(hint, x + UI.px(12), y + height - UI.px(20), width - UI.px(24), UI.px(14),
            theme.muted, scale(0.6), "default", "right", "center", true, true)
    end
end

local function sectionTabs(rect)
    local gap = UI.px(5)
    local width = (rect.w - gap * (#sections - 1)) / #sections
    for index, entry in ipairs(sections) do
        local x = rect.x + rect.w - width - (index - 1) * (width + gap)
        local active = activeSection == index
        local hovered = UI.hover(x, rect.y, width, UI.px(28))
        UI.roundRect(x, rect.y, width, UI.px(28), UI.px(6),
            active and tocolor(56, 42, 21, 245) or (hovered and theme.surfaceHover or theme.surface), true)
        if active then
            UI.outline(x, rect.y, width, UI.px(28), tocolor(226, 180, 88, 120), 1, true)
        end
        UI.text(entry.label, x, rect.y, width, UI.px(28),
            active and theme.gold or (hovered and theme.text or theme.muted),
            scale(0.68), "default-bold", "center", "center", true, true)
        if UI.click(x, rect.y, width, UI.px(28)) then
            if activeSection ~= index then
                activeSection = index
                clearFields()
            end
        end
    end
end

local function sectionHeader(rect, top, subtitle)
    local data = UI.state.admin or {}
    local me = data.me or {}
    UI.text(subtitle or "", rect.x, top, rect.w - UI.px(280), UI.px(16), theme.dim,
        scale(0.66), "default", "right", "center", true, true)
    local who = (me.name or "—") .. "  •  " .. (me.rank or UI.tierName(me.tier or 0))
    UI.text(who, rect.x + rect.w - UI.px(280), top, UI.px(280), UI.px(16),
        me.duty and theme.green or theme.red, scale(0.66), "default-bold", "left", "center", true, true)
end

-- Overview ------------------------------------------------------------------
local function drawOverview(rect, top)
    local data = UI.state.admin or {}
    local gap = UI.px(10)
    local cards = {
        { "بازیکنان آنلاین", data.online and data.online.players or 0, "کارکنان آنلاین: " .. UI.fa(data.online and data.online.staff or 0), theme.gold },
        { "کارکنان در Duty", data.online and data.online.duty or 0, "آماده رسیدگی", theme.green },
        { "تیکت‌های باز", data.tickets and data.tickets.stats and data.tickets.stats.open or 0, "فوری: " .. UI.fa(data.tickets and data.tickets.stats and data.tickets.stats.urgent or 0), theme.red },
        { "خودروهای ثبت‌شده", data.vehicles and data.vehicles.total or 0, "مالکان: " .. UI.fa(data.vehicles and data.vehicles.owners or 0), theme.blue },
    }
    local cardWidth = (rect.w - gap * 3) / 4
    for index, card in ipairs(cards) do
        local x = rect.x + rect.w - cardWidth - (index - 1) * (cardWidth + gap)
        statCard(x, top, cardWidth, UI.px(68), card[1], card[2], card[3], card[4])
    end

    local rowY = top + UI.px(78)
    local feedWidth = rect.w * 0.34
    local chartWidth = rect.w - feedWidth - gap
    local rowHeight = UI.px(160)

    local chart = UI.card(rect.x, rowY, chartWidth, rowHeight, "فعالیت مدیریتی ۷ روز اخیر",
        theme.gold, "اقدام ثبت‌شده در admin_audit")
    local days = data.chart or {}
    local maxCount = 1
    for _, day in ipairs(days) do
        if (day.count or 0) > maxCount then
            maxCount = day.count
        end
    end
    local barArea = chart.h - UI.px(26)
    local slot = chart.w / math.max(1, #days)
    for index, day in ipairs(days) do
        local x = chart.x + chart.w - slot * index + UI.px(9)
        local barWidth = math.min(UI.px(26), slot - UI.px(18))
        local ratio = (day.count or 0) / maxCount
        local height = math.max(UI.px(3), barArea * ratio)
        UI.roundRect(x, chart.y + barArea - height, barWidth, height, UI.px(4),
            (day.count or 0) > 0 and tocolor(226, 180, 88, 235) or tocolor(46, 60, 84, 200), true)
        UI.text(UI.fa(day.label or ""), x - UI.px(6), chart.y + barArea + UI.px(2), barWidth + UI.px(12),
            UI.px(16), theme.muted, scale(0.62), "default-bold", "center", "center", true, true)
        if (day.count or 0) > 0 then
            UI.text(UI.fa(day.count), x - UI.px(8), chart.y + barArea - height - UI.px(15),
                barWidth + UI.px(16), UI.px(14), theme.text, scale(0.58), "default-bold",
                "center", "center", true, true)
        end
    end
    if #days == 0 then
        UI.text("داده‌ای برای نمایش نیست.", chart.x, chart.y, chart.w, chart.h, theme.dim,
            scale(0.8), "default", "center", "center", true, true)
    end

    local feed = UI.card(rect.x + chartWidth + gap, rowY, feedWidth, rowHeight,
        "آخرین فعالیت‌ها", theme.purple, "Live audit")
    local audit = data.audit or {}
    for index = 1, math.min(5, #audit) do
        local record = audit[index]
        local y = feed.y + (index - 1) * UI.px(24)
        UI.roundRect(feed.x + feed.w - UI.px(4), y + UI.px(5), UI.px(2), UI.px(14), UI.px(1),
            record.result == "ok" and theme.green or theme.red, true)
        UI.text(tostring(record.action or "—"), feed.x, y, feed.w - UI.px(14), UI.px(15),
            theme.text, scale(0.66), "default-bold", "right", "center", true, true)
        UI.text(tostring(record.actor or "—") .. " • " .. clock(record.ts),
            feed.x, y + UI.px(12), feed.w - UI.px(14), UI.px(13), theme.dim,
            scale(0.58), "default", "right", "center", true, true)
    end
    if #audit == 0 then
        UI.text("گزارشی ثبت نشده است.", feed.x, feed.y, feed.w, feed.h - UI.px(10), theme.dim,
            scale(0.8), "default", "center", "center", true, true)
    end

    local bottomY = rowY + rowHeight + gap
    local bottomHeight = rect.y + rect.h - bottomY
    local economyWidth = rect.w * 0.32
    local tableWidth = rect.w - economyWidth - gap

    local listCard = UI.card(rect.x, bottomY, tableWidth, bottomHeight, "بازیکنان آنلاین",
        theme.blue, UI.fa(#(data.players or {})) .. " بازیکن متصل")
    local players = data.players or {}
    local headerY = listCard.y
    UI.text("بازیکن", listCard.x, headerY, listCard.w * 0.36, UI.px(14), theme.dim, scale(0.58),
        "default", "right", "center", true, true)
    UI.text("فکشن", listCard.x + listCard.w * 0.36, headerY, listCard.w * 0.28, UI.px(14), theme.dim,
        scale(0.58), "default", "right", "center", true, true)
    UI.text("پینگ", listCard.x + listCard.w * 0.66, headerY, listCard.w * 0.14, UI.px(14), theme.dim,
        scale(0.58), "default", "center", "center", true, true)
    UI.text("وضعیت", listCard.x, headerY, listCard.w * 0.2, UI.px(14), theme.dim,
        scale(0.58), "default", "left", "center", true, true)

    local rowH = UI.px(24)
    local listTop = listCard.y + UI.px(18)
    local maxScroll = math.max(0, #players * rowH - (listCard.h - UI.px(18)))
    local scroll = wheelFor("overviewPlayers", maxScroll, rowH)
    for index, player in ipairs(players) do
        local y = listTop + (index - 1) * rowH - scroll
        if y >= listTop - rowH and y <= listCard.y + listCard.h then
            if index % 2 == 0 then
                UI.rect(listCard.x, y, listCard.w, rowH - 1, tocolor(24, 33, 51, 130), true)
            end
            UI.text(tostring(player.name or "—"), listCard.x, y, listCard.w * 0.36, rowH - 1,
                theme.text, scale(0.66), "default-bold", "right", "center", true, true)
            UI.text(tostring(player.faction or "—"), listCard.x + listCard.w * 0.36, y,
                listCard.w * 0.28, rowH - 1, theme.muted, scale(0.6), "default", "right", "center", true, true)
            UI.text(UI.fa(player.ping or 0), listCard.x + listCard.w * 0.66, y, listCard.w * 0.14,
                rowH - 1, (player.ping or 0) > 150 and theme.amber or theme.muted, scale(0.6),
                "default", "center", "center", true, true)
            local label = player.duty and "Duty" or ((player.tier or 0) > 0 and "Staff" or "بازیکن")
            local color = player.duty and theme.green or ((player.tier or 0) > 0 and theme.gold or theme.dim)
            pill(label, listCard.x + UI.px(2), y + UI.px(4), color, UI.px(58), true)
        end
    end

    local economy = UI.card(rect.x + tableWidth + gap, bottomY, economyWidth, bottomHeight,
        "اقتصاد سرور", theme.green, "بانک و پول نقد زنده")
    local econ = data.economy or {}
    local rows = {
        { "پول نقد آنلاین", money(econ.cash) },
        { "موجودی کل بانک", money(econ.bank) },
        { "حساب‌های بانکی", UI.fa(econ.accounts or 0) },
        { "بیشترین موجودی", money(econ.peak) },
    }
    local y = economy.y
    for _, row in ipairs(rows) do
        UI.labelValue(row[1], row[2], economy.x, y, economy.w, theme.text, UI.px(22))
        y = y + UI.px(24)
    end
    if econ.online == false then
        UI.text("سیستم بانک در دسترس نیست.", economy.x, economy.y + economy.h - UI.px(24),
            economy.w, UI.px(16), theme.red, scale(0.66), "default", "center", "center", true, true)
    end
end

-- Players -------------------------------------------------------------------
local function selectedPlayer(players)
    if not selectedName then
        return nil
    end
    for _, player in ipairs(players) do
        if player.name == selectedName then
            return player
        end
    end
    return nil
end

local function playerAction(label, x, y, width, height, action, options)
    options = options or {}
    local clicked = UI.pressed(label, x, y, width, height, options)
    if clicked then
        local value
        if options.field then
            value = fieldValue(options.field)
        end
        if options.needsTarget ~= false and not selectedName then
            UI.notify("ابتدا یک بازیکن را از فهرست انتخاب کنید.", "warn")
            return
        end
        triggerServerEvent("caspian:ui:admin", resourceRoot, action,
            options.needsTarget == false and nil or selectedName, value)
    end
end

local function drawPlayers(rect, top)
    local data = UI.state.admin or {}
    local players = data.players or {}
    local gap = UI.px(12)
    local listWidth = rect.w * 0.42
    local listHeight = rect.y + rect.h - top

    local searchWidth = UI.px(230)
    local search = editField("playerSearch", rect.x, top, searchWidth, UI.px(30),
        "جست‌وجوی نام، اکانت یا فکشن...", 32)
    local filterX = rect.x + rect.w
    for index, label in ipairs(filters) do
        local width = UI.px(74)
        filterX = filterX - width
        local active = playerFilter == index
        if UI.pressed(label, filterX, top, width, UI.px(30),
                { textScale = 0.66, primary = active }) then
            playerFilter = index
        end
        filterX = filterX - UI.px(5)
    end

    local bodyTop = top + UI.px(38)
    local bodyHeight = rect.y + rect.h - bodyTop

    local listCard = UI.card(rect.x + rect.w - listWidth, bodyTop, listWidth, bodyHeight, "بازیکنان",
        theme.gold, UI.fa(#players) .. " نفر متصل")
    local needle = (search or ""):lower()
    local filtered = {}
    for _, player in ipairs(players) do
        local haystack = (tostring(player.name or "") .. " " .. tostring(player.account or "")
            .. " " .. tostring(player.faction or "")):lower()
        local matches = needle == "" or haystack:find(needle, 1, true) ~= nil
        if matches then
            local keep = true
            if playerFilter == 2 and (player.duty ~= true) then
                keep = false
            elseif playerFilter == 3 and (player.tier or 0) <= 0 then
                keep = false
            elseif playerFilter == 4 and player.jailed ~= true then
                keep = false
            end
            if keep then
                filtered[#filtered + 1] = player
            end
        end
    end

    local rowH = UI.px(44)
    local maxScroll = math.max(0, #filtered * rowH - listCard.h)
    local scroll = wheelFor("players", maxScroll, rowH)
    local clippedBottom = listCard.y + listCard.h
    for index, player in ipairs(filtered) do
        local y = listCard.y + (index - 1) * rowH - scroll
        if y + rowH > listCard.y and y < clippedBottom then
            local selected = selectedName == player.name
            local hovered = UI.hover(listCard.x, y, listCard.w, rowH - UI.px(4))
            UI.roundRect(listCard.x, y, listCard.w, rowH - UI.px(4), UI.px(6),
                selected and tocolor(56, 42, 21, 240) or (hovered and theme.surfaceHover or theme.surface), true)
            UI.text(tostring(player.name or "—"), listCard.x + UI.px(64), y + UI.px(3),
                listCard.w - UI.px(74), UI.px(18), theme.text, scale(0.74), "default-bold",
                "right", "center", true, true)
            UI.text(tostring(player.account or "بدون اکانت") .. " • " .. tostring(player.faction or "—"),
                listCard.x + UI.px(64), y + UI.px(20), listCard.w - UI.px(74), UI.px(16),
                theme.dim, scale(0.6), "default", "right", "center", true, true)
            UI.text(UI.fa(player.id or 0), listCard.x + UI.px(8), y + UI.px(2), UI.px(28),
                UI.px(18), theme.gold, scale(0.66), "default-bold", "left", "center", true, true)
            UI.text(compact(player.money or 0) .. " $", listCard.x + UI.px(8), y + UI.px(20),
                UI.px(48), UI.px(16), theme.muted, scale(0.56), "default", "left", "center", true, true)
            if (player.tier or 0) > 0 then
                pill(player.duty and "Duty" or "Staff", listCard.x + listCard.w - UI.px(52),
                    y + UI.px(2), player.duty and theme.green or theme.gold, UI.px(46), true)
            end
            if UI.click(listCard.x, y, listCard.w, rowH - UI.px(4)) then
                selectedName = player.name
            end
        end
    end
    if #filtered == 0 then
        UI.text("بازیکنی با این مشخصات پیدا نشد.", listCard.x, listCard.y, listCard.w,
            listCard.h, theme.dim, scale(0.78), "default", "center", "center", true, true)
    end

    -- Detail / actions
    local detailX = rect.x
    local detailWidth = rect.w - listWidth - gap
    local detailCard = UI.card(detailX, bodyTop, detailWidth, bodyHeight, "مدیریت بازیکن",
        theme.blue, "اقدامات سمت سرور اعتبارسنجی می‌شوند")
    local target = selectedPlayer(players)

    if not target then
        UI.text("یک بازیکن را از فهرست سمت راست انتخاب کنید.", detailCard.x, detailCard.y,
            detailCard.w, detailCard.h, theme.dim, scale(0.8), "default", "center", "center", true, true)
        return
    end

    UI.text(tostring(target.name), detailCard.x, detailCard.y, detailCard.w - UI.px(70),
        UI.px(20), theme.text, scale(0.94), "default-bold", "right", "center", true, true)
    UI.text(tostring(target.account or "—"), detailCard.x, detailCard.y + UI.px(20),
        detailCard.w - UI.px(70), UI.px(14), theme.muted, scale(0.62), "default",
        "right", "center", true, true)
    if UI.pressed("بستن انتخاب", detailCard.x, detailCard.y, UI.px(70), UI.px(20),
            { textScale = 0.6 }) then
        selectedName = nil
        return
    end

    local infoY = detailCard.y + UI.px(38)
    local infoRows = {
        { "پول نقد", money(target.money) },
        { "بانک", money(target.bank) },
        { "فکشن", tostring(target.faction or "—") },
        { "سلامت", UI.fa(target.health or 0) .. "%" },
        { "پینگ", UI.fa(target.ping or 0) },
        { "منطقه", tostring(target.zone or "—") },
    }
    for index, row in ipairs(infoRows) do
        local column = (index - 1) % 2
        local line = math.floor((index - 1) / 2)
        local x = detailCard.x + detailCard.w - column * (detailCard.w / 2 + UI.px(4))
        local width = detailCard.w / 2 - UI.px(4)
        UI.labelValue(row[1], row[2], x, infoY + line * UI.px(20), width, theme.text, UI.px(19))
    end

    local actionsTop = infoY + UI.px(66)
    local columnGap = UI.px(7)
    local buttonWidth = (detailCard.w - columnGap * 2) / 3
    local buttonHeight = UI.px(30)
    local function gridButton(column, row, label, action, options)
        local x = detailCard.x + detailCard.w - buttonWidth - column * (buttonWidth + columnGap)
        playerAction(label, x, actionsTop + (row - 1) * (buttonHeight + UI.px(6)),
            buttonWidth, buttonHeight, action, options)
    end

    gridButton(0, 1, "انتقال به او", "goto")
    gridButton(1, 1, "آوردن به من", "bring")
    gridButton(2, 1, "فریز / آزاد", "freeze")
    gridButton(0, 2, "درمان کامل", "heal")
    gridButton(1, 2, "زره کامل", "armor")
    gridButton(2, 2, "نامرئی", "invisible")
    gridButton(0, 3, "زندان ۱۰ دقیقه", "jail")
    gridButton(1, 3, "آزادی از زندان", "unjail")
    gridButton(2, 3, "کشتن", "kill")
    gridButton(0, 4, "اخراج با دلیل", "kick", { field = "reason" })
    gridButton(1, 4, "بن با دلیل", "ban", { field = "reason" })
    gridButton(2, 4, "پول نقد", "money", { field = "amount" })
    gridButton(0, 5, "موجودی بانک", "bank", { field = "amount" })
    gridButton(1, 5, "دادن سلاح", "weapon", { field = "weapon" })
    gridButton(2, 5, "ساخت خودرو", "spawnveh", { field = "model" })

    local fieldsTop = actionsTop + 5 * (buttonHeight + UI.px(6)) + UI.px(6)
    local fieldWidth = (detailCard.w - columnGap) / 2
    editField("amount", detailCard.x + columnGap + fieldWidth, fieldsTop, fieldWidth,
        UI.px(28), "مبلغ (مثلاً 5000 یا -5000)", 10)
    editField("reason", detailCard.x, fieldsTop, fieldWidth, UI.px(28),
        "دلیل اخراج / بن", 90)
    editField("weapon", detailCard.x + columnGap + fieldWidth, fieldsTop + UI.px(34),
        fieldWidth, UI.px(28), "شناسه سلاح (1-46)", 3)
    editField("model", detailCard.x, fieldsTop + UI.px(34), fieldWidth, UI.px(28),
        "مدل خودرو (400-611)", 4)
end

-- Staff ---------------------------------------------------------------------
local function drawStaff(rect, top)
    local data = UI.state.admin or {}
    local gap = UI.px(12)
    local leftWidth = rect.w * 0.48
    local height = rect.y + rect.h - top

    local ranksCard = UI.card(rect.x, top, leftWidth, height, "سلسله‌مراتب مدیریت",
        theme.gold, UI.fa(#(data.ranks or {})) .. " رنک تعریف‌شده")
    local rowH = UI.px(26)
    local ranks = data.ranks or {}
    local rowY = rowWalker("ranks", ranksCard, #ranks, rowH, 0)
    for index, rank in ipairs(ranks) do
        local y = rowY(index)
        if y then
            UI.text(UI.fa(index) .. ". " .. tostring(rank.name), ranksCard.x, y,
                ranksCard.w * 0.45, rowH - 2, theme.text, scale(0.68), "default-bold",
                "right", "center", true, true)
            UI.text("Tier " .. UI.fa(rank.tier or 0) .. "  •  " .. UI.fa(rank.capabilities or 0) .. " مجوز",
                ranksCard.x + ranksCard.w * 0.45, y, ranksCard.w * 0.34, rowH - 2,
                theme.muted, scale(0.6), "default", "right", "center", true, true)
            pill("آنلاین: " .. UI.fa(rank.online or 0), ranksCard.x, y + UI.px(4),
                (rank.online or 0) > 0 and theme.green or theme.dim, UI.px(70), false)
        end
    end

    local onlineCard = UI.card(rect.x + leftWidth + gap, top, rect.w - leftWidth - gap, height,
        "کارکنان آنلاین", theme.green, "وضعیت Admin Duty")
    local staff = data.staff or {}
    local staffRow = UI.px(38)
    local staffMax = math.max(0, #staff * staffRow - onlineCard.h)
    local staffScroll = wheelFor("staff", staffMax, staffRow)
    for index, member in ipairs(staff) do
        local y = onlineCard.y + (index - 1) * staffRow - staffScroll
        if y + staffRow > onlineCard.y and y < onlineCard.y + onlineCard.h then
            local hovered = UI.hover(onlineCard.x, y, onlineCard.w, staffRow - UI.px(4))
            UI.roundRect(onlineCard.x, y, onlineCard.w, staffRow - UI.px(4), UI.px(6),
                hovered and theme.surfaceHover or theme.surface, true)
            UI.text(tostring(member.name or "—"), onlineCard.x + UI.px(58), y + UI.px(3),
                onlineCard.w - UI.px(68), UI.px(16), theme.text, scale(0.72), "default-bold",
                "right", "center", true, true)
            UI.text(tostring(member.staffRank or UI.tierName(member.tier or 0)),
                onlineCard.x + UI.px(58), y + UI.px(19), onlineCard.w - UI.px(68), UI.px(14),
                theme.dim, scale(0.58), "default", "right", "center", true, true)
            pill(member.duty and "Duty" or "Off", onlineCard.x + UI.px(6), y + UI.px(8),
                member.duty and theme.green or theme.muted, UI.px(46), true)
        end
    end
    if #staff == 0 then
        UI.text("هیچ کارمند آنلاینی نیست.", onlineCard.x, onlineCard.y, onlineCard.w,
            onlineCard.h, theme.dim, scale(0.8), "default", "center", "center", true, true)
    end
end

-- Factions ------------------------------------------------------------------
local function drawFactions(rect, top)
    local data = UI.state.admin or {}
    local factions = data.factions or {}
    local gap = UI.px(12)
    local columns = 3
    local cardWidth = (rect.w - gap * (columns - 1)) / columns
    local cardHeight = UI.px(92)
    local maxScroll = math.max(0, math.ceil(#factions / columns) * (cardHeight + gap) - (rect.y + rect.h - top))
    local scroll = wheelFor("factions", maxScroll, cardHeight + gap)
    for index, faction in ipairs(factions) do
        local column = (index - 1) % columns
        local row = math.floor((index - 1) / columns)
        local x = rect.x + rect.w - cardWidth - column * (cardWidth + gap)
        local y = top + row * (cardHeight + gap) - scroll
        if y + cardHeight > top - cardHeight and y < rect.y + rect.h then
            UI.roundRect(x, y, cardWidth, cardHeight, UI.px(9), tocolor(18, 27, 44, 245), true)
            UI.outline(x, y, cardWidth, cardHeight, theme.line, 1, true)
            UI.text(tostring(faction.name or "—"), x + UI.px(12), y + UI.px(9),
                cardWidth - UI.px(24), UI.px(18), theme.text, scale(0.82), "default-bold",
                "right", "center", true, true)
            UI.text("اعضا: " .. UI.fa(faction.members or 0) .. "  •  آنلاین: "
                .. UI.fa(faction.online or 0), x + UI.px(12), y + UI.px(30),
                cardWidth - UI.px(24), UI.px(16), theme.muted, scale(0.62), "default",
                "right", "center", true, true)
            UI.text("لیدر: " .. tostring(faction.leader or "—"), x + UI.px(12), y + UI.px(48),
                cardWidth - UI.px(24), UI.px(16), theme.dim, scale(0.6), "default",
                "right", "center", true, true)
            pill(tostring(faction.slug or ""):upper(), x + UI.px(12), y + UI.px(66),
                theme.gold, cardWidth - UI.px(24), false)
        end
    end
    if #factions == 0 then
        UI.text("فکشنی ثبت نشده یا سیستم سازمان‌ها در دسترس نیست.", rect.x, top, rect.w,
            UI.px(60), theme.dim, scale(0.8), "default", "center", "center", true, true)
    end
end

-- Commands ------------------------------------------------------------------
local function drawCommands(rect, top)
    local data = UI.state.admin or {}
    local commands = data.commands or {}
    local search = editField("commandSearch", rect.x, top, UI.px(240), UI.px(30),
        "جست‌وجوی دستور یا مجوز...", 32)
    local needle = (search or ""):lower()
    local filtered = {}
    for _, command in ipairs(commands) do
        local haystack = ("/" .. tostring(command.name) .. " " .. tostring(command.key)):lower()
        if needle == "" or haystack:find(needle, 1, true) then
            filtered[#filtered + 1] = command
        end
    end
    UI.text(UI.fa(#filtered) .. " از " .. UI.fa(#commands) .. " دستور",
        rect.x, top, rect.w - UI.px(250), UI.px(30), theme.dim, scale(0.66), "default",
        "left", "center", true, true)

    local bodyTop = top + UI.px(38)
    local card = UI.card(rect.x, bodyTop, rect.w, rect.y + rect.h - bodyTop, "دستورات ثبت‌شده",
        theme.purple, "ثبت واقعی از caspian_admin")
    local rowH = UI.px(26)
    local rowY = rowWalker("commands", card, #filtered, rowH, 14)
    UI.text("دستور", card.x, card.y - UI.px(4), card.w * 0.28, UI.px(14), theme.dim,
        scale(0.58), "default", "right", "center", true, true)
    UI.text("مجوز", card.x + card.w * 0.3, card.y - UI.px(4), card.w * 0.24, UI.px(14),
        theme.dim, scale(0.58), "default", "right", "center", true, true)
    UI.text("حداقل رنک", card.x + card.w * 0.56, card.y - UI.px(4), card.w * 0.2, UI.px(14),
        theme.dim, scale(0.58), "default", "right", "center", true, true)
    UI.text("دسترسی شما", card.x, card.y - UI.px(4), card.w * 0.24, UI.px(14), theme.dim,
        scale(0.58), "default", "left", "center", true, true)

    for index, command in ipairs(filtered) do
        local y = rowY(index)
        if y then
            UI.text("/" .. tostring(command.name), card.x + card.w * 0.72, y, card.w * 0.28,
                rowH - 2, theme.gold, scale(0.68), "default-bold", "left", "center", true, true)
            UI.text(tostring(command.key or "—"), card.x + card.w * 0.3, y, card.w * 0.24,
                rowH - 2, theme.muted, scale(0.62), "default", "right", "center", true, true)
            UI.text("Tier " .. UI.fa(command.tier or 0), card.x + card.w * 0.56, y,
                card.w * 0.2, rowH - 2, theme.muted, scale(0.62), "default", "right", "center", true, true)
            pill(command.allowed and "مجاز" or "ندارد", card.x, y + UI.px(4),
                command.allowed and theme.green or theme.red, UI.px(52), true)
        end
    end
end

-- Vehicles ------------------------------------------------------------------
local function drawVehicles(rect, top)
    local data = UI.state.admin or {}
    local fleet = data.vehicles or {}
    local gap = UI.px(10)
    local cards = {
        { "خودروهای ثبت‌شده", fleet.total or 0, "در دیتابیس خودروها", theme.gold },
        { "مالکان", fleet.owners or 0, "اکانت با خودرو", theme.blue },
        { "در حال استفاده", fleet.inWorld or 0, "خودرو در دنیای بازی", theme.green },
    }
    local cardWidth = (rect.w - gap * (#cards - 1)) / #cards
    for index, card in ipairs(cards) do
        local x = rect.x + rect.w - cardWidth - (index - 1) * (cardWidth + gap)
        statCard(x, top, cardWidth, UI.px(68), card[1], card[2], card[3], card[4])
    end

    local bodyTop = top + UI.px(78)
    local card = UI.card(rect.x, bodyTop, rect.w, rect.y + rect.h - bodyTop, "آخرین خودروهای ثبت‌شده",
        theme.gold, "از جدول owned_vehicles")
    local rowH = UI.px(26)
    local list = fleet.recent or {}
    local rowY = rowWalker("vehicles", card, #list, rowH, 14)
    UI.text("مدل", card.x, card.y - UI.px(4), card.w * 0.3, UI.px(14), theme.dim, scale(0.58),
        "default", "right", "center", true, true)
    UI.text("پلاک", card.x + card.w * 0.34, card.y - UI.px(4), card.w * 0.2, UI.px(14),
        theme.dim, scale(0.58), "default", "right", "center", true, true)
    UI.text("مالک", card.x, card.y - UI.px(4), card.w * 0.42, UI.px(14), theme.dim,
        scale(0.58), "default", "left", "center", true, true)
    for index, vehicle in ipairs(list) do
        local y = rowY(index)
        if y then
            UI.text(tostring(vehicle.name or vehicle.model or "—") .. "  #" .. UI.fa(vehicle.id or 0),
                card.x, y, card.w * 0.3, rowH - 2, theme.text, scale(0.66), "default-bold",
                "right", "center", true, true)
            UI.text(tostring(vehicle.plate or "—"), card.x + card.w * 0.34, y, card.w * 0.2,
                rowH - 2, theme.muted, scale(0.62), "default", "right", "center", true, true)
            UI.text(tostring(vehicle.account or "—"), card.x, y, card.w * 0.42, rowH - 2,
                theme.gold, scale(0.62), "default", "left", "center", true, true)
        end
    end
    if #list == 0 then
        UI.text("خودروی ثبت‌شده‌ای وجود ندارد.", card.x, card.y, card.w, card.h, theme.dim,
            scale(0.8), "default", "center", "center", true, true)
    end
end

-- Reports -------------------------------------------------------------------
local function drawReports(rect, top)
    local data = UI.state.admin or {}
    local tickets = data.tickets or {}
    local stats = tickets.stats or {}
    local gap = UI.px(10)
    local cards = {
        { "کل تیکت‌ها", stats.total or 0, "بسته: " .. UI.fa(stats.closed or 0), theme.blue },
        { "باز", stats.open or 0, "در انتظار رسیدگی", theme.gold },
        { "در بررسی", stats.inProgress or 0, "فوری: " .. UI.fa(stats.urgent or 0), theme.purple },
    }
    local cardWidth = (rect.w - gap * 3) / 4
    for index, card in ipairs(cards) do
        local x = rect.x + rect.w - cardWidth - (index - 1) * (cardWidth + gap)
        statCard(x, top, cardWidth, UI.px(68), card[1], card[2], card[3], card[4])
    end
    if UI.pressed("باز کردن مرکز تیکت", rect.x, top, cardWidth, UI.px(68),
            { primary = true, textScale = 0.76 }) then
        UI.ticketAdminMode = true
        UI.open("ticket")
        return
    end

    local bodyTop = top + UI.px(78)
    local card = UI.card(rect.x, bodyTop, rect.w, rect.y + rect.h - bodyTop, "گزارش‌ها و تیکت‌ها",
        theme.gold, "از دیتابیس caspian_tickets")
    local list = tickets.list or {}
    local rowH = UI.px(28)
    local rowY = rowWalker("reports", card, #list, rowH)
    for index, ticket in ipairs(list) do
        local y = rowY(index)
        if y then
            UI.text("#" .. UI.fa(ticket.id or 0), card.x + card.w - UI.px(48), y, UI.px(48),
                rowH - 2, theme.gold, scale(0.64), "default-bold", "left", "center", true, true)
            UI.text(tostring(ticket.subject or "—"), card.x + card.w * 0.24, y, card.w * 0.5,
                rowH - 2, theme.text, scale(0.66), "default-bold", "right", "center", true, true)
            UI.text(tostring(ticket.player_name or "—"), card.x + card.w - UI.px(200), y,
                UI.px(150), rowH - 2, theme.muted, scale(0.6), "default", "right", "center", true, true)
            local status = tostring(ticket.status or "open")
            pill(statusLabel[status] or status, card.x + card.w * 0.26, y + UI.px(5),
                statusColor[status] or theme.muted, UI.px(52), false)
            local priority = tostring(ticket.priority or "normal")
            pill(priorityLabel[priority] or priority, card.x + card.w * 0.13, y + UI.px(5),
                priorityColor[priority] or theme.muted, UI.px(44), false)
            UI.text(ticket.assigned_name and ("مسئول: " .. tostring(ticket.assigned_name)) or "بدون مسئول",
                card.x, y, card.w * 0.16, rowH - 2, theme.dim, scale(0.56), "default",
                "left", "center", true, true)
        end
    end
    if #list == 0 then
        UI.text("تیکتی ثبت نشده است.", card.x, card.y, card.w, card.h, theme.dim,
            scale(0.8), "default", "center", "center", true, true)
    end
end

-- Logs ----------------------------------------------------------------------
local function drawLogs(rect, top)
    local data = UI.state.admin or {}
    local audit = data.audit or {}
    local search = editField("auditSearch", rect.x, top, UI.px(240), UI.px(30),
        "جست‌وجوی مجری، اقدام یا هدف...", 32)
    local needle = (search or ""):lower()
    local filtered = {}
    for _, record in ipairs(audit) do
        local haystack = (tostring(record.actor or "") .. " " .. tostring(record.action or "")
            .. " " .. tostring(record.target or "") .. " " .. tostring(record.details or "")):lower()
        if needle == "" or haystack:find(needle, 1, true) then
            filtered[#filtered + 1] = record
        end
    end
    UI.text(UI.fa(#filtered) .. " رکورد از " .. UI.fa(#audit), rect.x, top, rect.w - UI.px(250),
        UI.px(30), theme.dim, scale(0.66), "default", "left", "center", true, true)

    local bodyTop = top + UI.px(38)
    local card = UI.card(rect.x, bodyTop, rect.w, rect.y + rect.h - bodyTop, "لاگ فعالیت‌ها",
        theme.purple, "جدول admin_audit")
    local rowH = UI.px(28)
    local rowY = rowWalker("logs", card, #filtered, rowH)
    for index, record in ipairs(filtered) do
        local y = rowY(index)
        if y then
            UI.text(clock(record.ts), card.x + card.w - UI.px(42), y, UI.px(42), rowH - 2,
                theme.muted, scale(0.6), "default", "left", "center", true, true)
            UI.text(tostring(record.actor or "—"), card.x + card.w - UI.px(160), y,
                UI.px(112), rowH - 2, theme.gold, scale(0.64), "default-bold", "right",
                "center", true, true)
            UI.text(tostring(record.action or "—"), card.x + card.w * 0.36, y, card.w * 0.26,
                rowH - 2, theme.text, scale(0.64), "default-bold", "right", "center", true, true)
            UI.text(tostring(record.target or "-"), card.x + card.w * 0.18, y, card.w * 0.18,
                rowH - 2, theme.muted, scale(0.6), "default", "right", "center", true, true)
            UI.text(tostring(record.details or ""), card.x + card.w - UI.px(430), y,
                card.w * 0.34, rowH - 2, theme.dim, scale(0.56), "default", "right",
                "center", true, true)
            pill(record.result == "ok" and "موفق" or (record.result == "blocked" and "مسدود" or "خطا"),
                card.x, y + UI.px(5),
                record.result == "ok" and theme.green or (record.result == "blocked" and theme.amber or theme.red),
                UI.px(46), true)
        end
    end
    if #filtered == 0 then
        UI.text("رکوردی مطابق جست‌وجو نیست.", card.x, card.y, card.w, card.h, theme.dim,
            scale(0.8), "default", "center", "center", true, true)
    end
end

-- Tools ---------------------------------------------------------------------
local function drawTools(rect, top)
    local data = UI.state.admin or {}
    local server = data.server or {}
    local gap = UI.px(12)
    local columnWidth = (rect.w - gap) / 2
    local height = (rect.y + rect.h - top - gap) * 0.54

    local weatherCard = UI.card(rect.x + rect.w - columnWidth, top, columnWidth, height,
        "آب‌وهوا و زمان", theme.blue, "تغییر سراسری دنیا")
    local weathers = {
        { label = "آفتابی", value = 0 }, { label = "ابری", value = 2 },
        { label = "بارانی", value = 8 }, { label = "مه‌آلود", value = 18 },
    }
    local weatherWidth = (weatherCard.w - UI.px(8)) / 2
    for index, weather in ipairs(weathers) do
        local column = (index - 1) % 2
        local row = math.floor((index - 1) / 2)
        local x = weatherCard.x + weatherCard.w - weatherWidth - column * (weatherWidth + UI.px(8))
        local y = weatherCard.y + row * UI.px(40)
        if UI.pressed(weather.label, x, y, weatherWidth, UI.px(32), { textScale = 0.7 }) then
            triggerServerEvent("caspian:ui:admin", resourceRoot, "weather", nil, weather.value)
        end
    end
    if UI.pressed("ظهر (۱۲:۰۰)", weatherCard.x, weatherCard.y + UI.px(84), weatherCard.w,
            UI.px(30), { textScale = 0.7 }) then
        triggerServerEvent("caspian:ui:admin", resourceRoot, "time", nil, 12)
    end
    if UI.pressed("نیمه‌شب (۰۰:۰۰)", weatherCard.x, weatherCard.y + UI.px(118), weatherCard.w,
            UI.px(30), { textScale = 0.7 }) then
        triggerServerEvent("caspian:ui:admin", resourceRoot, "time", nil, 0)
    end
    local weatherNames = { [0] = "آفتابی", [2] = "ابری", [8] = "بارانی", [18] = "مه‌آلود" }
    local currentWeather = tonumber(server.weather) or 0
    local gameHour, gameMinute = getTime()
    UI.labelValue("آب‌وهوای فعلی", weatherNames[currentWeather] or ("کد " .. UI.fa(currentWeather)),
        weatherCard.x, weatherCard.y + UI.px(150), weatherCard.w, theme.text, UI.px(20))
    UI.labelValue("ساعت بازی", UI.fa(string.format("%02d:%02d", gameHour or 0, gameMinute or 0)),
        weatherCard.x, weatherCard.y + UI.px(174), weatherCard.w, theme.text, UI.px(20))

    local announceCard = UI.card(rect.x, top, columnWidth, height, "پیام سراسری",
        theme.gold, "برای همهٔ بازیکنان آنلاین")
    editField("announce", announceCard.x, announceCard.y, announceCard.w, UI.px(34),
        "متن پیام مدیریتی...", 140)
    if UI.pressed("ارسال پیام", announceCard.x, announceCard.y + UI.px(42), announceCard.w,
            UI.px(32), { primary = true, textScale = 0.72 }) then
        local text = fieldValue("announce")
        triggerServerEvent("caspian:ui:admin", resourceRoot, "announce", nil, text)
        local element = fieldPool["announce"]
        if isElement(element) then
            guiSetText(element, "")
        end
    end
    if UI.pressed("تغییر وضعیت Admin Duty", announceCard.x, announceCard.y + UI.px(82),
            announceCard.w, UI.px(32), { textScale = 0.7 }) then
        triggerServerEvent("caspian:ui:admin", resourceRoot, "duty", nil, nil)
    end
    local serverRows = {
        { "آپ‌تایم سرور", tostring(server.uptime or "—") },
        { "ریسورس در حال اجرا", UI.fa(server.resources or 0) },
        { "نقشه", tostring(server.map or "—") },
    }
    local infoY = announceCard.y + UI.px(126)
    for _, row in ipairs(serverRows) do
        UI.labelValue(row[1], row[2], announceCard.x, infoY, announceCard.w, theme.text, UI.px(20))
        infoY = infoY + UI.px(22)
    end

    local tools = {
        { "تعمیر خودروی من", "fixvehicle" },
        { "جان و زره من", "selfheal" },
        { "بازسازی رابط کاربری", "reloadui" },
        { "ریوایو همه بازیکنان", "respawnall" },
    }
    local toolsY = top + height + gap
    local toolsCard = UI.card(rect.x + rect.w - columnWidth, toolsY, columnWidth,
        rect.y + rect.h - toolsY, "ابزار سریع", theme.green, "بدون نیاز به هدف")
    local buttonY = toolsCard.y
    for _, tool in ipairs(tools) do
        if UI.pressed(tool[1], toolsCard.x, buttonY, toolsCard.w, UI.px(32), { textScale = 0.7 }) then
            triggerServerEvent("caspian:ui:admin", resourceRoot, tool[2], nil, nil)
        end
        buttonY = buttonY + UI.px(38)
    end

    local securityCard = UI.card(rect.x, toolsY, columnWidth, rect.y + rect.h - toolsY,
        "وضعیت امنیت و سامانه‌ها", theme.purple, "بررسی واقعی سمت سرور")
    local security = data.security or {}
    local rowY = securityCard.y
    for _, item in ipairs(security) do
        pill(item.ok and "فعال" or "خطا", securityCard.x + securityCard.w - UI.px(48),
            rowY + UI.px(2), item.ok and theme.green or theme.red, UI.px(48), false)
        UI.text(tostring(item.label or "—"), securityCard.x, rowY, securityCard.w - UI.px(58),
            UI.px(20), theme.text, scale(0.66), "default", "right", "center", true, true)
        rowY = rowY + UI.px(22)
    end
end

-- Panel ---------------------------------------------------------------------
UI.setPanel("admin", {
    title = "مرکز کنترل مدیریت",
    navTitle = "Admin Center",
    key = "/admin",
    subtitle = "داشبورد، بازیکنان، کارکنان، فکشن‌ها، دستورات و لاگ زنده",
    hidden = function()
        return not onAdminDuty()
    end,
    refreshEvery = 7000,
    canOpen = onAdminDuty,
    deniedMessage = "مرکز کنترل فقط برای ادمین‌های مجاز و در حالت Admin Duty باز می‌شود.",
    onOpen = function()
        if lastSection ~= activeSection then
            activeSection = 1
        end
        selectedName = UI.adminTarget
        UI.adminTarget = nil
        playerFilter = 1
        scrolls = {}
        clearFields()
    end,
    onData = function(payload)
        if payload and payload.selected and not selectedName then
            selectedName = payload.selected
        end
    end,
    render = function(rect)
        lastSection = activeSection
        sectionTabs(rect)
        local top = rect.y + UI.px(54)

        local subtitles = {
            "نمای کلی سرور، فعالیت مدیریتی و اقتصاد",
            "جست‌وجو، پروفایل و اقدامات روی بازیکنان",
            "رنک‌ها، مجوزها و کارکنان در حال Duty",
            "اعضا و وضعیت سازمان‌های شهر",
            "دستورات ثبت‌شده و دسترسی هر رنک",
            "ناوگان ثبت‌شده و خودروهای فعال",
            "تیکت‌ها و درخواست‌های پشتیبانی",
            "ردیابی کامل اقدامات مدیریتی",
            "ابزار دنیا، اعلان و وضعیت سامانه‌ها",
        }
        sectionHeader(rect, rect.y + UI.px(34), subtitles[activeSection])

        local id = sections[activeSection].id
        if id == "overview" then
            drawOverview(rect, top)
        elseif id == "players" then
            drawPlayers(rect, top)
        elseif id == "staff" then
            drawStaff(rect, top)
        elseif id == "factions" then
            drawFactions(rect, top)
        elseif id == "commands" then
            drawCommands(rect, top)
        elseif id == "vehicles" then
            drawVehicles(rect, top)
        elseif id == "reports" then
            drawReports(rect, top)
        elseif id == "logs" then
            drawLogs(rect, top)
        else
            drawTools(rect, top)
        end

        releaseFields()
    end,
})

addEventHandler("onClientResourceStop", resourceRoot, function()
    for _, element in pairs(fieldPool) do
        if isElement(element) then
            destroyElement(element)
        end
    end
    fieldPool = {}
end)
