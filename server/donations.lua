-- Caspian Donation Center backend.
-- Card-to-card submissions are pending until a permitted on-duty admin verifies them.
local api = CaspianUiServer or {}
local donationDb
local lastSubmit = {}

-- Configure only on the server. Empty values intentionally show as not configured.
CaspianDonationConfig = {
    cardNumber = "",
    accountOwner = "",
    gatewayUrl = "",
}

local function clean(value, max)
    if type(value) ~= "string" then return nil end
    value = value:gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if value == "" or #value > max then return nil end
    return value
end

local function accountOf(player)
    return api.accountNameOf and api.accountNameOf(player) or nil
end

local function isReady(player)
    return api.isReady and api.isReady(player)
end

local function isStaff(player)
    return isReady(player)
        and getElementData(player, "caspian:admin:duty") == true
        and api.adminTier and api.adminTier(player) > 0
        and api.hasPermission and api.hasPermission(player, "donation")
end

local function rows(query, ...)
    if not donationDb then return {} end
    local handle = dbQuery(donationDb, query, ...)
    return dbPoll(handle, -1) or {}
end

local function now()
    return getRealTime().timestamp
end

local function notify(player, message, kind)
    if api.notify then api.notify(player, message, kind or "info") end
end

local function cleanName(player)
    return getPlayerName(player):gsub("#%x%x%x%x%x%x", "")
end

local function priorityRows()
    return rows([[SELECT account, player_name, total_amount, donation_count, last_donation_at
        FROM donor_totals ORDER BY total_amount DESC, last_donation_at DESC LIMIT 100]])
end

local function historyFor(account, allRows)
    if allRows then
        return rows([[SELECT id, transaction_id, account, player_name, amount, payment_method,
            tracking_code, receipt_url, description, status, created_at, verified_at, verified_by,
            decision_note FROM donations ORDER BY id DESC LIMIT 250]])
    end
    return rows([[SELECT id, transaction_id, account, player_name, amount, payment_method,
        tracking_code, receipt_url, description, status, created_at, verified_at, verified_by,
        decision_note FROM donations WHERE account = ? ORDER BY id DESC LIMIT 100]], account or "")
end

local function snapshot(player)
    local staff = isStaff(player)
    local account = accountOf(player)
    local stats = rows([[SELECT
        COALESCE(SUM(CASE WHEN status='verified' THEN amount ELSE 0 END), 0) AS total_amount,
        COUNT(CASE WHEN status='verified' THEN 1 END) AS payment_count,
        COUNT(DISTINCT CASE WHEN status='verified' THEN account END) AS supporter_count
        FROM donations]])[1] or {}
    local own = rows([[SELECT
        COALESCE(SUM(CASE WHEN status='verified' THEN amount ELSE 0 END), 0) AS total_amount,
        COUNT(CASE WHEN status='verified' THEN 1 END) AS payment_count
        FROM donations WHERE account = ?]], account or "")[1] or {}
    local result = {
        isAdmin = staff,
        config = {
            cardNumber = CaspianDonationConfig.cardNumber,
            accountOwner = CaspianDonationConfig.accountOwner,
            gatewayUrl = CaspianDonationConfig.gatewayUrl,
        },
        stats = { total = tonumber(stats.total_amount) or 0, payments = tonumber(stats.payment_count) or 0,
            supporters = tonumber(stats.supporter_count) or 0,
            ownTotal = tonumber(own.total_amount) or 0, ownPayments = tonumber(own.payment_count) or 0 },
        ranking = priorityRows(),
        history = historyFor(account, staff),
        serverTime = now(),
    }
    if staff then
        result.pending = rows([[SELECT id, transaction_id, account, player_name, amount, payment_method,
            tracking_code, receipt_url, description, status, created_at, verified_at, verified_by,
            decision_note FROM donations ORDER BY CASE status WHEN 'pending' THEN 0 ELSE 1 END, id DESC LIMIT 300]])
    end
    return result
end

function api.sendDonationSnapshot(player)
    if player and isElement(player) and isReady(player) then
        triggerClientEvent(player, "caspian:ui:data", player, "donation", snapshot(player))
    end
end

addEvent("caspian:donation:mode", true)
addEventHandler("caspian:donation:mode", root, function(adminMode)
    local player = client
    if not player or not isReady(player) then return end
    setElementData(player, "caspian:donationAdminMode", adminMode == true and isStaff(player) or false, false)
end)

addEvent("caspian:donation:submit", true)
addEventHandler("caspian:donation:submit", root, function(amount, tracking, receipt, description)
    local player = client
    if not player or not isReady(player) then return end
    local account = accountOf(player)
    local value = tonumber(amount)
    local ref = clean(tracking, 120)
    local receiptUrl = clean(receipt or "", 400) or ""
    local note = clean(description or "", 1000) or ""
    if not account or not value or value % 1 ~= 0 or value <= 0 or value > 1000000000000 then
        notify(player, "مبلغ دونیت باید یک عدد صحیح مثبت باشد.", "error") return
    end
    if not ref then notify(player, "کد پیگیری الزامی است.", "warn") return end
    if receiptUrl ~= "" and not receiptUrl:match("^https?://") then
        notify(player, "لینک رسید باید با http یا https شروع شود.", "warn") return
    end
    local tick = getTickCount()
    if tick - (lastSubmit[player] or 0) < 30000 then
        notify(player, "برای جلوگیری از ثبت تکراری، کمی بعد دوباره تلاش کنید.", "warn") return
    end
    local duplicate = rows("SELECT id FROM donations WHERE tracking_code = ? LIMIT 1", ref)[1]
    if duplicate then notify(player, "این کد پیگیری قبلاً ثبت شده است.", "warn") return end
    local transactionId = ("CP-%d-%d"):format(now(), math.random(1000, 9999))
    local ok = dbExec(donationDb, [[INSERT INTO donations
        (transaction_id, account, player_name, amount, payment_method, tracking_code, receipt_url,
        description, status, created_at, announced)
        VALUES (?, ?, ?, ?, 'card_transfer', ?, ?, ?, 'pending', ?, 0)]], transactionId, account,
        cleanName(player), value, ref, receiptUrl, note, now())
    if not ok then notify(player, "ثبت درخواست دونیت انجام نشد.", "error") return end
    lastSubmit[player] = tick
    notify(player, "درخواست پرداخت ثبت شد و در انتظار تأیید مدیریت است.", "ok")
    api.sendDonationSnapshot(player)
end)

addEvent("caspian:donation:action", true)
addEventHandler("caspian:donation:action", root, function(action, donationId, decisionNote)
    local player = client
    if not player or not isStaff(player) then return end
    local id = tonumber(donationId)
    local note = clean(decisionNote or "", 800) or ""
    local row = id and rows("SELECT * FROM donations WHERE id = ?", id)[1]
    if not row then notify(player, "تراکنش پیدا نشد.", "error") return end
    if row.status ~= "pending" then
        notify(player, "این تراکنش قبلاً تعیین تکلیف شده است.", "warn") return
    end
    if action ~= "verify" and action ~= "reject" then return end
    local newStatus = action == "verify" and "verified" or "rejected"
    local ok = dbExec(donationDb, [[UPDATE donations SET status = ?, verified_at = ?,
        verified_by = ?, decision_note = ? WHERE id = ? AND status = 'pending']], newStatus,
        now(), cleanName(player), note, id)
    if not ok or #(rows("SELECT id FROM donations WHERE id = ? AND status = ?", id, newStatus)) ~= 1 then
        notify(player, "تراکنش قبلاً توسط ادمین دیگری بررسی شده است.", "warn")
        api.sendDonationSnapshot(player) return
    end
    dbExec(donationDb, [[INSERT INTO donation_audit
        (donation_id, admin_name, action, details, created_at) VALUES (?, ?, ?, ?, ?)]],
        id, cleanName(player), action, note, now())
    if action == "verify" then
        local total = rows("SELECT total_amount, donation_count FROM donor_totals WHERE account = ?", row.account)[1]
        if total then
            dbExec(donationDb, [[UPDATE donor_totals SET player_name = ?, total_amount = ?,
                donation_count = ?, last_donation_at = ? WHERE account = ?]], row.player_name,
                (tonumber(total.total_amount) or 0) + (tonumber(row.amount) or 0),
                (tonumber(total.donation_count) or 0) + 1, now(), row.account)
        else
            dbExec(donationDb, [[INSERT INTO donor_totals
                (account, player_name, total_amount, donation_count, last_donation_at)
                VALUES (?, ?, ?, 1, ?)]], row.account, row.player_name, row.amount, now())
        end
        dbExec(donationDb, "UPDATE donations SET announced = 1 WHERE id = ? AND announced = 0", id)
        local message = ("%s با مبلغ %s تومان از سرور کاسپین حمایت کرد."):format(row.player_name, tostring(row.amount))
        for _, target in ipairs(getElementsByType("player")) do
            triggerClientEvent(target, "caspian:donation:announcement", resourceRoot, row.player_name, row.amount, message)
            if api.sendDonationSnapshot then api.sendDonationSnapshot(target) end
        end
        notify(player, "پرداخت تأیید و در رتبه‌بندی ثبت شد.", "ok")
    else
        notify(player, "پرداخت رد شد و در رتبه‌بندی محاسبه نمی‌شود.", "ok")
    end
    api.sendDonationSnapshot(player)
end)

addEventHandler("onPlayerQuit", root, function()
    lastSubmit[source] = nil
end)

addEventHandler("onResourceStart", resourceRoot, function()
    donationDb = dbConnect("sqlite", "caspian_donations.db")
    if not donationDb then outputServerLog("[CRP Donation] database unavailable") return end
    dbExec(donationDb, [[CREATE TABLE IF NOT EXISTS donations (
        id INTEGER PRIMARY KEY AUTOINCREMENT, transaction_id TEXT NOT NULL UNIQUE,
        account TEXT NOT NULL, player_name TEXT NOT NULL, amount INTEGER NOT NULL,
        payment_method TEXT NOT NULL, tracking_code TEXT NOT NULL UNIQUE, receipt_url TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'pending', created_at INTEGER NOT NULL,
        verified_at INTEGER, verified_by TEXT, decision_note TEXT NOT NULL DEFAULT '', announced INTEGER NOT NULL DEFAULT 0) ]])
    dbExec(donationDb, [[CREATE TABLE IF NOT EXISTS donor_totals (
        account TEXT PRIMARY KEY, player_name TEXT NOT NULL, total_amount INTEGER NOT NULL DEFAULT 0,
        donation_count INTEGER NOT NULL DEFAULT 0, last_donation_at INTEGER NOT NULL) ]])
    dbExec(donationDb, [[CREATE TABLE IF NOT EXISTS donation_audit (
        id INTEGER PRIMARY KEY AUTOINCREMENT, donation_id INTEGER NOT NULL, admin_name TEXT NOT NULL,
        action TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', created_at INTEGER NOT NULL) ]])
    dbExec(donationDb, "CREATE INDEX IF NOT EXISTS donations_status_idx ON donations(status)")
end)
