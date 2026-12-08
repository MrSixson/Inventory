--[[
Caspian Ticket Center - backend.
Every ownership check, staff permission, ticket lock and validation happens on
the server. The client only ever receives the tickets it is allowed to see and
can never change another account's ticket.
]]

local api = CaspianUiServer or {}
local ticketDb
local lastCreate, lastMessage = {}, {}

local categoryList = {
    "مشکل فنی و باگ",
    "گزارش تخلف بازیکن",
    "اعتراض به مجازات",
    "مشکل حساب کاربری",
    "مشکل مالی و پرداخت",
    "درخواست راهنمایی",
    "پیشنهاد و انتقاد",
    "سایر موارد",
}

local categories = {}
for _, name in ipairs(categoryList) do
    categories[name] = true
end

local priorities = { ["عادی"] = "normal", ["مهم"] = "important", ["فوری"] = "urgent" }

local function clean(value, max)
    if type(value) ~= "string" then
        return nil
    end
    value = value:gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if value == "" or #value > max then
        return nil
    end
    return value
end

local function accountOf(player)
    return api.accountNameOf and api.accountNameOf(player) or nil
end

local function displayName(player)
    return getPlayerName(player):gsub("#%x%x%x%x%x%x", "")
end

local function isStaff(player)
    return api.isReady and api.isReady(player)
        and getElementData(player, "caspian:admin:duty") == true
        and api.adminTier and api.adminTier(player) > 0
        and api.hasPermission and api.hasPermission(player, "ticket")
end

local function send(player, message, kind)
    if api.notify then
        api.notify(player, message, kind or "info")
    end
end

local function now()
    return getRealTime().timestamp
end

local function rows(query, ...)
    if not ticketDb then
        return {}
    end
    local handle = dbQuery(ticketDb, query, ...)
    if not handle then
        return {}
    end
    return dbPoll(handle, -1) or {}
end

local function logActivity(ticketId, player, action, details)
    dbExec(ticketDb, [[INSERT INTO ticket_activity
        (ticket_id, account, actor_name, action, details, created_at) VALUES (?, ?, ?, ?, ?, ?)]],
        ticketId, accountOf(player) or "system", displayName(player), action, details or "", now())
    if api.audit then
        api.audit(player, "ticket." .. tostring(action), "#" .. tostring(ticketId), details or "", "ok")
    end
end

local function findOnlineByAccount(account)
    if type(account) ~= "string" or account == "" then
        return nil
    end
    for _, player in ipairs(getElementsByType("player")) do
        if accountOf(player) == account then
            return player
        end
    end
    return nil
end

-- Tells the ticket owner (when online) that staff answered or closed it and
-- refreshes their panel immediately instead of waiting for the poll timer.
local function notifyOwner(account, message, kind)
    local owner = findOnlineByAccount(account)
    if not owner then
        return
    end
    send(owner, message, kind)
    if api.sendTicketSnapshot then
        api.sendTicketSnapshot(owner)
    end
end

local messageColumns = [[
    (SELECT COUNT(*) FROM ticket_messages m WHERE m.ticket_id = t.id) AS message_count,
    (SELECT m.body FROM ticket_messages m WHERE m.ticket_id = t.id AND m.sender_type = 'admin'
        ORDER BY m.id DESC LIMIT 1) AS last_admin_body,
    (SELECT m.sender_name FROM ticket_messages m WHERE m.ticket_id = t.id AND m.sender_type = 'admin'
        ORDER BY m.id DESC LIMIT 1) AS last_admin_name,
    (SELECT m.created_at FROM ticket_messages m WHERE m.ticket_id = t.id AND m.sender_type = 'admin'
        ORDER BY m.id DESC LIMIT 1) AS last_admin_at
]]

local function normalize(row)
    if not row then
        return nil
    end
    row.id = tonumber(row.id) or 0
    row.created_at = tonumber(row.created_at) or 0
    row.updated_at = tonumber(row.updated_at) or 0
    row.closed_at = tonumber(row.closed_at) or 0
    row.player_id = tonumber(row.player_id) or 0
    row.message_count = tonumber(row.message_count) or 0
    row.last_admin_at = tonumber(row.last_admin_at) or 0
    row.assigned_account = (row.assigned_account ~= "" and row.assigned_account) or nil
    row.assigned_name = (row.assigned_name ~= "" and row.assigned_name) or nil
    row.closed_account = (row.closed_account ~= "" and row.closed_account) or nil
    row.closed_name = (row.closed_name ~= "" and row.closed_name) or nil
    return row
end

local function ticketMessages(ticketId)
    local list = rows([[SELECT id, sender_type, sender_name, body, created_at
        FROM ticket_messages WHERE ticket_id = ? ORDER BY id ASC]], ticketId)
    for _, message in ipairs(list) do
        message.id = tonumber(message.id) or 0
        message.created_at = tonumber(message.created_at) or 0
    end
    return list
end

local function fetchTicket(ticketId)
    return normalize(rows([[SELECT t.*, ]] .. messageColumns .. [[
        FROM tickets t WHERE t.id = ?]], ticketId)[1])
end

local function canView(player, staff, ticket, account)
    if not ticket then
        return false
    end
    return staff or (account ~= nil and ticket.account == account)
end

local function statsFor(account, staff)
    local stats = { total = 0, open = 0, inProgress = 0, closed = 0, urgent = 0 }
    local result
    if staff then
        result = rows([[SELECT status, priority, COUNT(*) AS total FROM tickets
            GROUP BY status, priority]])
    else
        result = rows([[SELECT status, priority, COUNT(*) AS total FROM tickets
            WHERE account = ? GROUP BY status, priority]], account or "")
    end
    for _, row in ipairs(result) do
        local count = tonumber(row.total) or 0
        stats.total = stats.total + count
        if row.status == "open" then
            stats.open = stats.open + count
        elseif row.status == "in_progress" then
            stats.inProgress = stats.inProgress + count
        elseif row.status == "closed" then
            stats.closed = stats.closed + count
        end
        if row.priority == "urgent" and row.status ~= "closed" then
            stats.urgent = stats.urgent + count
        end
    end
    return stats
end

local function staffList()
    local list = {}
    for _, player in ipairs(getElementsByType("player")) do
        if isStaff(player) then
            list[#list + 1] = {
                account = accountOf(player),
                name = displayName(player),
                tier = api.adminTier(player),
            }
        end
    end
    table.sort(list, function(a, b)
        if (a.tier or 0) ~= (b.tier or 0) then
            return (a.tier or 0) > (b.tier or 0)
        end
        return tostring(a.name):lower() < tostring(b.name):lower()
    end)
    return list
end

local function snapshot(player)
    local staff = isStaff(player)
    local account = accountOf(player)
    local list
    if staff then
        list = rows([[SELECT t.*, ]] .. messageColumns .. [[
            FROM tickets t
            ORDER BY CASE t.status WHEN 'open' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END,
            t.updated_at DESC LIMIT 300]])
    else
        list = rows([[SELECT t.*, ]] .. messageColumns .. [[
            FROM tickets t WHERE t.account = ? ORDER BY t.updated_at DESC LIMIT 100]], account or "")
    end
    for _, row in ipairs(list) do
        normalize(row)
    end
    return {
        isAdmin = staff,
        me = {
            name = displayName(player),
            account = account,
            tier = api.adminTier and api.adminTier(player) or 0,
            canAssign = (api.adminTier and api.adminTier(player) or 0) >= 4,
        },
        tickets = list,
        stats = statsFor(account, staff),
        staff = staff and staffList() or {},
        categories = categoryList,
        priorities = { "عادی", "مهم", "فوری" },
        serverTime = now(),
    }
end

-- Compact report list + counters for the admin control center.
function api.ticketReportSummary(limit)
    local stats = { total = 0, open = 0, inProgress = 0, closed = 0, urgent = 0 }
    for _, row in ipairs(rows([[SELECT status, priority, COUNT(*) AS total FROM tickets
        GROUP BY status, priority]])) do
        local count = tonumber(row.total) or 0
        stats.total = stats.total + count
        if row.status == "open" then
            stats.open = stats.open + count
        elseif row.status == "in_progress" then
            stats.inProgress = stats.inProgress + count
        elseif row.status == "closed" then
            stats.closed = stats.closed + count
        end
        if row.priority == "urgent" and row.status ~= "closed" then
            stats.urgent = stats.urgent + count
        end
    end
    local list = rows([[SELECT id, player_name, category, subject, priority, status,
            assigned_name, created_at, updated_at
        FROM tickets
        ORDER BY CASE status WHEN 'open' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END,
            updated_at DESC LIMIT ?]], math.max(1, math.min(80, tonumber(limit) or 40)))
    for _, row in ipairs(list) do
        row.id = tonumber(row.id) or 0
        row.created_at = tonumber(row.created_at) or 0
        row.updated_at = tonumber(row.updated_at) or 0
        row.assigned_name = (row.assigned_name ~= "" and row.assigned_name) or nil
    end
    return { stats = stats, list = list }
end

function api.sendTicketSnapshot(player)
    if not player or not isElement(player) or not api.isReady(player) then
        return
    end
    triggerClientEvent(player, "caspian:ui:data", player, "ticket", snapshot(player))
end

local function sendDetail(player, ticketId)
    local staff = isStaff(player)
    local account = accountOf(player)
    local ticket = fetchTicket(tonumber(ticketId))
    if not canView(player, staff, ticket, account) then
        triggerClientEvent(player, "caspian:ui:data", player, "ticketDetail", { ticket = false })
        return
    end
    triggerClientEvent(player, "caspian:ui:data", player, "ticketDetail", {
        ticket = ticket,
        messages = ticketMessages(ticket.id),
        serverTime = now(),
    })
end

addEvent("caspian:tickets:mode", true)
addEventHandler("caspian:tickets:mode", root, function(adminMode)
    local player = client
    if not player or not api.isReady(player) then
        return
    end
    setElementData(player, "caspian:ticketAdminMode", adminMode == true and isStaff(player) or false, false)
end)

addEvent("caspian:tickets:detail", true)
addEventHandler("caspian:tickets:detail", root, function(ticketId)
    local player = client
    if not player or not api.isReady(player) then
        return
    end
    local id = tonumber(ticketId)
    if not id then
        return
    end
    sendDetail(player, id)
end)

addEvent("caspian:tickets:create", true)
addEventHandler("caspian:tickets:create", root, function(category, priority, subject, body, evidence, contact)
    local player = client
    if not player or not api.isReady(player) then
        return
    end
    local account = accountOf(player)
    if not account then
        send(player, "برای ثبت تیکت باید وارد حساب خود شوید.", "error")
        return
    end
    if not categories[category] or not priorities[priority] then
        send(player, "اطلاعات تیکت معتبر نیست.", "error")
        return
    end
    local title = clean(subject, 70)
    local text = clean(body, 1500)
    local link = clean(evidence, 300) or ""
    local contactText = clean(contact, 50) or ""
    if not title or not text or #text < 12 then
        send(player, "عنوان یا توضیحات تیکت کامل نیست (حداقل ۱۲ نویسه).", "warn")
        return
    end
    if link ~= "" and not link:match("^https?://[%w%-%._~:/%?#%[%]@!$&'()*+,;=%%]+$") then
        send(player, "لینک مدرک باید با http:// یا https:// شروع شود.", "warn")
        return
    end
    local tick = getTickCount()
    if tick - (lastCreate[player] or 0) < 45000 then
        send(player, "برای جلوگیری از اسپم، کمی بعد دوباره تلاش کنید.", "warn")
        return
    end
    local openCount = rows("SELECT id FROM tickets WHERE account = ? AND status <> 'closed'", account)
    if #openCount >= 5 then
        send(player, "حداکثر ۵ تیکت باز هم‌زمان مجاز است.", "warn")
        return
    end

    local timestamp = now()
    local playerID = 0
    if type(getElementID) == "function" then
        playerID = tonumber(getElementID(player)) or 0
    end
    local inserted = dbExec(ticketDb, [[INSERT INTO tickets
        (account, player_name, player_id, player_serial, category, subject, priority, status,
         evidence, contact, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, 'open', ?, ?, ?, ?)]],
        account, displayName(player), playerID, getPlayerSerial(player) or "",
        category, title, priorities[priority], link, contactText, timestamp, timestamp)
    if not inserted then
        send(player, "ذخیره تیکت انجام نشد.", "error")
        return
    end

    local created = rows("SELECT id FROM tickets WHERE account = ? ORDER BY id DESC LIMIT 1", account)[1]
    if created then
        dbExec(ticketDb, [[INSERT INTO ticket_messages
            (ticket_id, sender_type, sender_account, sender_name, body, created_at)
            VALUES (?, 'player', ?, ?, ?, ?)]], created.id, account,
            displayName(player), text, timestamp)
        logActivity(tonumber(created.id) or 0, player, "created", category)
    end

    lastCreate[player] = tick
    send(player, "تیکت شما با موفقیت ثبت شد. از بخش «تیکت‌های من» پیگیری کنید.", "ok")
    triggerClientEvent(player, "caspian:tickets:created", root)
    api.sendTicketSnapshot(player)
end)

addEvent("caspian:tickets:reply", true)
addEventHandler("caspian:tickets:reply", root, function(ticketId, body)
    local player = client
    if not player or not api.isReady(player) then
        return
    end
    local text = clean(body, 1500)
    local id = tonumber(ticketId)
    if not id or not text then
        send(player, "متن پاسخ معتبر نیست.", "warn")
        return
    end
    local tick = getTickCount()
    if tick - (lastMessage[player] or 0) < 3000 then
        send(player, "لطفاً کمی آهسته‌تر پیام بفرستید.", "warn")
        return
    end
    local row = fetchTicket(id)
    local account = accountOf(player)
    local staff = isStaff(player)
    if not canView(player, staff, row, account) then
        send(player, "این تیکت متعلق به حساب شما نیست.", "error")
        return
    end
    if row.status == "closed" then
        send(player, "این تیکت بسته شده است و امکان ارسال پیام ندارد.", "warn")
        return
    end
    if staff and row.assigned_account and row.assigned_account ~= account
        and (api.adminTier(player) or 0) < 4 then
        send(player, "این تیکت در اختیار ادمین دیگری است.", "warn")
        return
    end

    local senderType = staff and "admin" or "player"
    dbExec(ticketDb, [[INSERT INTO ticket_messages
        (ticket_id, sender_type, sender_account, sender_name, body, created_at)
        VALUES (?, ?, ?, ?, ?, ?)]], id, senderType, account, displayName(player), text, now())
    if staff and not row.assigned_account then
        -- Answering an unowned ticket also takes it, so a second admin does not
        -- write into the same conversation by accident.
        dbExec(ticketDb, [[UPDATE tickets SET assigned_account = ?, assigned_name = ?,
            status = 'in_progress', updated_at = ? WHERE id = ?]],
            account, displayName(player), now(), id)
    else
        dbExec(ticketDb, "UPDATE tickets SET updated_at = ? WHERE id = ?", now(), id)
    end
    logActivity(id, player, "reply", senderType)
    lastMessage[player] = tick

    if staff then
        if isElement(player) then
            triggerClientEvent(player, "caspian:tickets:replied", root)
        end
        notifyOwner(row.account, "پاسخ جدید ادمین برای تیکت #" .. tostring(id) .. " ثبت شد.", "info")
    else
        local owner = findOnlineByAccount(row.account)
        if owner then
            triggerClientEvent(owner, "caspian:tickets:replied", root)
        end
    end

    api.sendTicketSnapshot(player)
    sendDetail(player, id)
end)

-- Staff action: claim / close / reopen / recon / assign.
addEvent("caspian:tickets:action", true)
addEventHandler("caspian:tickets:action", root, function(action, ticketId, extra)
    local player = client
    if not player or not isStaff(player) then
        return
    end
    local id = tonumber(ticketId)
    if not id then
        return
    end
    local account = accountOf(player)
    local tier = api.adminTier(player) or 0
    local row = fetchTicket(id)
    if not row then
        send(player, "تیکت مورد نظر یافت نشد.", "error")
        return
    end

    if action == "claim" then
        if row.status == "closed" then
            send(player, "این تیکت بسته شده است.", "warn")
            return
        end
        if row.assigned_account and row.assigned_account ~= account then
            send(player, "این تیکت قبلاً توسط " .. tostring(row.assigned_name or "ادمین دیگری") .. " دریافت شده است.", "warn")
            return
        end
        -- Conditional update keeps two admins from claiming the same ticket at once.
        dbExec(ticketDb, [[UPDATE tickets SET assigned_account = ?, assigned_name = ?,
            status = 'in_progress', updated_at = ?
            WHERE id = ? AND (assigned_account IS NULL OR assigned_account = '' OR assigned_account = ?)]],
            account, displayName(player), now(), id, account)
        local after = fetchTicket(id)
        if not after or after.assigned_account ~= account then
            send(player, "تیکت هم‌اکنون توسط ادمین دیگری دریافت شد.", "warn")
            api.sendTicketSnapshot(player)
            return
        end
        logActivity(id, player, "claimed", displayName(player))
        send(player, "تیکت #" .. tostring(id) .. " به شما اختصاص یافت.", "ok")
        notifyOwner(row.account, "تیکت #" .. tostring(id) .. " توسط تیم پشتیبانی دریافت شد.", "info")
        api.sendTicketSnapshot(player)
        sendDetail(player, id)

    elseif action == "close" then
        if row.status == "closed" then
            send(player, "این تیکت از قبل بسته شده است.", "warn")
            return
        end
        if row.assigned_account and row.assigned_account ~= account and tier < 4 then
            send(player, "فقط ادمین مسئول یا رنک ارشد می‌تواند تیکت را ببندد.", "error")
            return
        end
        dbExec(ticketDb, [[UPDATE tickets SET status = 'closed', closed_at = ?, closed_account = ?,
            closed_name = ?, updated_at = ? WHERE id = ?]],
            now(), account, displayName(player), now(), id)
        logActivity(id, player, "closed", displayName(player))
        send(player, "تیکت #" .. tostring(id) .. " بسته شد.", "ok")
        notifyOwner(row.account, "تیکت #" .. tostring(id) .. " توسط پشتیبانی بسته شد.", "ok")
        api.sendTicketSnapshot(player)
        sendDetail(player, id)

    elseif action == "reopen" then
        if tier < 3 then
            send(player, "بازگشایی تیکت نیازمند سطح دسترسی بالاتر است.", "error")
            return
        end
        if row.status ~= "closed" then
            send(player, "این تیکت باز است.", "warn")
            return
        end
        dbExec(ticketDb, [[UPDATE tickets SET status = 'open', closed_at = 0,
            closed_account = '', closed_name = '', updated_at = ? WHERE id = ?]], now(), id)
        logActivity(id, player, "reopened", displayName(player))
        send(player, "تیکت #" .. tostring(id) .. " بازگشایی شد.", "ok")
        notifyOwner(row.account, "تیکت #" .. tostring(id) .. " مجدداً باز شد.", "info")
        api.sendTicketSnapshot(player)
        sendDetail(player, id)

    elseif action == "recon" then
        if not (api.hasPermission and api.hasPermission(player, "camera")) then
            send(player, "Permission اجرای Recon را ندارید.", "error")
            return
        end
        local target = findOnlineByAccount(row.account)
        if not target then
            send(player, "بازیکن ثبت‌کننده تیکت آنلاین نیست.", "warn")
            return
        end
        if getElementData(player, "caspian:admin:duty") ~= true then
            send(player, "Recon فقط در حالت Admin Duty فعال می‌شود.", "warn")
            return
        end
        local ok = api.safeCall and api.safeCall("caspian_admin", "caspianAdminReconTarget", player, target)
        if ok then
            logActivity(id, player, "recon", row.account)
            send(player, "Recon روی " .. displayName(target) .. " فعال شد.", "ok")
        else
            send(player, "فعال‌سازی Recon انجام نشد (caspian_freecam و دسترسی camera را بررسی کنید).", "error")
        end

    elseif action == "assign" then
        if tier < 4 then
            send(player, "تغییر ادمین مسئول فقط برای رنک ارشد مجاز است.", "error")
            return
        end
        local targetAccount = type(extra) == "string" and extra or ""
        local targetName = "بدون مسئول"
        if targetAccount ~= "" then
            local target = nil
            for _, candidate in ipairs(getElementsByType("player")) do
                if accountOf(candidate) == targetAccount and isStaff(candidate) then
                    target = candidate
                    break
                end
            end
            if not target then
                send(player, "ادمین انتخابی آنلاین یا مجاز نیست.", "warn")
                return
            end
            targetName = displayName(target)
        end
        dbExec(ticketDb, [[UPDATE tickets SET assigned_account = ?, assigned_name = ?,
            status = CASE WHEN status = 'closed' THEN status ELSE 'in_progress' END,
            updated_at = ? WHERE id = ?]], targetAccount, targetName, now(), id)
        logActivity(id, player, "assigned", targetName)
        send(player, "مسئول رسیدگی تیکت: " .. targetName, "ok")
        api.sendTicketSnapshot(player)
        sendDetail(player, id)

    else
        send(player, "اقدام درخواستی معتبر نیست.", "error")
    end
end)

addEventHandler("onPlayerQuit", root, function()
    lastCreate[source], lastMessage[source] = nil, nil
end)

local function ensureColumns(tableName, migrations)
    local existing = {}
    for _, column in ipairs(rows("PRAGMA table_info(" .. tableName .. ")")) do
        existing[column.name] = true
    end
    for name, definition in pairs(migrations) do
        if not existing[name] then
            dbExec(ticketDb, "ALTER TABLE " .. tableName .. " ADD COLUMN " .. name .. " " .. definition)
        end
    end
end

addEventHandler("onResourceStart", resourceRoot, function()
    ticketDb = dbConnect("sqlite", "caspian_tickets.db")
    if not ticketDb then
        outputServerLog("[CRP Tickets] database unavailable")
        return
    end
    dbExec(ticketDb, [[CREATE TABLE IF NOT EXISTS tickets (
        id INTEGER PRIMARY KEY AUTOINCREMENT, account TEXT NOT NULL, player_name TEXT NOT NULL,
        category TEXT NOT NULL, subject TEXT NOT NULL, priority TEXT NOT NULL DEFAULT 'normal',
        status TEXT NOT NULL DEFAULT 'open', evidence TEXT NOT NULL DEFAULT '', contact TEXT NOT NULL DEFAULT '',
        assigned_account TEXT, assigned_name TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL) ]])
    dbExec(ticketDb, [[CREATE TABLE IF NOT EXISTS ticket_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT, ticket_id INTEGER NOT NULL, sender_type TEXT NOT NULL,
        sender_account TEXT NOT NULL, sender_name TEXT NOT NULL, body TEXT NOT NULL, created_at INTEGER NOT NULL) ]])
    dbExec(ticketDb, [[CREATE TABLE IF NOT EXISTS ticket_activity (
        id INTEGER PRIMARY KEY AUTOINCREMENT, ticket_id INTEGER NOT NULL, account TEXT NOT NULL,
        actor_name TEXT NOT NULL, action TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL) ]])
    dbExec(ticketDb, "CREATE INDEX IF NOT EXISTS ticket_messages_ticket ON ticket_messages (ticket_id)")
    dbExec(ticketDb, "CREATE INDEX IF NOT EXISTS tickets_account ON tickets (account)")

    ensureColumns("tickets", {
        player_id = "INTEGER NOT NULL DEFAULT 0",
        player_serial = "TEXT NOT NULL DEFAULT ''",
        closed_at = "INTEGER NOT NULL DEFAULT 0",
        closed_account = "TEXT",
        closed_name = "TEXT",
    })

    outputServerLog("[CRP Tickets] ticket database ready.")
end)
