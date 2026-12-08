--[[
Caspian UI - F1 player profile. Every value comes from the server snapshot
(buildProfile in server/main.lua) which reads the character row, the bank, the
faction membership and the owned vehicles. Nothing on this screen is a fixed
sample: missing data is shown as "ثبت نشده" instead of an invented number.
]]

local UI = CaspianUI
local theme = UI.theme

local px = UI.px

local tabs = {
    { id = "overview", label = "نمای کلی" },
    { id = "vehicles", label = "خودروهای من" },
    { id = "properties", label = "خانه‌ها و املاک" },
    { id = "records", label = "سوابق و وضعیت" },
}

local state = {
    tab = "overview",
    scroll = 0,
    scrollMax = 0,
}

-- Avatar --------------------------------------------------------------------

-- The real ped head is rendered by the small "object_preview" resource (the
-- only reliable way to draw a ped into a dx panel). When it is not installed
-- the card falls back to a designed placeholder, so the panel never breaks.
local avatar = { skin = nil, ped = nil, preview = nil }

local function previewResource()
    local resource = getResourceFromName("object_preview")
    if resource and getResourceState(resource) == "running" then
        return resource
    end
    return nil
end

local function releaseAvatar()
    if avatar.preview then
        pcall(function()
            exports.object_preview:destroyObjectPreview(avatar.preview)
        end)
        avatar.preview = nil
    end
    if isElement(avatar.ped) then
        destroyElement(avatar.ped)
    end
    avatar.ped = nil
    avatar.skin = nil
end

local function syncAvatar(skin)
    skin = tonumber(skin) or 7
    local available = previewResource() ~= nil
    if avatar.skin == skin and (not available or avatar.preview or avatar.ped) then
        return
    end
    releaseAvatar()
    avatar.skin = skin
    if not available then
        return
    end
    local ped = createPed(skin, 0, 0, 0)
    if not ped then
        return
    end
    setElementDimension(ped, 65000)
    setElementFrozen(ped, true)
    setElementCollisionsEnabled(ped, false)
    avatar.ped = ped
    local ok, preview = pcall(function()
        return exports.object_preview:createObjectPreview(ped, 0, 0, 180, 0, 0, 100, 100, false, false, true)
    end)
    if ok and preview then
        avatar.preview = preview
    end
end

local function drawAvatar(skin, x, y, size, name)
    UI.roundRect(x, y, size, size, px(9), tocolor(22, 34, 52, 255), true)
    if avatar.preview then
        pcall(function()
            exports.object_preview:setProjection(avatar.preview, x, y, size, size, false)
        end)
    else
        UI.gradient(x + 1, y + 1, size - 2, size - 2, { 30, 46, 68, 255 }, { 10, 17, 28, 255 }, true, true)
        UI.text(tostring(name or "?"), x, y + size * 0.1, size, size * 0.5,
            theme.gold, 1.45 * (UI.scale or 1), "default-bold", "center", "center", true, true)
        UI.text("SKIN " .. UI.fa(skin or 7), x, y + size - px(17), size, px(13),
            theme.dim, 0.5 * (UI.scale or 1), "default", "center", "center", true, true)
    end
    UI.outline(x, y, size, size, theme.gold, 1, true)
end

-- Formatting ----------------------------------------------------------------

local function dateOf(stamp)
    stamp = tonumber(stamp)
    if not stamp or stamp <= 0 then
        return "ثبت نشده"
    end
    local time = getRealTime(stamp)
    return string.format("%04d/%02d/%02d", time.year + 1900, time.month + 1, time.monthday)
end

local function dateTimeOf(stamp)
    stamp = tonumber(stamp)
    if not stamp or stamp <= 0 then
        return "ثبت نشده"
    end
    local time = getRealTime(stamp)
    return string.format("%04d/%02d/%02d - %02d:%02d", time.year + 1900, time.month + 1,
        time.monthday, time.hour, time.minute)
end

local function playtimeText(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if hours > 0 then
        return UI.fa(hours) .. " ساعت و " .. UI.fa(minutes) .. " دقیقه"
    end
    return UI.fa(minutes) .. " دقیقه"
end

local function orDash(value)
    if value == nil or value == "" or value == false then
        return "ثبت نشده"
    end
    return tostring(value)
end

-- Small pieces --------------------------------------------------------------

local function drawRow(label, value, x, y, width, valueColor)
    UI.text(label, x, y, width * 0.46, px(24), theme.dim,
        0.68 * (UI.scale or 1), "default", "right", "center", true, true)
    UI.text(value, x + width * 0.44, y, width * 0.56, px(24), valueColor or theme.text,
        0.72 * (UI.scale or 1), "default-bold", "left", "center", true, true)
    UI.rect(x, y + px(24), width, 1, tocolor(38, 54, 75, 120), true)
end

local function drawPill(text, x, y, gold, width)
    local scale = 0.6 * (UI.scale or 1)
    local w = width or (UI.textW(text, scale) + px(18))
    UI.roundRect(x, y, w, px(20), px(9), gold and tocolor(57, 45, 24, 245) or tocolor(29, 48, 70, 235), true)
    UI.outline(x, y, w, px(20), gold and tocolor(118, 90, 44, 255) or tocolor(51, 74, 101, 255), 1, true)
    UI.text(text, x, y, w, px(20), gold and theme.gold or tocolor(184, 201, 220, 255),
        scale, "default-bold", "center", "center", true, true)
    return w
end

local function drawCard(x, y, w, h, accent)
    UI.roundRect(x, y, w, h, px(10), tocolor(18, 29, 46, 232), true)
    UI.outline(x, y, w, h, theme.line, 1, true)
    UI.roundRect(x, y, px(3), h, px(1.5), accent or theme.gold, true)
end

local function sectionTitle(title, subtitle, x, y, width)
    UI.text(title, x, y, width, px(20), theme.text, 0.82 * (UI.scale or 1),
        "default-bold", "right", "center", true, true)
    if subtitle then
        UI.text(subtitle, x, y, width, px(20), theme.dim, 0.56 * (UI.scale or 1),
            "default", "left", "center", true, true)
    end
end

-- Tabs ----------------------------------------------------------------------

local function drawTabs(x, y, width)
    local cursor = x + width
    for _, tab in ipairs(tabs) do
        local label = tab.label
        if tab.id == "vehicles" then
            label = label .. " (" .. UI.fa(state.vehicleCount or 0) .. ")"
        end
        local textScale = 0.72 * (UI.scale or 1)
        local w = UI.textW(label, textScale) + px(26)
        cursor = cursor - w
        local active = state.tab == tab.id
        local hovered = UI.hover(cursor, y, w, px(34))
        if active then
            UI.rect(cursor + px(6), y + px(31), w - px(12), 2, theme.gold, true)
        elseif hovered then
            UI.rect(cursor + px(6), y + px(31), w - px(12), 1, theme.lineSoft, true)
        end
        UI.text(label, cursor, y, w, px(30), active and theme.gold or (hovered and theme.text or theme.muted),
            textScale, active and "default-bold" or "default", "center", "center", true, true)
        if UI.click(cursor, y, w, px(34)) and state.tab ~= tab.id then
            state.tab = tab.id
            state.scroll = 0
        end
    end
    UI.rect(x, y + px(34), width, 1, theme.lineSoft, true)
end

-- Tab bodies ----------------------------------------------------------------

local function bodyHeight(profile)
    if state.tab == "vehicles" then
        local count = #(profile.vehicles or {})
        return math.max(px(120), count * px(58)) + px(56)
    elseif state.tab == "properties" then
        return px(200)
    elseif state.tab == "records" then
        return px(260)
    end
    return px(286)
end

local function drawOverview(profile, x, y, width)
    local columnGap = px(14)
    local columnWidth = (width - columnGap) / 2
    local rightX = x + columnWidth + columnGap
    local leftX = x
    local cardHeight = px(212)

    drawCard(rightX, y, columnWidth, cardHeight, theme.gold)
    sectionTitle("مشخصات فردی", "PERSONAL", rightX + px(14), y + px(10), columnWidth - px(28))
    local rowY = y + px(38)
    local rowWidth = columnWidth - px(28)
    drawRow("نام شخصیت", orDash(profile.name), rightX + px(14), rowY, rowWidth)
    drawRow("حساب کاربری", orDash(profile.account), rightX + px(14), rowY + px(28), rowWidth)
    drawRow("عضو از", dateOf(profile.createdAt), rightX + px(14), rowY + px(56), rowWidth)
    drawRow("آخرین ورود", dateTimeOf(profile.lastLogin), rightX + px(14), rowY + px(84), rowWidth)
    drawRow("مجموع ورود", profile.logins and profile.logins > 0 and (UI.fa(profile.logins) .. " بار") or "ثبت نشده",
        rightX + px(14), rowY + px(112), rowWidth)
    drawRow("زمان بازی کل", playtimeText(profile.playtime), rightX + px(14), rowY + px(140), rowWidth, theme.gold)

    drawCard(leftX, y, columnWidth, cardHeight, theme.blue)
    sectionTitle("وضعیت و فعالیت", "STATUS", leftX + px(14), y + px(10), columnWidth - px(28))
    drawRow("فکشن", orDash(profile.faction), leftX + px(14), rowY, rowWidth)
    drawRow("رنک فکشن", orDash(profile.rankName), leftX + px(14), rowY + px(28), rowWidth)
    local status
    if profile.dead then
        status = "بیهوش"
    elseif profile.jailed then
        status = "زندانی"
    elseif profile.onDuty then
        status = "در حال خدمت"
    else
        status = "آزاد"
    end
    local statusColor = (profile.jailed or profile.dead) and theme.red or theme.green
    drawRow("وضعیت", status, leftX + px(14), rowY + px(56), rowWidth, statusColor)
    drawRow("منطقه", orDash(profile.zone), leftX + px(14), rowY + px(84), rowWidth)
    drawRow("سلامت / زره", UI.fa(math.floor(profile.health or 0)) .. "٪ / "
        .. UI.fa(math.floor(profile.armor or 0)) .. "٪", leftX + px(14), rowY + px(112), rowWidth)
    drawRow("رتبه مدیریتی", UI.tierName(profile.tier), leftX + px(14), rowY + px(140), rowWidth)

    local rulesY = y + cardHeight + px(12)
    drawCard(x, rulesY, width, px(66), theme.green)
    sectionTitle("قوانین عضویت", "FACTION & CITY JOB", x + px(14), rulesY + px(8), width - px(28))
    UI.text("هر بازیکن فقط عضو یک فکشن می‌شود و در کنار آن می‌تواند برای شغل‌های شهرداری ثبت‌نام کند.",
        x + px(14), rulesY + px(32), width - px(28), px(24), theme.muted,
        0.66 * (UI.scale or 1), "default", "right", "center", true, true)
end

local function drawVehicles(profile, x, y, width, viewHeight)
    drawCard(x, y, width, viewHeight, theme.gold)
    sectionTitle("خودروهای ثبت‌شده به نام شما",
        UI.fa(#(profile.vehicles or {})) .. " VEHICLES", x + px(14), y + px(8), width - px(28))

    local list = profile.vehicles or {}
    local listTop = y + px(40)
    local listHeight = viewHeight - px(52)
    local rowHeight = px(52)

    if #list == 0 then
        UI.text("هنوز خودرویی به نام این حساب ثبت نشده است.", x, listTop, width, listHeight,
            theme.dim, 0.85 * (UI.scale or 1), "default", "center", "center", true, true)
        return
    end

    local scroll = math.min(state.scroll, math.max(0, #list * rowHeight - listHeight))
    for index, vehicle in ipairs(list) do
        local rowY = listTop + (index - 1) * rowHeight - scroll
        if rowY + rowHeight > listTop and rowY < listTop + listHeight then
            UI.roundRect(x + px(12), rowY, width - px(24), rowHeight - px(6), px(7),
                tocolor(13, 22, 35, 225), true)
            UI.text("🚘", x + width - px(52), rowY, px(34), rowHeight - px(6),
                theme.gold, 0.95 * (UI.scale or 1), "default-bold", "center", "center", true, true)
            local name = getVehicleNameFromModel(tonumber(vehicle.model) or 400) or ("مدل " .. tostring(vehicle.model))
            UI.text(name, x + px(120), rowY + px(2), width - px(190), px(24), theme.text,
                0.8 * (UI.scale or 1), "default-bold", "right", "center", true, true)
            UI.text("پلاک: " .. orDash(vehicle.plate) .. "  ·  شناسه: #V-"
                .. UI.fa(vehicle.id or 0), x + px(120), rowY + px(24), width - px(190), px(20),
                theme.dim, 0.6 * (UI.scale or 1), "default", "right", "center", true, true)
            local health = math.max(0, math.min(1000, tonumber(vehicle.health) or 0))
            drawPill("سالم " .. UI.fa(math.floor(health / 10)) .. "٪", x + px(16), rowY + px(14), false, px(74))
        end
    end

    if #list * rowHeight > listHeight then
        local trackHeight = listHeight
        local thumbHeight = math.max(px(24), trackHeight * (listHeight / (#list * rowHeight)))
        local maxScroll = math.max(1, #list * rowHeight - listHeight)
        local thumbY = listTop + (trackHeight - thumbHeight) * (math.min(state.scroll, maxScroll) / maxScroll)
        UI.roundRect(x + px(6), listTop, px(3), trackHeight, px(1.5), tocolor(40, 55, 78, 140), true)
        UI.roundRect(x + px(6), thumbY, px(3), thumbHeight, px(1.5), theme.gold, true)
    end
end

local function drawProperties(profile, x, y, width, viewHeight)
    drawCard(x, y, width, viewHeight, theme.blue)
    sectionTitle("املاک و محل سکونت", "PROPERTIES", x + px(14), y + px(8), width - px(28))
    UI.text("🏠", x, y + viewHeight * 0.3, width, px(40), theme.gold,
        1.4 * (UI.scale or 1), "default-bold", "center", "center", true, true)
    UI.text("سیستم املاک هنوز برای این سرور فعال نشده است.", x, y + viewHeight * 0.3 + px(44),
        width, px(24), theme.text, 0.8 * (UI.scale or 1), "default-bold", "center", "center", true, true)
    UI.text("به محض راه‌اندازی، خانه‌ها و اجاره‌های این حساب در همین بخش از دیتابیس نمایش داده می‌شود.",
        x + px(30), y + viewHeight * 0.3 + px(70), width - px(60), px(40), theme.dim,
        0.65 * (UI.scale or 1), "default", "center", "center", true, true)
end

local function drawRecordsColumns(profile, x, y, width)
    local gap = px(14)
    local columnWidth = (width - gap) / 2
    local rightX = x + columnWidth + gap
    local cardHeight = px(230)
    local rowY = y + px(38)
    local rowWidth = columnWidth - px(28)

    drawCard(rightX, y, columnWidth, cardHeight, theme.gold)
    sectionTitle("سوابق حساب", "ACCOUNT", rightX + px(14), y + px(10), columnWidth - px(28))
    drawRow("تاریخ ساخت حساب", dateOf(profile.createdAt), rightX + px(14), rowY, rowWidth)
    drawRow("آخرین ورود", dateTimeOf(profile.lastLogin), rightX + px(14), rowY + px(28), rowWidth)
    drawRow("مجموع زمان بازی", playtimeText(profile.playtime), rightX + px(14), rowY + px(56), rowWidth)
    drawRow("مجموع دفعات ورود", profile.logins and profile.logins > 0 and (UI.fa(profile.logins) .. " بار") or "ثبت نشده",
        rightX + px(14), rowY + px(84), rowWidth)
    drawRow("حساب بانکی", profile.bankAccount and ("#" .. UI.fa(profile.bankAccount)) or "ثبت نشده",
        rightX + px(14), rowY + px(112), rowWidth)
    drawRow("رتبه مدیریتی", UI.tierName(profile.tier), rightX + px(14), rowY + px(140), rowWidth)

    drawCard(x, y, columnWidth, cardHeight, theme.blue)
    sectionTitle("وضعیت و مجوزها", "STATUS", x + px(14), y + px(10), columnWidth - px(28))
    drawRow("سلامت", UI.fa(math.floor(profile.health or 0)) .. "٪", x + px(14), rowY, rowWidth)
    drawRow("زره", UI.fa(math.floor(profile.armor or 0)) .. "٪", x + px(14), rowY + px(28), rowWidth)
    drawRow("پینگ", UI.fa(profile.ping or 0) .. " ms", x + px(14), rowY + px(56), rowWidth)
    drawRow("منطقه", orDash(profile.zone), x + px(14), rowY + px(84), rowWidth)
    drawRow("اینتریر / دایمنشن", UI.fa(profile.interior or 0) .. " / " .. UI.fa(profile.dimension or 0),
        x + px(14), rowY + px(112), rowWidth)
    drawRow("اسکین شهروندی", "SKIN " .. UI.fa(profile.citizenSkin or 7), x + px(14), rowY + px(140), rowWidth)
end

-- Panel ---------------------------------------------------------------------

local function drawProfile(profile, rect)
    if type(profile) ~= "table" then
        UI.text("اطلاعات پروفایل هنوز از سرور نرسیده است.", rect.x, rect.y, rect.w, rect.h,
            theme.dim, 0.9 * (UI.scale or 1), "default", "center", "center", true, true)
        return
    end

    syncAvatar(profile.citizenSkin)
    state.vehicleCount = #(profile.vehicles or {})

    local width = rect.w
    local x = rect.x

    -- Identity --------------------------------------------------------------
    local identityHeight = px(106)
    drawCard(x, rect.y, width, identityHeight, theme.gold)
    local avatarSize = px(76)
    local avatarX = x + width - avatarSize - px(16)
    local avatarY = rect.y + px(15)
    drawAvatar(profile.citizenSkin, avatarX, avatarY, avatarSize, profile.name)

    local nameWidth = width * 0.34
    local nameRight = avatarX - px(16)
    local nameX = nameRight - nameWidth
    UI.text(orDash(profile.name), nameX, rect.y + px(12), nameWidth, px(28), theme.text,
        1.05 * (UI.scale or 1), "default-bold", "right", "center", true, true)

    local pillY = rect.y + px(44)
    local cursor = nameRight
    local pills = {
        { text = "زمان بازی: " .. playtimeText(profile.playtime), gold = true },
        { text = "عضو از " .. dateOf(profile.createdAt), gold = false },
    }
    for _, pill in ipairs(pills) do
        local scale = 0.6 * (UI.scale or 1)
        local w = UI.textW(pill.text, scale) + px(18)
        cursor = cursor - w
        drawPill(pill.text, cursor, pillY, pill.gold, w)
        cursor = cursor - px(6)
    end

    local onlineColor = profile.dead and theme.red or theme.green
    local onlineText = profile.dead and "● بیهوش" or (profile.jailed and "● زندانی" or "● آنلاین در سرور")
    UI.text(onlineText, nameX, rect.y + px(74), nameWidth, px(20), onlineColor,
        0.62 * (UI.scale or 1), "default-bold", "right", "center", true, true)

    -- Status box on the left side of the identity card.
    local statusX = x + px(16)
    local statusWidth = math.max(0, nameX - statusX - px(18))
    if statusWidth > px(200) then
        local cellWidth = (statusWidth - px(12)) / 2
        local cells = {
            { label = "وضعیت فکشن", value = orDash(profile.faction), gold = true },
            { label = "درجه / رنک", value = orDash(profile.rankName), gold = false },
            { label = "وضعیت خدمت", value = profile.onDuty and "در حال خدمت" or "آزاد", gold = false },
            { label = "شماره بانکی", value = profile.bankAccount and ("#" .. UI.fa(profile.bankAccount)) or "ثبت نشده", gold = false },
        }
        for index, cell in ipairs(cells) do
            local column = (index - 1) % 2
            local row = math.floor((index - 1) / 2)
            local cellX = statusX + column * (cellWidth + px(12))
            local cellY = rect.y + px(14) + row * px(40)
            UI.text(cell.label, cellX, cellY, cellWidth, px(16), theme.dim,
                0.55 * (UI.scale or 1), "default", "right", "center", true, true)
            UI.text(cell.value, cellX, cellY + px(15), cellWidth, px(20),
                cell.gold and theme.gold or theme.text,
                0.72 * (UI.scale or 1), "default-bold", "right", "center", true, true)
        end
    end

    -- Stats -----------------------------------------------------------------
    local statsY = rect.y + identityHeight + px(10)
    local statsHeight = px(74)
    local statGap = px(8)
    local statWidth = (width - statGap * 3) / 4
    local stats = {
        { label = "موجودی نقدی", value = UI.money(profile.money), note = "پول همراه بازیکن", gold = false },
        { label = "موجودی بانک", value = UI.money(profile.bank), note = "حساب بانکی", gold = true },
        { label = "زمان بازی کل", value = playtimeText(profile.playtime), note = "مجموع حضور در سرور", gold = false },
        { label = "دارایی‌ها", value = UI.fa(#(profile.vehicles or {})) .. " خودرو",
            note = "املاک: " .. UI.fa(#(profile.properties or {})), gold = false },
    }
    for index, stat in ipairs(stats) do
        local statX = x + width - (index - 1) * (statWidth + statGap) - statWidth
        drawCard(statX, statsY, statWidth, statsHeight, stat.gold and theme.gold or theme.line)
        UI.text(stat.label, statX + px(12), statsY + px(8), statWidth - px(24), px(16),
            theme.muted, 0.58 * (UI.scale or 1), "default", "right", "center", true, true)
        UI.text(stat.value, statX + px(12), statsY + px(26), statWidth - px(24), px(24),
            stat.gold and theme.gold or theme.text, 0.76 * (UI.scale or 1),
            "default-bold", "right", "center", true, true)
        UI.text(stat.note, statX + px(12), statsY + px(50), statWidth - px(24), px(16),
            theme.dim, 0.52 * (UI.scale or 1), "default", "right", "center", true, true)
    end

    -- Tabs ------------------------------------------------------------------
    local tabsY = statsY + statsHeight + px(10)
    drawTabs(x, tabsY, width)

    -- Body ------------------------------------------------------------------
    local bodyY = tabsY + px(38)
    local bodyViewHeight = rect.y + rect.h - bodyY
    if bodyViewHeight < px(40) then
        return
    end

    local totalHeight = bodyHeight(profile)
    state.scrollMax = math.max(0, totalHeight - bodyViewHeight)
    if state.scroll > state.scrollMax then
        state.scroll = state.scrollMax
    end

    if state.tab == "vehicles" then
        drawVehicles(profile, x, bodyY, width, bodyViewHeight)
    elseif state.tab == "properties" then
        drawProperties(profile, x, bodyY, width, bodyViewHeight)
    elseif state.tab == "records" then
        drawRecordsColumns(profile, x, bodyY, width)
    else
        drawOverview(profile, x, bodyY, width)
    end
end

UI.setPanel("profile", {
    title = "اطلاعات شخصیت",
    navTitle = "پروفایل من",
    key = "F1",
    subtitle = "اطلاعات این صفحه مستقیماً از دیتابیس سرور خوانده می‌شود.",
    footer = "F1 یا Escape برای بستن  •  چرخ ماوس برای پیمایش فهرست خودروها",
    refreshEvery = 60000,
    onOpen = function()
        state.tab = "overview"
        state.scroll = 0
    end,
    onData = function(payload)
        if type(payload) ~= "table" then
            return
        end
        syncAvatar(payload.citizenSkin)
        if state.tab == "overview" then
            state.scroll = 0
        end
    end,
    onWheel = function(direction)
        state.scroll = math.max(0, math.min(state.scrollMax, state.scroll + direction * px(34)))
    end,
    render = function(rect)
        drawProfile(UI.state.profile, rect)
    end,
})

addEventHandler("onClientResourceStop", resourceRoot, function()
    releaseAvatar()
end)
