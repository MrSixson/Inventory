--[[
Caspian UI - Ticket Center (F2 for players, /adminticket for staff).
The panel never decides permissions on its own: every snapshot and every action
is validated again by server/tickets.lua.
]]

local UI = CaspianUI
local theme = UI.theme

local palette = {
    green = { 83, 205, 149 },
    amber = { 241, 186, 88 },
    red = { 238, 105, 115 },
    blue = { 88, 155, 246 },
    muted = { 157, 170, 193 },
    gold = { 226, 180, 88 },
    purple = { 180, 132, 233 },
}

local statusMeta = {
    open = { label = "باز", color = palette.green },
    in_progress = { label = "در حال بررسی", color = palette.amber },
    closed = { label = "بسته‌شده", color = palette.muted },
}

local priorityMeta = {
    normal = { label = "عادی", color = palette.blue },
    important = { label = "مهم", color = palette.amber },
    urgent = { label = "فوری", color = palette.red },
}

local mode = "player"
local playerTab = 1
local formCategory
local formPriority = "عادی"
local playerOpenId
local selectedId
local adminFilter = ""
local adminStatus = "all"
local adminPriority = "all"
local adminSort = "new"
local closeConfirmId, closeConfirmAt
local scroll = { playerList = 0, adminList = 0, messages = 0 }
local detailSentAt = 0
local lastSnapshot = 0

local fieldPool = {}
local fieldsThisFrame = {}
local fieldsLive = false

local function scale(value)
    return value * (UI.scale or 1)
end

local function timeText(timestamp)
    timestamp = tonumber(timestamp) or 0
    if timestamp <= 0 then
        return "—"
    end
    local real = getRealTime(timestamp)
    return string.format("%04d/%02d/%02d · %02d:%02d", real.year + 1900, real.month + 1,
        real.monthday, real.hour, real.minute)
end

local function shortTime(timestamp)
    local real = getRealTime(tonumber(timestamp) or 0)
    return string.format("%02d:%02d", real.hour, real.minute)
end

local function badge(label, x, y, colors, textScale)
    local text = UI.fa(label)
    local textScaleValue = textScale or 0.62
    local width = UI.textW(text, scale(textScaleValue)) + UI.px(16)
    local height = UI.px(18)
    UI.roundRect(x, y, width, height, UI.px(4),
        tocolor(colors[1], colors[2], colors[3], 42), true)
    UI.outline(x, y, width, height, tocolor(colors[1], colors[2], colors[3], 120), 1, true)
    UI.text(text, x, y, width, height, tocolor(colors[1], colors[2], colors[3], 255),
        scale(textScaleValue), "default-bold", "center", "center", true, true)
    return width
end

local function chip(label, x, y, width, height, active, activeColor)
    local colors = activeColor or palette.gold
    local hovered = UI.hover(x, y, width, height)
    local fill = active and tocolor(colors[1], colors[2], colors[3], 40)
        or (hovered and theme.surfaceHover or theme.surface)
    UI.roundRect(x, y, width, height, UI.px(6), fill, true)
    UI.outline(x, y, width, height,
        active and tocolor(colors[1], colors[2], colors[3], 220) or theme.line, 1, true)
    UI.text(label, x + UI.px(4), y, width - UI.px(8), height,
        active and tocolor(colors[1], colors[2], colors[3], 255) or theme.muted,
        scale(0.7), "default-bold", "center", "center", true, true)
    return UI.click(x, y, width, height)
end

local function fieldValue(key)
    local element = fieldPool[key]
    if isElement(element) then
        return guiGetText(element)
    end
    return ""
end

local function clearField(key)
    local element = fieldPool[key]
    if isElement(element) then
        guiSetText(element, "")
    end
end

local function clearAllFields()
    for _, element in pairs(fieldPool) do
        if isElement(element) then
            guiSetText(element, "")
            guiSetVisible(element, false)
            if UI.focusedField == element then
                UI.focusedField = nil
                UI.editActive = false
            end
        end
    end
    fieldsThisFrame = {}
    fieldsLive = false
end

-- One invisible GUI edit per field; the visible box is drawn with dx so every
-- panel keeps the same look. Only fields drawn this frame stay clickable.
local function editField(key, x, y, width, height, placeholder, maxLength, wrapped)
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
    guiEditSetMaxLength(element, maxLength or 120)

    fieldsLive = true
    local focused = UI.focusedField == element
    UI.roundRect(x, y, width, height, UI.px(6), tocolor(8, 12, 22, 235), true)
    UI.outline(x, y, width, height, focused and theme.gold or theme.line, 1, true)

    local value = guiGetText(element)
    if value == "" then
        local placeholderScale = scale(0.72)
        -- A multi-line box shows the placeholder at the top, single line boxes are centred.
        local top = wrapped and (y + UI.px(8)) or y
        local boxHeight = wrapped and (height - UI.px(16)) or height
        dxDrawText(placeholder or "", x + UI.px(12), top, x + width - UI.px(12), top + boxHeight,
            theme.dim, placeholderScale, "default", "right", wrapped and "top" or "center",
            true, true, true, false, true)
    elseif wrapped then
        dxDrawText(value, x + UI.px(12), y + UI.px(8), x + width - UI.px(12), y + height - UI.px(8),
            theme.text, scale(0.74), "default", "right", "top", true, true, true, false, true)
    else
        UI.text(value, x + UI.px(12), y, width - UI.px(24), height, theme.text,
            scale(0.74), "default-bold", "right", "center", true, true)
    end
    UI.click(x, y, width, height)
    return value
end

local function fieldsEnd()
    for key, element in pairs(fieldPool) do
        if isElement(element) and not fieldsThisFrame[key] then
            guiSetVisible(element, false)
        end
    end
    fieldsThisFrame = {}
end

local function requestDetail(ticketId)
    if not ticketId then
        return
    end
    triggerServerEvent("caspian:tickets:detail", resourceRoot, ticketId)
    detailSentAt = getTickCount()
end

local function detailTicket()
    local detail = UI.state.ticketDetail
    local wanted = mode == "admin" and selectedId or playerOpenId
    if not wanted or type(detail) ~= "table" or type(detail.ticket) ~= "table" then
        return nil, nil
    end
    if tonumber(detail.ticket.id) ~= tonumber(wanted) then
        return nil, nil
    end
    return detail.ticket, detail.messages or {}
end

local function conversationHeight(messages, width)
    local textScale = scale(0.72)
    local lineHeight = dxGetFontHeight(textScale, "default")
    local bubbleWidth = math.max(UI.px(120), width * 0.8)
    local total = 0
    for _, message in ipairs(messages) do
        local body = tostring(message.body or "")
        local lines = math.max(1, math.ceil(dxGetTextWidth(body, textScale, "default")
            / math.max(40, bubbleWidth - UI.px(24))))
        total = total + lines * lineHeight + UI.px(42) + UI.px(8)
    end
    return total, bubbleWidth, lineHeight
end

local function conversation(messages, x, y, width, height, emptyText)
    local total, bubbleWidth, lineHeight = conversationHeight(messages, width)
    local maxScroll = math.max(0, total - height)
    if UI.wheel ~= 0 then
        scroll.messages = math.max(0, math.min(maxScroll, scroll.messages - UI.wheel * UI.px(36)))
        UI.wheel = 0
    end
    scroll.messages = math.max(0, math.min(maxScroll, scroll.messages))

    if #messages == 0 then
        UI.text(emptyText or "پیامی ثبت نشده است.", x, y, width, height, theme.dim,
            scale(0.8), "default", "center", "center", true, true)
        return
    end

    local cursor = y + height - total + scroll.messages
    for _, message in ipairs(messages) do
        local body = tostring(message.body or "")
        local textScale = scale(0.72)
        local lines = math.max(1, math.ceil(dxGetTextWidth(body, textScale, "default")
            / math.max(40, bubbleWidth - UI.px(24))))
        local bubbleHeight = lines * lineHeight + UI.px(42)
        local fromAdmin = message.sender_type == "admin"
        local bubbleX = fromAdmin and (x + width - bubbleWidth) or x
        if cursor >= y - 1 and cursor + bubbleHeight <= y + height + 1 then
            UI.roundRect(bubbleX, cursor, bubbleWidth, bubbleHeight, UI.px(7),
                fromAdmin and tocolor(48, 40, 25, 245) or tocolor(22, 38, 57, 245), true)
            UI.outline(bubbleX, cursor, bubbleWidth, bubbleHeight,
                fromAdmin and tocolor(120, 96, 46, 160) or tocolor(54, 79, 108, 170), 1, true)
            UI.text(tostring(message.sender_name or (fromAdmin and "پشتیبانی" or "بازیکن"))
                .. " · " .. UI.fa(shortTime(message.created_at)),
                bubbleX + UI.px(10), cursor + UI.px(4), bubbleWidth - UI.px(20), UI.px(18),
                fromAdmin and theme.gold or theme.blue, scale(0.6), "default-bold", "right", "center", true, true)
            dxDrawText(body, bubbleX + UI.px(10), cursor + UI.px(22),
                bubbleX + bubbleWidth - UI.px(10), cursor + bubbleHeight - UI.px(8),
                theme.text, textScale, "default", "right", "top", true, true, true, false, true)
        end
        cursor = cursor + bubbleHeight + UI.px(8)
    end
end

local function drawStatCard(x, y, width, height, label, value, hint, colors)
    UI.roundRect(x, y, width, height, UI.px(8), tocolor(17, 27, 43, 245), true)
    UI.outline(x, y, width, height, theme.line, 1, true)
    UI.roundRect(x, y, UI.px(3), height, UI.px(1.5), tocolor(colors[1], colors[2], colors[3], 255), true)
    UI.text(label, x + UI.px(12), y + UI.px(5), width - UI.px(24), UI.px(16), theme.muted,
        scale(0.64), "default", "right", "center", true, true)
    UI.text(UI.fa(value or 0), x + UI.px(12), y + UI.px(19), width - UI.px(24), UI.px(24),
        theme.text, scale(1.0), "default-bold", "right", "center", true, true)
    if hint then
        UI.text(hint, x + UI.px(12), y + height - UI.px(16), width - UI.px(24), UI.px(14),
            theme.dim, scale(0.56), "default", "left", "center", true, true)
    end
end

-- Player view ---------------------------------------------------------------

local playerTabs = { "ثبت تیکت جدید", "تیکت‌های من", "راهنمای پشتیبانی" }

local function submitTicket()
    if not formCategory then
        UI.notify("ابتدا دسته‌بندی درخواست را انتخاب کنید.", "warn")
        return
    end
    local subject = fieldValue("subject")
    local body = fieldValue("body")
    if #subject < 3 then
        UI.notify("موضوع تیکت را کامل بنویسید.", "warn")
        return
    end
    if #body < 12 then
        UI.notify("توضیحات تیکت باید حداقل ۱۲ نویسه باشد.", "warn")
        return
    end
    triggerServerEvent("caspian:tickets:create", resourceRoot, formCategory, formPriority,
        subject, body, fieldValue("evidence"), fieldValue("contact"))
end

local function renderNewTicket(rect, cardY, cardHeight)
    local gap = UI.px(12)
    local formWidth = rect.w * 0.62
    local guideWidth = rect.w - formWidth - gap

    local card = UI.card(rect.x + rect.w - formWidth, cardY, formWidth, cardHeight,
        "ایجاد درخواست جدید", palette.gold, "NEW SUPPORT TICKET")
    local x = card.x
    local width = card.w
    local y = card.y

    local labelScale = scale(0.66)
    UI.text("دسته‌بندی درخواست", x, y, width, UI.px(14), theme.muted, labelScale,
        "default-bold", "right", "center", true, true)
    y = y + UI.px(16)

    local categories = (UI.state.ticket and UI.state.ticket.categories) or {}
    local columns = 4
    local chipGap = UI.px(5)
    local chipWidth = (width - chipGap * (columns - 1)) / columns
    for index, name in ipairs(categories) do
        local column = (index - 1) % columns
        local row = math.floor((index - 1) / columns)
        local chipX = x + width - chipWidth - column * (chipWidth + chipGap)
        local chipY = y + row * UI.px(30)
        if chip(name, chipX, chipY, chipWidth, UI.px(26), formCategory == name) then
            formCategory = name
        end
    end
    y = y + math.ceil(#categories / columns) * UI.px(30) + UI.px(6)

    UI.text("موضوع تیکت", x, y, width, UI.px(14), theme.muted, labelScale,
        "default-bold", "right", "center", true, true)
    y = y + UI.px(16)
    editField("subject", x, y, width, UI.px(28), "مثلاً مشکل ورود به سرور", 70)
    y = y + UI.px(34)

    UI.text("اولویت درخواست", x, y, width, UI.px(14), theme.muted, labelScale,
        "default-bold", "right", "center", true, true)
    y = y + UI.px(16)
    local priorities = { "عادی", "مهم", "فوری" }
    local priorityWidth = (width - UI.px(10)) / 3
    for index, name in ipairs(priorities) do
        local colors = index == 3 and palette.red or (index == 2 and palette.amber or palette.blue)
        local priorityX = x + width - priorityWidth - (index - 1) * (priorityWidth + UI.px(5))
        if chip(name, priorityX, y, priorityWidth, UI.px(26), formPriority == name, colors) then
            formPriority = name
        end
    end
    y = y + UI.px(32)

    UI.text("توضیحات کامل", x, y, width, UI.px(14), theme.muted, labelScale,
        "default-bold", "right", "center", true, true)
    y = y + UI.px(16)
    editField("body", x, y, width, UI.px(70),
        "مشکل یا درخواستت رو با جزئیات بنویس؛ زمان، مکان و نام بازیکن‌های مربوطه رو ذکر کن.", 1500, true)
    y = y + UI.px(76)

    local half = (width - gap) / 2
    editField("evidence", x + width - half, y, half, UI.px(28), "لینک مدرک (اختیاری)", 300)
    editField("contact", x, y, width - half - gap, UI.px(28), "راه ارتباطی / دیسکورد", 50)
    y = y + UI.px(36)

    local submitWidth = UI.px(180)
    if UI.pressed("ثبت درخواست و ایجاد تیکت", x + width - submitWidth, y, submitWidth, UI.px(30),
            { primary = true, textScale = 0.68 }) then
        submitTicket()
    end
    if UI.pressed("پاک کردن فرم", x + width - submitWidth - UI.px(96), y, UI.px(90), UI.px(30),
            { textScale = 0.66 }) then
        clearAllFields()
        formCategory = nil
        formPriority = "عادی"
    end

    local guide = UI.card(rect.x, cardY, guideWidth, cardHeight, "قبل از ثبت تیکت", palette.blue,
        "QUICK GUIDE")
    local steps = {
        { "دسته‌بندی درست", "موضوع مرتبط، درخواست را سریع‌تر به بخش مناسب می‌رساند." },
        { "توضیح کامل", "نام بازیکن، زمان اتفاق و جزئیات لازم را بنویس." },
        { "مدرک معتبر", "برای گزارش‌ها لینک اسکرین‌شات یا ویدیو بگذار." },
        { "پیگیری از «تیکت‌های من»", "برای یک موضوع، چند تیکت تکراری نساز." },
    }
    local stepY = guide.y
    for index, step in ipairs(steps) do
        UI.roundRect(guide.x + guide.w - UI.px(22), stepY, UI.px(20), UI.px(20), UI.px(5),
            tocolor(60, 47, 24, 235), true)
        UI.text(UI.fa(index), guide.x + guide.w - UI.px(22), stepY, UI.px(20), UI.px(20),
            theme.gold, scale(0.62), "default-bold", "center", "center", true, true)
        UI.text(step[1], guide.x, stepY, guide.w - UI.px(28), UI.px(16), theme.text,
            scale(0.7), "default-bold", "right", "center", true, true)
        dxDrawText(step[2], guide.x, stepY + UI.px(17), guide.x + guide.w - UI.px(28),
            stepY + UI.px(52), theme.dim, scale(0.62), "default", "right", "top", true, true, true, false, true)
        stepY = stepY + UI.px(52)
    end

    UI.roundRect(guide.x, guide.y + guide.h - UI.px(64), guide.w, UI.px(58), UI.px(6),
        tocolor(40, 35, 23, 235), true)
    dxDrawText("ثبت تیکت به معنی پاسخ فوری نیست. از ارسال پیام تکراری و توهین به تیم پشتیبانی خودداری کن.",
        guide.x + UI.px(10), guide.y + guide.h - UI.px(58), guide.x + guide.w - UI.px(10),
        guide.y + guide.h - UI.px(8), tocolor(228, 201, 142, 255), scale(0.6), "default",
        "right", "center", true, true, true, false, true)
end

local function renderTicketList(rect, cardY, cardHeight)
    local tickets = (UI.state.ticket and UI.state.ticket.tickets) or {}
    local card = UI.card(rect.x, cardY, rect.w, cardHeight, "تیکت‌های من", palette.gold,
        UI.fa(#tickets) .. " درخواست ثبت‌شده")

    local rowHeight = UI.px(64)
    local maxScroll = math.max(0, #tickets * rowHeight - card.h)
    if UI.wheel ~= 0 then
        scroll.playerList = math.max(0, math.min(maxScroll, scroll.playerList - UI.wheel * rowHeight))
        UI.wheel = 0
    end
    scroll.playerList = math.max(0, math.min(maxScroll, scroll.playerList))

    if #tickets == 0 then
        UI.text("هنوز تیکتی ثبت نکردی. از بخش «ثبت تیکت جدید» درخواستت را ارسال کن.",
            card.x, card.y, card.w, card.h, theme.dim, scale(0.85), "default", "center", "center", true, true)
        return
    end

    for index, ticket in ipairs(tickets) do
        local rowY = card.y + (index - 1) * rowHeight - scroll.playerList
        if rowY + rowHeight >= card.y and rowY <= card.y + card.h then
            local hovered = UI.hover(card.x, rowY, card.w, rowHeight - UI.px(6))
            UI.roundRect(card.x, rowY, card.w, rowHeight - UI.px(6), UI.px(7),
                hovered and theme.surfaceHover or theme.surface, true)
            UI.outline(card.x, rowY, card.w, rowHeight - UI.px(6), theme.lineSoft, 1, true)

            local status = statusMeta[ticket.status] or statusMeta.open
            local priority = priorityMeta[ticket.priority] or priorityMeta.normal
            local badgeY = rowY + UI.px(9)
            local edge = card.x + card.w - UI.px(10)
            edge = edge - badge(status.label,
                edge - (UI.textW(UI.fa(status.label), scale(0.62)) + UI.px(16)), badgeY, status.color) - UI.px(5)
            badge(priority.label,
                edge - (UI.textW(UI.fa(priority.label), scale(0.62)) + UI.px(16)), badgeY, priority.color)

            UI.text(tostring(ticket.subject or "—"), card.x + UI.px(120), rowY + UI.px(6),
                card.w - UI.px(240), UI.px(20), theme.text, scale(0.82), "default-bold",
                "right", "center", true, true)
            UI.text("#" .. UI.fa(ticket.id) .. " · " .. tostring(ticket.category or "—"),
                card.x + UI.px(120), rowY + UI.px(24), card.w - UI.px(240), UI.px(16),
                theme.muted, scale(0.62), "default", "right", "center", true, true)
            local replyText = ticket.last_admin_body
                and ("آخرین پاسخ " .. tostring(ticket.last_admin_name or "ادمین") .. ": "
                    .. tostring(ticket.last_admin_body))
                or "هنوز پاسخ ادمین ثبت نشده است."
            UI.text(replyText, card.x + UI.px(12), rowY + UI.px(40), card.w - UI.px(150), UI.px(16),
                ticket.last_admin_body and theme.gold or theme.dim, scale(0.6), "default",
                "right", "center", true, true)
            UI.text(UI.fa(timeText(ticket.created_at)), card.x + UI.px(12), rowY + UI.px(9),
                UI.px(104), UI.px(16), theme.dim, scale(0.58), "default", "left", "center", true, true)
            if UI.click(card.x, rowY, card.w, rowHeight - UI.px(6)) then
                playerOpenId = ticket.id
                scroll.messages = 0
                requestDetail(ticket.id)
            end
        end
    end
end

local function renderPlayerDetail(rect, cardY, cardHeight)
    local ticket, messages = detailTicket()
    local card = UI.card(rect.x, cardY, rect.w, cardHeight, "جزئیات تیکت", palette.gold,
        ticket and ("#" .. UI.fa(ticket.id)) or "در حال بارگذاری...")

    if not ticket then
        UI.text("در حال دریافت اطلاعات تیکت...", card.x, card.y, card.w, card.h, theme.dim,
            scale(0.85), "default", "center", "center", true, true)
        if UI.pressed("بازگشت به فهرست", card.x + card.w - UI.px(120), card.y,
                UI.px(114), UI.px(22), { textScale = 0.62 }) then
            playerOpenId = nil
        end
        return
    end

    if UI.pressed("بازگشت", card.x, card.y - UI.px(1),
            UI.px(70), UI.px(22), { textScale = 0.62 }) then
        playerOpenId = nil
        return
    end

    local status = statusMeta[ticket.status] or statusMeta.open
    local priority = priorityMeta[ticket.priority] or priorityMeta.normal
    UI.text(tostring(ticket.subject or "—"), card.x, card.y, card.w - UI.px(84), UI.px(20),
        theme.text, scale(0.9), "default-bold", "right", "center", true, true)

    local metaY = card.y + UI.px(24)
    local edge = card.x + card.w - UI.px(10)
    edge = edge - badge(status.label,
        edge - (UI.textW(UI.fa(status.label), scale(0.62)) + UI.px(16)), metaY, status.color) - UI.px(5)
    badge(priority.label,
        edge - (UI.textW(UI.fa(priority.label), scale(0.62)) + UI.px(16)), metaY, priority.color)
    UI.text(tostring(ticket.category or "—") .. " · " .. UI.fa(timeText(ticket.created_at)),
        card.x, metaY, card.w - UI.px(200), UI.px(18), theme.muted, scale(0.62), "default",
        "right", "center", true, true)

    local infoY = card.y + UI.px(50)
    UI.roundRect(card.x, infoY, card.w, UI.px(34), UI.px(6), tocolor(12, 20, 32, 235), true)
    local assigned = ticket.assigned_name and ("ادمین مسئول: " .. tostring(ticket.assigned_name))
        or "در انتظار دریافت توسط پشتیبانی"
    UI.text(assigned, card.x + UI.px(10), infoY, card.w - UI.px(20), UI.px(34),
        ticket.assigned_name and theme.gold or theme.dim, scale(0.66), "default", "right", "center", true, true)
    if ticket.evidence and ticket.evidence ~= "" then
        UI.text("مدرک: " .. tostring(ticket.evidence), card.x + UI.px(10), infoY + UI.px(36),
            card.w - UI.px(20), UI.px(16), theme.blue, scale(0.58), "default", "left", "center", true, true)
    end

    local replyHeight = UI.px(66)
    local conversationY = infoY + UI.px(58)
    local conversationH = card.y + card.h - replyHeight - conversationY - UI.px(6)
    conversation(messages, card.x, conversationY, card.w, math.max(UI.px(40), conversationH),
        "گفت‌وگویی ثبت نشده است.")

    local replyY = card.y + card.h - replyHeight
    if ticket.status == "closed" then
        UI.roundRect(card.x, replyY, card.w, replyHeight - UI.px(4), UI.px(6),
            tocolor(28, 26, 24, 235), true)
        UI.text("این تیکت بسته شده است؛ امکان ارسال پیام جدید وجود ندارد.",
            card.x, replyY, card.w, replyHeight - UI.px(4), theme.muted, scale(0.72),
            "default", "center", "center", true, true)
    else
        local sendWidth = UI.px(120)
        editField("player_reply", card.x + sendWidth + UI.px(8), replyY,
            card.w - sendWidth - UI.px(8), UI.px(34), "پاسخ خود را بنویسید...", 1500)
        if UI.pressed("ارسال پاسخ", card.x, replyY, sendWidth, UI.px(34),
                { primary = true, textScale = 0.68 }) then
            local text = fieldValue("player_reply")
            if #text < 2 then
                UI.notify("متن پاسخ خیلی کوتاه است.", "warn")
            else
                triggerServerEvent("caspian:tickets:reply", resourceRoot, ticket.id, text)
            end
        end
    end
end

local function renderGuide(rect, cardY, cardHeight)
    local gap = UI.px(12)
    local width = (rect.w - gap) / 2
    local rules = UI.card(rect.x + rect.w - width, cardY, width, cardHeight, "قوانین استفاده", palette.gold)
    local rulesList = {
        "برای هر موضوع یک تیکت جدا ثبت کن.",
        "اطلاعات و مدرک درست ارائه بده.",
        "رفتار محترمانه داشته باش؛ اسپم مجاز نیست.",
        "تا زمان رسیدگی، تیکت تکراری نساز.",
    }
    local y = rules.y
    for index, text in ipairs(rulesList) do
        UI.roundRect(rules.x + rules.w - UI.px(22), y, UI.px(20), UI.px(20), UI.px(5),
            tocolor(60, 47, 24, 235), true)
        UI.text(UI.fa(index), rules.x + rules.w - UI.px(22), y, UI.px(20), UI.px(20),
            theme.gold, scale(0.62), "default-bold", "center", "center", true, true)
        UI.text(text, rules.x, y, rules.w - UI.px(30), UI.px(20), theme.muted, scale(0.7),
            "default", "right", "center", true, true)
        y = y + UI.px(34)
    end

    local statuses = UI.card(rect.x, cardY, width, cardHeight, "وضعیت‌های تیکت", palette.blue)
    local rows = {
        { "open", "در انتظار بررسی تیم پشتیبانی" },
        { "in_progress", "کارشناس در حال رسیدگی است" },
        { "closed", "رسیدگی پایان یافته است" },
    }
    local rowY = statuses.y
    for _, row in ipairs(rows) do
        local meta = statusMeta[row[1]]
        badge(meta.label, statuses.x + statuses.w - UI.textW(UI.fa(meta.label), scale(0.62)) - UI.px(16),
            rowY + UI.px(2), meta.color)
        UI.text(row[2], statuses.x, rowY, statuses.w - UI.px(120), UI.px(22), theme.muted,
            scale(0.66), "default", "right", "center", true, true)
        rowY = rowY + UI.px(34)
    end
    UI.text("پاسخ‌های تیم پشتیبانی در بخش «تیکت‌های من» و داخل گفت‌وگوی همان تیکت نمایش داده می‌شود.",
        statuses.x, statuses.y + UI.px(112), statuses.w, UI.px(60), theme.dim, scale(0.64),
        "default", "right", "top", true, true)
end

local function renderPlayer(rect, data)
    local tickets = data.tickets or {}
    local stats = data.stats or {}
    local metricsHeight = UI.px(56)
    local tabsHeight = UI.px(32)
    local gap = UI.px(10)

    local bannerHeight = UI.px(44)
    UI.roundRect(rect.x, rect.y, rect.w, bannerHeight, UI.px(8), tocolor(26, 22, 14, 240), true)
    UI.outline(rect.x, rect.y, rect.w, bannerHeight, tocolor(90, 72, 40, 200), 1, true)
    UI.roundRect(rect.x + rect.w - UI.px(4), rect.y + UI.px(8), UI.px(3), bannerHeight - UI.px(16),
        UI.px(1.5), theme.gold, true)
    UI.text("به مرکز پشتیبانی کاسپین خوش آمدی", rect.x + UI.px(12), rect.y + UI.px(6),
        rect.w - UI.px(24), UI.px(16), theme.gold, scale(0.7), "default-bold", "right", "center", true, true)
    UI.text("تیکت ثبت کن و پاسخ تیم پشتیبانی را از همین پنل پیگیری کن.", rect.x + UI.px(12),
        rect.y + UI.px(23), rect.w - UI.px(24), UI.px(16), theme.muted, scale(0.62),
        "default", "right", "center", true, true)

    local metricsY = rect.y + bannerHeight + gap
    local metricGap = UI.px(9)
    local metricWidth = (rect.w - metricGap * 2) / 3
    drawStatCard(rect.x + rect.w - metricWidth, metricsY, metricWidth, metricsHeight,
        "تیکت‌های من", stats.total or #tickets, "مجموع درخواست‌ها", palette.gold)
    drawStatCard(rect.x + rect.w - metricWidth * 2 - metricGap, metricsY, metricWidth, metricsHeight,
        "در انتظار پاسخ", (stats.open or 0) + (stats.inProgress or 0), "باز و در حال بررسی", palette.amber)
    drawStatCard(rect.x, metricsY, metricWidth, metricsHeight, "رسیدگی‌شده",
        stats.closed or 0, "تیکت‌های بسته‌شده", palette.green)

    local tabsY = metricsY + metricsHeight + gap
    local tabWidth = rect.w / #playerTabs
    for index, label in ipairs(playerTabs) do
        local x = rect.x + rect.w - tabWidth * index
        local active = playerTab == index
        local hovered = UI.hover(x, tabsY, tabWidth, tabsHeight)
        local title = label
        if index == 2 then
            title = label .. " (" .. UI.fa(#tickets) .. ")"
        end
        UI.text(title, x, tabsY, tabWidth, tabsHeight,
            active and theme.gold or (hovered and theme.text or theme.muted),
            scale(0.74), "default-bold", "center", "center", true, true)
        if active then
            UI.rect(x + tabWidth * 0.2, tabsY + tabsHeight - UI.px(2), tabWidth * 0.6, UI.px(2), theme.gold, true)
        end
        if UI.click(x, tabsY, tabWidth, tabsHeight) then
            playerTab = index
            playerOpenId = nil
        end
    end
    UI.rect(rect.x, tabsY + tabsHeight - 1, rect.w, 1, theme.lineSoft, true)

    local contentY = tabsY + tabsHeight + UI.px(8)
    local contentHeight = rect.y + rect.h - contentY
    if playerTab == 1 then
        renderNewTicket(rect, contentY, contentHeight)
    elseif playerTab == 2 then
        if playerOpenId then
            renderPlayerDetail(rect, contentY, contentHeight)
        else
            renderTicketList(rect, contentY, contentHeight)
        end
    else
        renderGuide(rect, contentY, contentHeight)
    end
end

-- Staff view ----------------------------------------------------------------

local function filteredTickets(data)
    local list = {}
    local needle = adminFilter:lower()
    for _, ticket in ipairs(data.tickets or {}) do
        local statusOK = adminStatus == "all" or ticket.status == adminStatus
        local priorityOK = adminPriority == "all" or ticket.priority == adminPriority
        if statusOK and priorityOK then
            local haystack = (tostring(ticket.subject or "") .. " " .. tostring(ticket.player_name or "")
                .. " " .. tostring(ticket.account or "") .. " " .. tostring(ticket.id or "")
                .. " " .. tostring(ticket.category or "")):lower()
            if needle == "" or haystack:find(needle, 1, true) then
                list[#list + 1] = ticket
            end
        end
    end
    table.sort(list, function(a, b)
        local left, right = tonumber(a.created_at) or 0, tonumber(b.created_at) or 0
        if adminSort == "old" then
            return left < right
        end
        return left > right
    end)
    return list
end

local function renderAdminList(rect, data, x, y, width, height)
    local card = UI.card(x, y, width, height, "صندوق تیکت‌ها", palette.gold,
        UI.fa(#(data.tickets or {})) .. " تیکت")
    adminFilter = editField("admin_search", card.x, card.y, card.w, UI.px(26), "جستجو: موضوع، نام یا ID...", 40)

    local filterY = card.y + UI.px(31)
    local statusOptions = {
        { "all", "همه" }, { "open", "باز" },
        { "in_progress", "بررسی" }, { "closed", "بسته" },
    }
    local filterWidth = (card.w - UI.px(9)) / 4
    for index, option in ipairs(statusOptions) do
        local optionX = card.x + card.w - filterWidth - (index - 1) * (filterWidth + UI.px(3))
        if chip(option[2], optionX, filterY, filterWidth, UI.px(22), adminStatus == option[1]) then
            adminStatus = option[1]
        end
    end

    local priorityY = filterY + UI.px(26)
    local priorityOptions = { { "all", "همه اولویت‌ها" }, { "urgent", "فوری" }, { "important", "مهم" }, { "normal", "عادی" } }
    local sortWidth = UI.px(70)
    local priorityWidth = (card.w - sortWidth - UI.px(9)) / 4
    for index, option in ipairs(priorityOptions) do
        local optionX = card.x + card.w - priorityWidth - (index - 1) * (priorityWidth + UI.px(3))
        local color = option[1] == "urgent" and palette.red
            or (option[1] == "important" and palette.amber or palette.gold)
        if chip(option[2], optionX, priorityY, priorityWidth, UI.px(22), adminPriority == option[1], color) then
            adminPriority = option[1]
        end
    end
    if chip(adminSort == "new" and "جدیدترین" or "قدیمی‌ترین", card.x, priorityY, sortWidth, UI.px(22), true, palette.blue) then
        adminSort = adminSort == "new" and "old" or "new"
    end

    local list = filteredTickets(data)
    local listTop = priorityY + UI.px(30)
    local listHeight = card.y + card.h - listTop
    local rowHeight = UI.px(62)
    local maxScroll = math.max(0, #list * rowHeight - listHeight)
    if UI.wheel ~= 0 then
        scroll.adminList = math.max(0, math.min(maxScroll, scroll.adminList - UI.wheel * UI.px(40)))
        UI.wheel = 0
    end
    scroll.adminList = math.max(0, math.min(maxScroll, scroll.adminList))

    if #list == 0 then
        UI.text("تیکتی با این فیلتر پیدا نشد.", card.x, listTop, card.w, listHeight,
            theme.dim, scale(0.76), "default", "center", "center", true, true)
        return
    end

    for index, ticket in ipairs(list) do
        local rowY = listTop + (index - 1) * rowHeight - scroll.adminList
        if rowY + rowHeight >= listTop and rowY <= listTop + listHeight then
            local selected = selectedId == ticket.id
            local hovered = UI.hover(card.x, rowY, card.w, rowHeight - UI.px(4))
            UI.roundRect(card.x, rowY, card.w, rowHeight - UI.px(4), UI.px(6),
                selected and tocolor(46, 34, 17, 240) or (hovered and theme.surfaceHover or theme.surface), true)
            if selected then
                UI.roundRect(card.x + card.w - UI.px(3), rowY + UI.px(6), UI.px(3), rowHeight - UI.px(16),
                    UI.px(1.5), theme.gold, true)
            end
            local priority = priorityMeta[ticket.priority] or priorityMeta.normal
            local status = statusMeta[ticket.status] or statusMeta.open
            badge(priority.label, card.x + card.w - UI.px(8) - UI.textW(UI.fa(priority.label), scale(0.6)) - UI.px(14),
                rowY + UI.px(6), priority.color, 0.58)
            UI.text(tostring(ticket.subject or "—"), card.x + UI.px(10), rowY + UI.px(5),
                card.w - UI.px(90), UI.px(18), theme.text, scale(0.76), "default-bold",
                "right", "center", true, true)
            UI.text(tostring(ticket.player_name or ticket.account or "—") .. " · "
                .. tostring(ticket.category or "—"), card.x + UI.px(10), rowY + UI.px(23),
                card.w - UI.px(20), UI.px(16), theme.muted, scale(0.6), "default", "right",
                "center", true, true)
            UI.text("#" .. UI.fa(ticket.id) .. " · " .. UI.fa(timeText(ticket.created_at)),
                card.x + UI.px(10), rowY + UI.px(40), card.w - UI.px(110), UI.px(16),
                theme.dim, scale(0.56), "default", "right", "center", true, true)
            badge(status.label, card.x + card.w - UI.px(8) - UI.textW(UI.fa(status.label), scale(0.6)) - UI.px(14),
                rowY + UI.px(38), status.color, 0.58)
            if UI.click(card.x, rowY, card.w, rowHeight - UI.px(4)) then
                selectedId = ticket.id
                scroll.messages = 0
                requestDetail(ticket.id)
            end
        end
    end
end

local function renderAdminDetail(rect, data, x, y, width, height)
    UI.roundRect(x, y, width, height, UI.px(9), tocolor(15, 21, 35, 240), true)
    UI.outline(x, y, width, height, theme.line, 1, true)
    UI.roundRect(x + width - UI.px(4), y + UI.px(8), UI.px(3), UI.px(34), UI.px(1.5), palette.gold, true)
    UI.text("جزئیات تیکت", x + UI.px(14), y + UI.px(6), width - UI.px(28), UI.px(18),
        theme.text, scale(0.9), "default-bold", "right", "center", true, true)
    if not selectedId then
        UI.text("یک تیکت را از فهرست انتخاب کنید تا جزئیات، گفت‌وگو و اقدامات نمایش داده شود.",
            x + UI.px(20), y + UI.px(50), width - UI.px(40), height - UI.px(70),
            theme.dim, scale(0.82), "default", "center", "center", true, true)
        return
    end

    local ticket, messages = detailTicket()
    if not ticket then
        UI.text("در حال دریافت اطلاعات تیکت...", x + UI.px(20), y + UI.px(50),
            width - UI.px(40), height - UI.px(70), theme.dim, scale(0.82), "default",
            "center", "center", true, true)
        return
    end

    local me = data.me or {}
    local tier = tonumber(me.tier) or 0
    local account = me.account
    local status = statusMeta[ticket.status] or statusMeta.open
    local priority = priorityMeta[ticket.priority] or priorityMeta.normal
    local closed = ticket.status == "closed"
    local assignedToMe = ticket.assigned_account == account
    local assignedToOther = ticket.assigned_account and not assignedToMe

    -- Header line
    UI.text(tostring(ticket.subject or "—"), x + UI.px(14), y + UI.px(26), width - UI.px(28), UI.px(20),
        theme.text, scale(0.9), "default-bold", "right", "center", true, true)
    local badgeX = x + width - UI.px(14)
    badgeX = badgeX - badge(status.label, badgeX - UI.textW(UI.fa(status.label), scale(0.6)) - UI.px(14),
        y + UI.px(28), status.color, 0.58) - UI.px(4)
    badge(priority.label, badgeX - UI.textW(UI.fa(priority.label), scale(0.6)) - UI.px(14),
        y + UI.px(28), priority.color, 0.58)

    -- Action row
    local actionY = y + UI.px(50)
    local actionHeight = UI.px(28)
    local actionX = x + width - UI.px(14)
    local function actionButton(label, buttonWidth, options)
        actionX = actionX - buttonWidth
        local clicked = UI.pressed(label, actionX, actionY, buttonWidth, actionHeight,
            options or { textScale = 0.64 })
        actionX = actionX - UI.px(5)
        return clicked
    end

    if not closed and (not assignedToOther or tier >= 4) then
        if actionButton("RECON PLAYER", UI.px(108), { textScale = 0.6 }) then
            triggerServerEvent("caspian:tickets:action", resourceRoot, "recon", ticket.id)
        end
    end

    if closed then
        if tier >= 3 and actionButton("بازگشایی تیکت", UI.px(96), { textScale = 0.62 }) then
            triggerServerEvent("caspian:tickets:action", resourceRoot, "reopen", ticket.id)
        end
    else
        if not ticket.assigned_account then
            if actionButton("دریافت تیکت", UI.px(86), { primary = true, textScale = 0.64 }) then
                triggerServerEvent("caspian:tickets:action", resourceRoot, "claim", ticket.id)
            end
        elseif assignedToMe then
            actionButton("دریافت‌شده توسط شما", UI.px(120), { disabled = true, textScale = 0.58 })
        else
            actionButton("در اختیار " .. tostring(ticket.assigned_name or "ادمین"), UI.px(130),
                { disabled = true, textScale = 0.56 })
        end

        if closeConfirmId == ticket.id and getTickCount() - (closeConfirmAt or 0) < 6000 then
            if actionButton("تأیید بستن؟", UI.px(84), { textScale = 0.64, color = tocolor(90, 40, 44, 255) }) then
                triggerServerEvent("caspian:tickets:action", resourceRoot, "close", ticket.id)
                closeConfirmId = nil
            end
        else
            if actionButton("اتمام تیکت", UI.px(80), { textScale = 0.64, color = tocolor(70, 36, 40, 255) }) then
                if assignedToOther and tier < 4 then
                    UI.notify("این تیکت در اختیار ادمین دیگری است.", "warn")
                else
                    closeConfirmId = ticket.id
                    closeConfirmAt = getTickCount()
                end
            end
        end
    end

    -- Player info boxes
    local infoY = actionY + actionHeight + UI.px(6)
    local infoGap = UI.px(6)
    local infoWidth = (width - UI.px(28) - infoGap * 3) / 4
    local infos = {
        { "نام بازیکن", tostring(ticket.player_name or "—") },
        { "Player ID", "#" .. UI.fa(ticket.player_id or 0) },
        { "تاریخ ثبت", UI.fa(timeText(ticket.created_at)) },
        { "ادمین مسئول", tostring(ticket.assigned_name or "—") },
    }
    for index, info in ipairs(infos) do
        local infoX = x + width - UI.px(14) - infoWidth - (index - 1) * (infoWidth + infoGap)
        UI.roundRect(infoX, infoY, infoWidth, UI.px(32), UI.px(5), tocolor(12, 20, 32, 235), true)
        UI.outline(infoX, infoY, infoWidth, UI.px(32), theme.lineSoft, 1, true)
        UI.text(info[1], infoX + UI.px(6), infoY + UI.px(2), infoWidth - UI.px(12), UI.px(13),
            theme.dim, scale(0.54), "default", "right", "center", true, true)
        UI.text(info[2], infoX + UI.px(6), infoY + UI.px(15), infoWidth - UI.px(12), UI.px(14),
            theme.text, scale(0.6), "default-bold", "right", "center", true, true)
    end

    -- Assignee chips (senior staff only)
    local assignY = infoY + UI.px(37)
    local assignHeight = UI.px(0)
    if tier >= 4 and not closed then
        assignHeight = UI.px(22)
        UI.text("واگذاری:", x + width - UI.px(14), assignY, UI.px(52), assignHeight, theme.dim,
            scale(0.56), "default", "right", "center", true, true)
        local staff = data.staff or {}
        local chipX = x + width - UI.px(70)
        local chipWidth = UI.px(74)
        for index, member in ipairs(staff) do
            if index > 6 then break end
            chipX = chipX - chipWidth - UI.px(4)
            if chipX < x + UI.px(14) then break end
            local active = ticket.assigned_account == member.account
            if chip(tostring(member.name), chipX, assignY, chipWidth, assignHeight, active, palette.blue) then
                triggerServerEvent("caspian:tickets:action", resourceRoot, "assign", ticket.id, member.account)
            end
        end
    end

    -- Conversation
    local conversationY = assignY + assignHeight + UI.px(4)
    local replyHeight = closed and UI.px(34) or UI.px(64)
    local conversationH = y + height - replyHeight - conversationY - UI.px(8)
    conversation(messages, x + UI.px(12), conversationY, width - UI.px(24),
        math.max(UI.px(40), conversationH), "گفت‌وگویی ثبت نشده است.")

    local replyY = y + height - replyHeight
    if closed then
        UI.text("تیکت بسته شده است؛ ارسال پیام جدید غیرفعال است.", x, replyY, width, replyHeight,
            theme.muted, scale(0.66), "default", "center", "center", true, true)
    else
        local sendWidth = UI.px(110)
        local canReply = not assignedToOther or tier >= 4
        editField("admin_reply", x + UI.px(14) + sendWidth + UI.px(8), replyY,
            width - UI.px(28) - sendWidth - UI.px(8), UI.px(34),
            canReply and "پاسخ خود را برای ثبت در تاریخچه بنویسید..." or "این تیکت در اختیار ادمین دیگری است.",
            1500)
        if UI.pressed("ارسال پاسخ", x + UI.px(14), replyY, sendWidth, UI.px(34),
                { primary = canReply, disabled = not canReply, textScale = 0.66 }) and canReply then
            local text = fieldValue("admin_reply")
            if #text < 2 then
                UI.notify("متن پاسخ خیلی کوتاه است.", "warn")
            else
                triggerServerEvent("caspian:tickets:reply", resourceRoot, ticket.id, text)
            end
        end
    end
end

local function renderAdmin(rect, data)
    local stats = data.stats or {}
    local metricsHeight = UI.px(52)
    local gap = UI.px(9)
    local metricWidth = (rect.w - gap * 3) / 4
    drawStatCard(rect.x + rect.w - metricWidth, rect.y, metricWidth, metricsHeight,
        "کل تیکت‌ها", stats.total or 0, "تمام درخواست‌ها", palette.gold)
    drawStatCard(rect.x + rect.w - metricWidth * 2 - gap, rect.y, metricWidth, metricsHeight,
        "تیکت‌های باز", stats.open or 0, "نیازمند رسیدگی", palette.green)
    drawStatCard(rect.x + rect.w - metricWidth * 3 - gap * 2, rect.y, metricWidth, metricsHeight,
        "در حال بررسی", stats.inProgress or 0, "در اختیار ادمین‌ها", palette.amber)
    drawStatCard(rect.x, rect.y, metricWidth, metricsHeight, "بسته‌شده", stats.closed or 0,
        "فوری فعال: " .. UI.fa(stats.urgent or 0), palette.muted)

    local mainY = rect.y + metricsHeight + UI.px(10)
    local mainHeight = rect.y + rect.h - mainY
    local listWidth = rect.w * 0.36
    renderAdminList(rect, data, rect.x + rect.w - listWidth, mainY, listWidth, mainHeight)
    renderAdminDetail(rect, data, rect.x, mainY, rect.w - listWidth - gap, mainHeight)
end

-- Panel ---------------------------------------------------------------------

UI.setPanel("ticket", {
    title = "مرکز پشتیبانی",
    navTitle = "Ticket Center",
    key = "F2",
    subtitle = "ثبت و پیگیری تیکت • پشتیبانی کاسپین",
    refreshEvery = 8000,
    canOpen = function()
        return UI.isAuthed()
    end,
    deniedMessage = "برای استفاده از مرکز پشتیبانی ابتدا وارد حساب خود شوید.",
    onOpen = function()
        mode = UI.ticketAdminMode and "admin" or "player"
        UI.ticketAdminMode = false
        playerOpenId = nil
        selectedId = nil
        closeConfirmId = nil
        adminFilter = ""
        adminStatus = "all"
        adminPriority = "all"
        adminSort = "new"
        scroll.playerList, scroll.adminList, scroll.messages = 0, 0, 0
        clearAllFields()
        detailSentAt = 0
        lastSnapshot = 0
    end,
    onData = function()
        lastSnapshot = getTickCount()
    end,
    render = function(rect)
        local data = UI.state.ticket or {}
        if mode == "admin" and data.isAdmin == false then
            mode = "player"
        end

        local now = getTickCount()
        if selectedId and now - detailSentAt > 7000 then
            requestDetail(selectedId)
        end
        if playerOpenId and now - detailSentAt > 7000 then
            requestDetail(playerOpenId)
        end

        if mode == "admin" then
            renderAdmin(rect, data)
        else
            renderPlayer(rect, data)
        end
        fieldsEnd()
    end,
})

local function resetForm()
    clearAllFields()
    formCategory = nil
    formPriority = "عادی"
    playerTab = 2
    playerOpenId = nil
    scroll.playerList = 0
end

addEvent("caspian:tickets:created", true)
addEventHandler("caspian:tickets:created", root, function()
    resetForm()
end)

addEvent("caspian:tickets:replied", true)
addEventHandler("caspian:tickets:replied", root, function()
    if mode == "admin" then
        clearField("admin_reply")
    else
        clearField("player_reply")
    end
end)

addEventHandler("onClientElementDataChange", localPlayer, function(key)
    if key == "caspian:authenticated" and getElementData(localPlayer, key) ~= true then
        clearAllFields()
    end
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    for _, element in pairs(fieldPool) do
        if isElement(element) then
            destroyElement(element)
        end
    end
    fieldPool = {}
end)

addEventHandler("onClientRender", root, function()
    if UI.openId ~= "ticket" and fieldsLive then
        clearAllFields()
    end
end)
