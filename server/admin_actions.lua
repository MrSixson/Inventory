--[[
Caspian UI - administration console backend. Every action is validated against
the staff tier that caspian_admin already resolves from the ACL groups, and the
result is written into the same audit trail the chat commands use.
The snapshot talks to the admin, ticket, bank and vehicle databases so the
control center shows live numbers instead of placeholder data.
]]

local module = CaspianUiServer or {}
CaspianUiServer = module

local minimumTier = {
    ["goto"] = 1, bring = 1, heal = 1, armor = 1, freeze = 1, invisible = 1,
    fixvehicle = 1, selfheal = 1, reloadui = 1, duty = 1,
    jail = 2, unjail = 2, kill = 2, kick = 2, weather = 2, time = 2, announce = 2,
    weapon = 2, spawnveh = 2,
    ban = 3, money = 2, bank = 3, respawnall = 3,
}

local permissionKey = {
    ["goto"] = "teleport", bring = "teleport", heal = "heal", armor = "heal",
    freeze = "jail", invisible = "hide", kill = "jail", unjail = "jail",
    jail = "jail", kick = "ban", ban = "ban", money = "money", bank = "money",
    weapon = "weapon", spawnveh = "vehicle",
    weather = "weather", time = "weather", announce = "audit",
    fixvehicle = "vehicle", selfheal = "heal", reloadui = "help",
    respawnall = "vehicle", duty = "duty",
}

local globalActions = {
    weather = true, time = true, announce = true, fixvehicle = true,
    selfheal = true, reloadui = true, respawnall = true, duty = true,
}

local function findPlayer(name)
    if type(name) ~= "string" then
        return nil
    end
    local needle = name:lower():gsub("#%x%x%x%x%x%x", "")
    for _, player in ipairs(getElementsByType("player")) do
        local display = getPlayerName(player):gsub("#%x%x%x%x%x%x", ""):lower()
        if display == needle then
            return player
        end
    end
    return nil
end

local function formatUptime(milliseconds)
    local totalSeconds = math.floor((milliseconds or 0) / 1000)
    local hours = math.floor(totalSeconds / 3600)
    local minutes = math.floor((totalSeconds % 3600) / 60)
    if hours > 0 then
        return string.format("%d ساعت و %d دقیقه", hours, minutes)
    end
    return string.format("%d دقیقه", minutes)
end

local function readAudit(limit)
    local rows = module.safeCall("caspian_admin", "caspianAdminHistory", limit or 60)
    if type(rows) ~= "table" then
        return {}
    end
    return rows
end

-- Bank lookups are the most expensive part of the snapshot, so they are cached
-- briefly instead of running one query per online player every refresh.
local bankCache = {}
local function bankOf(account)
    if type(account) ~= "string" or account == "" then
        return 0
    end
    local cached = bankCache[account]
    if cached and getTickCount() - cached.at < 30000 then
        return cached.value
    end
    local result = module.safeCall("caspian_bank", "adminAccountForOwner", account)
    local value = 0
    if type(result) == "table" then
        value = math.floor((tonumber(result.balance) or 0) / 100)
    end
    bankCache[account] = { value = value, at = getTickCount() }
    return value
end

local function rankOf(player)
    local name = module.safeCall("caspian_admin", "caspianAdminRankName", player)
    return type(name) == "string" and name ~= "" and name or nil
end

local function buildPlayerList()
    local list = {}
    for _, player in ipairs(getElementsByType("player")) do
        if module.isReady(player) then
            local x, y, z = getElementPosition(player)
            local account = module.accountNameOf(player)
            local tier = module.adminTier(player)
            list[#list + 1] = {
                name = getPlayerName(player):gsub("#%x%x%x%x%x%x", ""),
                account = account,
                faction = getElementData(player, "caspian:faction.name") or "شهروند",
                rankName = getElementData(player, "caspian:faction.rankName"),
                tier = tier,
                staffRank = tier > 0 and rankOf(player) or nil,
                money = getPlayerMoney(player) or 0,
                bank = bankOf(account),
                health = math.floor(getElementHealth(player) or 0),
                ping = getPlayerPing(player) or 0,
                id = type(getElementID) == "function" and getElementID(player) or 0,
                zone = getZoneName(x, y, z, false),
                duty = tier > 0 and getElementData(player, "caspian:admin:duty") == true,
                jailed = getElementData(player, "caspian:faction.jailed") == true,
            }
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name):lower() < tostring(b.name):lower()
    end)
    return list
end

local function buildStaff(list)
    local online = {}
    for _, row in ipairs(list) do
        if (row.tier or 0) > 0 then
            online[#online + 1] = row
        end
    end
    return online
end

local function buildRanks(players)
    local meta = module.safeCall("caspian_admin", "caspianAdminPanelMeta")
    local ranks = type(meta) == "table" and meta.ranks or {}
    local counts = {}
    for _, row in ipairs(players) do
        if row.staffRank then
            counts[row.staffRank] = (counts[row.staffRank] or 0) + 1
        end
    end
    for _, rank in ipairs(ranks) do
        rank.online = counts[rank.name] or 0
    end
    return ranks
end

local function buildCommands(player, meta)
    local commands = type(meta) == "table" and meta.commands or {}
    local list = {}
    for _, command in ipairs(commands) do
        list[#list + 1] = {
            name = command.name,
            key = command.key,
            tier = command.tier,
            allowed = module.hasPermission(player, command.key),
        }
    end
    return list
end

local factionCache = { list = nil, at = 0 }
local function buildFactions(players)
    if not factionCache.list or getTickCount() - factionCache.at > 20000 then
        local data = module.safeCall("caspian_factions", "adminListFactions")
        factionCache.list = type(data) == "table" and data or {}
        factionCache.at = getTickCount()
    end
    local online = {}
    for _, row in ipairs(players) do
        if row.faction then
            online[row.faction] = (online[row.faction] or 0) + 1
        end
    end
    local list = {}
    for _, faction in ipairs(factionCache.list) do
        list[#list + 1] = {
            id = faction.id,
            name = faction.name,
            slug = faction.slug,
            members = faction.members or 0,
            leader = faction.leader or "—",
            online = online[faction.name] or online[faction.slug] or 0,
        }
    end
    return list
end

local weekInitials = { [0] = "ی", [1] = "د", [2] = "س", [3] = "چ", [4] = "پ", [5] = "ج", [6] = "ش" }

local function buildChart()
    local activity = module.safeCall("caspian_admin", "caspianAdminActivity", 7)
    local counts = {}
    for _, row in ipairs(type(activity) == "table" and activity or {}) do
        counts[row.day] = row.count
    end
    local now = getRealTime().timestamp
    local days = {}
    for offset = 6, 0, -1 do
        local stamp = now - offset * 86400
        local real = getRealTime(stamp)
        local key = string.format("%04d-%02d-%02d", real.year, real.month + 1, real.monthday)
        days[#days + 1] = {
            label = weekInitials[real.weekday] or "?",
            day = key,
            count = counts[key] or 0,
        }
    end
    return days
end

local function buildServerInfo()
    local resourceCount = 0
    for _, resource in ipairs(getResources()) do
        if getResourceState(resource) == "running" then
            resourceCount = resourceCount + 1
        end
    end
    return {
        players = #getElementsByType("player"),
        uptime = formatUptime(getTickCount() - module.startedAt()),
        resources = resourceCount,
        version = getVersion and getVersion() or "MTA",
        map = getMapName and getMapName() or "San Andreas",
        weather = getWeather and getWeather() or 0,
    }
end

local function buildEconomy()
    local totals = module.safeCall("caspian_bank", "adminBankTotals")
    local cash = 0
    for _, player in ipairs(getElementsByType("player")) do
        if module.isReady(player) then
            cash = cash + (getPlayerMoney(player) or 0)
        end
    end
    local bankTotal = type(totals) == "table" and math.floor((tonumber(totals.totalCents) or 0) / 100) or 0
    return {
        cash = cash,
        bank = bankTotal,
        accounts = type(totals) == "table" and tonumber(totals.accounts) or 0,
        peak = type(totals) == "table" and math.floor((tonumber(totals.peakCents) or 0) / 100) or 0,
        online = totals ~= nil,
    }
end

local function buildVehicles()
    local stats = module.safeCall("caspian_vehicles", "adminFleetStats")
    if type(stats) ~= "table" then
        return { total = 0, owners = 0, inWorld = 0, recent = {}, online = false }
    end
    stats.online = true
    stats.recent = type(stats.recent) == "table" and stats.recent or {}
    return stats
end

local function buildTickets()
    if not module.ticketReportSummary then
        return { stats = { total = 0, open = 0, inProgress = 0, closed = 0, urgent = 0 }, list = {} }
    end
    local summary = module.ticketReportSummary(40)
    if type(summary) ~= "table" then
        return { stats = { total = 0, open = 0, inProgress = 0, closed = 0, urgent = 0 }, list = {} }
    end
    return summary
end

local function buildSecurity(tickets, vehicles, economy)
    local audit = module.safeCall("caspian_admin", "caspianAdminHistory", 1)
    return {
        { label = "اعتبارسنجی سمت سرور", ok = module.resourceRunning("caspian_admin") ~= nil },
        { label = "ثبت لاگ مدیریتی", ok = type(audit) == "table" },
        { label = "الزام Admin Duty", ok = true },
        { label = "سامانه تیکت", ok = (tickets.stats.total or 0) >= 0 },
        { label = "اتصال بانک", ok = economy.online == true },
        { label = "اتصال خودرو", ok = vehicles.online == true },
    }
end

function module.sendAdminSnapshot(player)
    if not player or not isElement(player) then
        return
    end
    local tier = module.adminTier(player)
    if tier <= 0 then
        return
    end
    local players = buildPlayerList()
    local staff = buildStaff(players)
    local meta = module.safeCall("caspian_admin", "caspianAdminPanelMeta")
    local tickets = buildTickets()
    local vehicles = buildVehicles()
    local economy = buildEconomy()
    local dutyCount = 0
    for _, row in ipairs(staff) do
        if row.duty then
            dutyCount = dutyCount + 1
        end
    end
    triggerClientEvent(player, "caspian:ui:data", player, "admin", {
        me = {
            name = getPlayerName(player):gsub("#%x%x%x%x%x%x", ""),
            account = module.accountNameOf(player),
            tier = tier,
            rank = rankOf(player),
            duty = getElementData(player, "caspian:admin:duty") == true,
        },
        server = buildServerInfo(),
        online = {
            players = #getElementsByType("player"),
            staff = #staff,
            duty = dutyCount,
        },
        players = players,
        staff = staff,
        ranks = buildRanks(players),
        factions = buildFactions(players),
        commands = buildCommands(player, meta),
        vehicles = vehicles,
        economy = economy,
        tickets = tickets,
        audit = readAudit(80),
        chart = buildChart(),
        security = buildSecurity(tickets, vehicles, economy),
    })
end

local function teleportTo(actor, target)
    local x, y, z = getElementPosition(target)
    setElementPosition(actor, x, y, z)
    setElementInterior(actor, getElementInterior(target))
    setElementDimension(actor, getElementDimension(target))
end

local function bringTo(actor, target)
    local x, y, z = getElementPosition(actor)
    setElementPosition(target, x, y, z)
    setElementInterior(target, getElementInterior(actor))
    setElementDimension(target, getElementDimension(actor))
end

local handlers = {}

handlers["goto"] = function(actor, target)
    teleportTo(actor, target)
    return true, "به " .. getPlayerName(target) .. " منتقل شدید."
end

handlers.bring = function(actor, target)
    bringTo(actor, target)
    return true, getPlayerName(target) .. " به محل شما آورده شد."
end

handlers.heal = function(actor, target)
    setElementHealth(target, 100)
    return true, "جان " .. getPlayerName(target) .. " بازگردانده شد."
end

handlers.armor = function(actor, target)
    setPedArmor(target, 100)
    return true, "زره " .. getPlayerName(target) .. " پر شد."
end

handlers.freeze = function(actor, target)
    local frozen = isElementFrozen(target)
    setElementFrozen(target, not frozen)
    return true, not frozen and "بازیکن فریز شد." or "فریز بازیکن برداشته شد."
end

handlers.invisible = function(actor, target)
    local hidden = getElementData(target, "caspian.ui.invisible") == true
    setElementData(target, "caspian.ui.invisible", not hidden)
    return true, not hidden and "بازیکن نامرئی شد." or "بازیکن دوباره دیده می‌شود."
end

handlers.kill = function(actor, target)
    if getElementHealth(target) <= 0 then
        return false, "این بازیکن از قبل بیهوش است."
    end
    killPed(target, actor, 0, "torso", true)
    return true, getPlayerName(target) .. " از پا درآمد."
end

handlers.jail = function(actor, target)
    local result, message = module.safeCall("caspian_factions", "adminJailPlayer", target, 10,
        "حکم از پنل مدیریت", module.accountNameOf(actor) or "admin")
    if result ~= true then
        return false, tostring(message or "ثبت حکم زندان انجام نشد.")
    end
    return true, "بازیکن برای ۱۰ دقیقه زندانی شد."
end

handlers.unjail = function(actor, target)
    local result, message = module.safeCall("caspian_factions", "adminReleasePlayer", target,
        module.accountNameOf(actor) or "admin")
    if result ~= true then
        return false, tostring(message or "آزادی انجام نشد.")
    end
    return true, "حکم زندان برداشته شد."
end

handlers.kick = function(actor, target, value)
    local reason = type(value) == "string" and value ~= "" and value:sub(1, 120) or "بدون دلیل ثبت‌شده"
    kickPlayer(target, actor, reason)
    return true, getPlayerName(target) .. " از سرور اخراج شد."
end

handlers.ban = function(actor, target, value)
    local reason = type(value) == "string" and value ~= "" and value:sub(1, 120) or "بدون دلیل ثبت‌شده"
    local nickname = getPlayerName(target):gsub("#%x%x%x%x%x%x", "")
    addBan(getPlayerIP(target), nickname, getPlayerSerial(target), actor, reason)
    kickPlayer(target, actor, "مسدود: " .. reason)
    return true, nickname .. " مسدود و اخراج شد."
end

handlers.money = function(actor, target, value)
    local amount = tonumber(value)
    if not amount or amount % 1 ~= 0 or amount == 0 or math.abs(amount) > 1000000 then
        return false, "مبلغ باید عدد صحیح غیرصفر و حداکثر ۱٫۰۰۰٫۰۰۰ باشد."
    end
    givePlayerMoney(target, amount)
    return true, "مبلغ " .. tostring(amount) .. " به بازیکن اعمال شد."
end

handlers.bank = function(actor, target, value)
    local amount = tonumber(value)
    if not amount or amount % 1 ~= 0 or amount == 0 or math.abs(amount) > 1000000 then
        return false, "مبلغ بانکی باید عدد صحیح غیرصفر و حداکثر ۱٫۰۰۰٫۰۰۰ باشد."
    end
    local account = module.accountNameOf(target)
    if not account then
        return false, "این بازیکن حساب کاربری ثبت‌شده ندارد."
    end
    local info = module.safeCall("caspian_bank", "adminAccountForOwner", account)
    if type(info) ~= "table" or not tonumber(info.accountID) then
        return false, "این بازیکن حساب بانکی ندارد."
    end
    local ok, message = module.safeCall("caspian_bank", "adminAdjustBalance",
        tonumber(info.accountID), amount * 100, "add", "پنل مدیریت", module.accountNameOf(actor) or "admin")
    if ok ~= true then
        return false, tostring(message or "تغییر موجودی بانک انجام نشد.")
    end
    bankCache[account] = nil
    return true, "موجودی بانکی به اندازه " .. tostring(amount) .. " تغییر کرد."
end

handlers.weapon = function(actor, target, value)
    local weapon = tonumber(value)
    if not weapon or weapon % 1 ~= 0 or weapon < 1 or weapon > 46 then
        return false, "شناسه سلاح باید بین ۱ تا ۴۶ باشد."
    end
    giveWeapon(target, weapon, 200, true)
    return true, "سلاح " .. tostring(weapon) .. " به بازیکن داده شد."
end

handlers.spawnveh = function(actor, target, value)
    local model = tonumber(value)
    if not model or model % 1 ~= 0 or model < 400 or model > 611 then
        return false, "مدل خودرو باید بین ۴۰۰ تا ۶۱۱ باشد."
    end
    local x, y, z = getElementPosition(actor)
    local _, _, rotation = getElementRotation(actor)
    local vehicle = createVehicle(model, x + math.sin(math.rad(rotation)) * -4,
        y + math.cos(math.rad(rotation)) * 4, z + 1, 0, 0, rotation)
    if not vehicle then
        return false, "ساخت خودرو انجام نشد."
    end
    setElementData(vehicle, "caspian.admin:panelSpawn", true)
    return true, "خودروی " .. (getVehicleNameFromModel(model) or tostring(model)) .. " ساخته شد."
end

handlers.weather = function(actor, target, value)
    setWeather(tonumber(value) or 0)
    return true, "آب‌وهوای سرور تغییر کرد."
end

handlers.time = function(actor, target, value)
    local hour = tonumber(value) or 12
    setTime(hour, 0)
    return true, "ساعت سرور روی " .. tostring(hour) .. ":00 تنظیم شد."
end

handlers.announce = function(actor, target, value)
    local text = type(value) == "string" and value:gsub("[%c]", ""):sub(1, 180) or ""
    if #text < 3 then
        return false, "متن پیام کوتاه است."
    end
    for _, player in ipairs(getElementsByType("player")) do
        if module.isReady(player) then
            outputChatBox("[اعلان مدیریت] " .. text, player, 226, 180, 88)
        end
    end
    return true, "پیام سراسری ارسال شد."
end

handlers.duty = function(actor)
    local onDuty = getElementData(actor, "caspian:admin:duty") == true
    executeCommand("admind", actor)
    return true, onDuty and "از Admin Duty خارج شدید." or "وارد Admin Duty شدید."
end

handlers.fixvehicle = function(actor)
    local vehicle = getPedOccupiedVehicle(actor)
    if not vehicle then
        return false, "سوار خودرو نیستید."
    end
    fixVehicle(vehicle)
    return true, "خودروی شما تعمیر شد."
end

handlers.selfheal = function(actor)
    setElementHealth(actor, 100)
    setPedArmor(actor, 100)
    return true, "جان و زره شما بازسازی شد."
end

handlers.reloadui = function(actor)
    triggerClientEvent(actor, "caspian:ui:settings", actor,
        type(caspianUiSettings) == "function" and caspianUiSettings(module.accountNameOf(actor)) or {})
    return true, "تنظیمات رابط دوباره ارسال شد."
end

handlers.respawnall = function(actor)
    if not module.resourceRunning("caspian_roleplay") then
        return false, "ریسورس اصلی شهر در دسترس نیست."
    end
    local count = 0
    for _, player in ipairs(getElementsByType("player")) do
        if module.isReady(player) then
            pcall(function()
                exports.caspian_roleplay:revivePlayer(player)
            end)
            count = count + 1
        end
    end
    return true, tostring(count) .. " بازیکن به اسپان بازگردانده شدند."
end

addEvent("caspian:ui:admin", true)
addEventHandler("caspian:ui:admin", root, function(action, targetName, value)
    local actor = client
    if not actor or not isElement(actor) or not module.isReady(actor) then
        return
    end
    if type(action) ~= "string" then
        return
    end
    local required = minimumTier[action]
    local key = permissionKey[action]
    if not required or not key then
        return
    end
    if getElementData(actor, "caspian:admin:duty") ~= true then
        module.notify(actor, "این عملیات فقط در حالت Admin Duty مجاز است.", "error")
        module.audit(actor, "ui." .. action, tostring(targetName or "-"), "off-duty", "blocked")
        return
    end
    local actorTier = module.adminTier(actor)
    if actorTier < required or not module.hasPermission(actor, key) then
        module.notify(actor, "سطح دسترسی شما برای این اقدام کافی نیست.", "error")
        module.audit(actor, "ui." .. action, tostring(targetName or "-"), "permission " .. key, "blocked")
        return
    end

    local target
    if not globalActions[action] then
        target = findPlayer(targetName)
        if not target then
            module.notify(actor, "بازیکن انتخاب‌شده آنلاین نیست.", "warn")
            return
        end
        local targetTier = module.adminTier(target)
        if targetTier >= actorTier and actorTier < 4 then
            module.notify(actor, "نمی‌توانید روی کارکنان هم‌سطح یا بالاتر اقدام کنید.", "error")
            module.audit(actor, "ui." .. action, getPlayerName(target), "hierarchy", "blocked")
            return
        end
    end

    local ok, success, message = pcall(handlers[action], actor, target, value)
    if not ok then
        module.log("Admin action '" .. action .. "' raised: " .. tostring(success))
        module.notify(actor, "اجرای این اقدام با خطا مواجه شد.", "error")
        return
    end
    module.audit(actor, "ui." .. action, target and getPlayerName(target) or "-",
        tostring(value or ""), success and "ok" or "failed")
    module.notify(actor, tostring(message or "انجام شد."), success and "ok" or "error")
    if success and target and target ~= actor then
        module.notify(target, "اقدام مدیریتی: " .. tostring(message or action), "warn")
    end
    module.sendAdminSnapshot(actor)
end)

addEventHandler("onResourceStart", resourceRoot, function()
    module.log("Admin console actions registered.")
end)
