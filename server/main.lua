--[[
Caspian UI - server side. Owns the per-account interface settings, the data
snapshots every panel asks for and the small set of world actions the panels
are allowed to perform.
]]

local settingsDefaults = {
    hud = true,
    hudScale = 1.0,
    hints = true,
    notify = true,
    panelScale = 1.0,
}

local departments = {
    { slug = "police", label = "اداره پلیس", description = "گشت، بازداشت، رسیدگی به جرائم و امنیت شهر." },
    { slug = "medic", label = "اورژانس و بیمارستان", description = "امداد، درمان و احیای شهروندان." },
    { slug = "justice", label = "دادگستری و دادگاه", description = "پرونده‌ها، احکام و آزادی زندانیان." },
    { slug = "mechanic", label = "تعمیرگاه", description = "تعمیر خودرو، یدک‌کشی و خدمات فنی." },
    { slug = "taxi", label = "تاکسی‌رانی", description = "جابه‌جایی مسافران در سطح شهر." },
    { slug = "army", label = "ارتش سن‌آندریاس", description = "حفاظت از تاسیسات و عملیات ویژه." },
    { slug = "media", label = "رسانه و پخش کاسپین", description = "پوشش خبری، تبلیغات و برنامه‌های رادیویی." },
}

local departmentRanks = {
    police = { "Cadet", "Officer", "Senior Officer", "Sergeant", "Captain", "Chief" },
    medic = { "Trainee", "EMT", "Paramedic", "Surgeon", "Chief Medic", "Medical Director" },
    justice = { "Clerk", "Attorney", "Senior Attorney", "Magistrate", "Judge", "Chief Justice" },
    mechanic = { "Apprentice", "Technician", "Specialist", "Shop Foreman", "Shop Manager", "Chief Mechanic" },
    taxi = { "Driver", "Senior Driver", "Dispatcher", "Shift Manager", "Operations Manager", "Taxi Director" },
    army = { "Recruit", "Private", "Sergeant", "Lieutenant", "Captain", "General" },
    media = { "Intern", "Reporter", "Correspondent", "Producer", "Editor", "News Director" },
}

local serviceSlugs = {}
for _, department in ipairs(departments) do
    serviceSlugs[department.slug] = true
end

local commandWhitelist = {
    work = true,
    bank = true,
    stats = true,
    help = true,
    factions = true,
}

local db
local startedAt = getTickCount()
local lastVehicleAction = {}

local function log(text)
    outputServerLog("[CRP UI] " .. tostring(text))
end

local function resourceRunning(name)
    local resource = getResourceFromName(name)
    return resource and getResourceState(resource) == "running" and resource or nil
end

local function safeCall(resourceName, exportName, ...)
    if not resourceRunning(resourceName) then
        return nil
    end
    local ok, result = pcall(function(...)
        return exports[resourceName][exportName](...)
    end, ...)
    if not ok then
        return nil
    end
    return result
end

local function accountNameOf(player)
    if not player or not isElement(player) or getElementType(player) ~= "player" then
        return nil
    end
    local account = getPlayerAccount(player)
    if not account or isGuestAccount(account) then
        return nil
    end
    return getAccountName(account)
end

local function isReady(player)
    if not accountNameOf(player) then
        return false
    end
    return getElementData(player, "caspian:authenticated") == true
end

local function adminTier(player)
    if not player or not isElement(player) then
        return 0
    end
    if not resourceRunning("caspian_admin") then
        return 0
    end
    local ok, tier = pcall(function()
        return exports.caspian_admin:caspianAdminTier(player)
    end)
    return ok and tonumber(tier) or 0
end

local function hasPermission(player, key)
    if not resourceRunning("caspian_admin") then
        return false
    end
    local ok, allowed = pcall(function()
        return exports.caspian_admin:hasCaspianAdminPermission(player, "admin." .. key)
    end)
    return ok and allowed == true
end

local function audit(actor, action, target, details, result)
    if not resourceRunning("caspian_admin") then
        return
    end
    pcall(function()
        exports.caspian_admin:caspianAdminAudit(actor, action, target, details, result)
    end)
end

local function notify(player, message, kind)
    if isElement(player) then
        triggerClientEvent(player, "caspian:notify", root, message, kind or "info")
    end
end

local function sendData(player, id, payload)
    triggerClientEvent(player, "caspian:ui:data", player, id, payload or {})
end

local function bankBalance(player)
    local account = accountNameOf(player)
    if not account then
        return 0, nil
    end
    local result = safeCall("caspian_bank", "adminAccountForOwner", account)
    if type(result) ~= "table" then
        return 0, nil
    end
    return math.floor((tonumber(result.balance) or 0) / 100), tonumber(result.accountID)
end

local function inventorySummary(player)
    local weight = safeCall("caspian_inventory", "getInventoryWeight", player)
    if type(weight) == "table" then
        return weight
    end
    return nil
end

local function cleanText(text, maxLength)
    if type(text) ~= "string" then
        return nil
    end
    local value = text:gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #value == 0 or #value > (maxLength or 100) then
        return nil
    end
    return value
end

local function runCommand(player, name, ...)
    if not commandWhitelist[name] then
        return false
    end
    if type(executeCommand) ~= "function" then
        return false
    end
    local ok, result = pcall(executeCommand, name, player, ...)
    return ok and result ~= false
end

-- Settings ------------------------------------------------------------------

local function sanitizeSettings(payload)
    local clean = {}
    for key, default in pairs(settingsDefaults) do
        local value = payload and payload[key]
        if type(default) == "boolean" then
            clean[key] = value == true
        elseif type(default) == "number" then
            local number = tonumber(value)
            if not number then
                clean[key] = default
            else
                clean[key] = math.max(0.5, math.min(2.0, number))
            end
        end
    end
    return clean
end

local function loadSettings(account)
    if not db or not account then
        return sanitizeSettings({})
    end
    local handle = dbQuery(db, "SELECT payload FROM ui_settings WHERE account = ?", account)
    local rows = dbPoll(handle, -1)
    if not rows or not rows[1] then
        return sanitizeSettings({})
    end
    local payload = fromJSON(rows[1].payload or "")
    if type(payload) ~= "table" then
        return sanitizeSettings({})
    end
    return sanitizeSettings(payload)
end

local function saveSettings(account, settings)
    if not db or not account then
        return false
    end
    return dbExec(db, "INSERT OR REPLACE INTO ui_settings (account, payload) VALUES (?, ?)",
        account, toJSON(settings)) and true or false
end

function caspianUiSettings(accountName)
    if type(accountName) ~= "string" then
        return settingsDefaults
    end
    return loadSettings(accountName)
end

function caspianUiNotify(player, message, kind)
    notify(player, message, kind)
    return true
end

-- Snapshots ----------------------------------------------------------------

local function stampOf(character, key, fallback)
    local value = tonumber(character and character[key]) or 0
    if value > 0 then
        return value
    end
    return tonumber(fallback) or 0
end

-- One snapshot for the F1 profile. Everything here comes from the character row,
-- the bank, the faction membership and the vehicle database; values that do not
-- exist yet are returned as 0/empty so the panel can say "ثبت نشده".
local function buildProfile(player)
    local character = safeCall("caspian_roleplay", "caspianCharacterProfile", player) or {}
    local account = accountNameOf(player)
    local money = tonumber(character.money) or getPlayerMoney(player) or 0
    local bank, bankAccountID = bankBalance(player)
    local faction = safeCall("caspian_factions", "caspianFactionMembershipForAccount", account)
    local vehicles = safeCall("caspian_vehicles", "caspianOwnedVehiclesSummary", account)
    if type(vehicles) ~= "table" then
        vehicles = {}
    end

    local accountElement = getPlayerAccount(player)
    local accountLogin = 0
    if accountElement and not isGuestAccount(accountElement) then
        accountLogin = tonumber(getAccountData(accountElement, "caspian:lastLogin")) or 0
    end

    local x, y, z = getElementPosition(player)
    local rank = faction and tonumber(faction.rank) or tonumber(getElementData(player, "caspian:faction.rank"))
    local rankName = faction and faction.rankName
    if not rankName and rank and departmentRanks and type(getElementData(player, "caspian:faction.slug")) == "string" then
        local ranks = departmentRanks[getElementData(player, "caspian:faction.slug")]
        rankName = ranks and ranks[rank]
    end

    return {
        name = tostring(character.character_name or getPlayerName(player):gsub("#%x%x%x%x%x%x", "")),
        account = account,
        money = money,
        bank = bank,
        bankAccount = bankAccountID,
        health = math.floor(getElementHealth(player) or 0),
        armor = math.floor(getPedArmor(player) or 0),
        skin = tonumber(character.skin) or getElementModel(player),
        citizenSkin = tonumber(character.citizen_skin)
            or tonumber(getElementData(player, "caspian:citizenSkin")) or 7,
        ping = getPlayerPing(player) or 0,
        tier = adminTier(player),
        faction = (faction and faction.name) or getElementData(player, "caspian:faction.name"),
        rank = rank,
        rankName = rankName,
        onDuty = getElementData(player, "caspian:faction.duty") == true,
        jailed = getElementData(player, "caspian:faction.jailed") == true,
        dead = (getElementHealth(player) or 1) <= 0,
        zone = getZoneName(x, y, z, false) or "San Andreas",
        interior = getElementInterior(player),
        dimension = getElementDimension(player),
        createdAt = stampOf(character, "created_at"),
        lastLogin = stampOf(character, "last_login", accountLogin),
        logins = tonumber(character.logins) or 0,
        playtime = tonumber(character.playtime) or 0,
        vehicles = vehicles,
        properties = {},
        propertiesAvailable = false,
    }
end

local function buildFaction(player)
    local factionID = getElementData(player, "caspian:faction.id")
    local factionName = getElementData(player, "caspian:faction.name")
    local rank = tonumber(getElementData(player, "caspian:faction.rank"))
    local mine
    if factionID then
        mine = {
            slug = factionID,
            name = factionName or factionID,
            rank = rank,
            rankName = rank and departmentRanks[factionID] and departmentRanks[factionID][rank] or rank,
            onDuty = getElementData(player, "caspian:faction.duty") == true,
            jailed = getElementData(player, "caspian:faction.jailed") == true,
        }
    end
    return {
        mine = mine,
        departments = departments,
    }
end

local function buildVehicle(player)
    local vehicle = getPedOccupiedVehicle(player)
    if not vehicle then
        return { inVehicle = false }
    end
    local vx, vy, vz = getElementVelocity(vehicle)
    local speed = math.floor(math.sqrt(vx * vx + vy * vy + vz * vz) * 180 + 0.5)
    local driver = getVehicleOccupant(vehicle, 0)
    local passengers = 0
    local maxSeats = type(getVehicleMaxPassengers) == "function" and getVehicleMaxPassengers(vehicle) or 3
    for seat = 1, (maxSeats or 3) do
        if getVehicleOccupant(vehicle, seat) then
            passengers = passengers + 1
        end
    end
    local locked = false
    local engine = false
    local okLocked, lockedValue = pcall(getVehicleLocked, vehicle)
    if okLocked then
        locked = lockedValue == true
    end
    local okEngine, engineValue = pcall(getVehicleEngineState, vehicle)
    if okEngine then
        engine = engineValue == true
    end
    return {
        inVehicle = true,
        name = getVehicleName(vehicle) or "خودرو",
        plate = getVehiclePlateText(vehicle) or "—",
        health = getElementHealth(vehicle) or 0,
        speed = speed,
        locked = locked,
        engine = engine,
        owner = getElementData(vehicle, "caspian:vehicle.owner"),
        driver = driver and (getPlayerName(driver):gsub("#%x%x%x%x%x%x", "")) or nil,
        passengers = passengers,
        isDriver = driver == player,
    }
end

local function buildPlayers()
    local list = {}
    for _, player in ipairs(getElementsByType("player")) do
        if isReady(player) then
            local faction = getElementData(player, "caspian:faction.name")
            local x, y, z = getElementPosition(player)
            list[#list + 1] = {
                id = math.floor(tonumber((getElementID and getElementID(player)) or 0) or 0),
                name = getPlayerName(player):gsub("#%x%x%x%x%x%x", ""),
                faction = faction,
                tier = adminTier(player),
                ping = getPlayerPing(player) or 0,
                zone = getZoneName(x, y, z, false),
            }
        end
    end
    table.sort(list, function(a, b)
        return tostring(a.name):lower() < tostring(b.name):lower()
    end)
    return { list = list, count = #list }
end

local function buildJobs(player)
    local bank = bankBalance(player)
    local weight = inventorySummary(player)
    local items = 0
    if weight and tonumber(weight.count) then
        items = tonumber(weight.count)
    end
    return {
        workReward = "۳۵۰ تا ۵۰۰ دلار",
        money = getPlayerMoney(player) or 0,
        bank = bank,
        items = items,
        workActive = getElementData(player, "caspian:work.active") == true,
    }
end

local panelBuilders = {
    profile = buildProfile,
    faction = buildFaction,
    vehicle = buildVehicle,
    players = buildPlayers,
    jobs = buildJobs,
}

-- Events -------------------------------------------------------------------

addEvent("caspian:ui:ready", true)
addEventHandler("caspian:ui:ready", root, function()
    local player = client
    if not player or not isReady(player) then
        return
    end
    local account = accountNameOf(player)
    triggerClientEvent(player, "caspian:ui:settings", player, loadSettings(account))
    triggerClientEvent(player, "caspian:ui:sync", player, {
        tier = adminTier(player),
        online = #getElementsByType("player"),
    })
end)

addEvent("caspian:ui:request", true)
addEventHandler("caspian:ui:request", root, function(panelId)
    local player = client
    if not player or not isReady(player) or type(panelId) ~= "string" then
        return
    end
    if panelId == "admin" then
        if getElementData(player, "caspian:admin:duty") ~= true or adminTier(player) <= 0 then
            notify(player, "مرکز کنترل فقط در حالت Admin Duty در دسترس است.", "error")
            return
        end
        if CaspianUiServer.sendAdminSnapshot then
            CaspianUiServer.sendAdminSnapshot(player)
        end
        return
    end
    if panelId == "ticket" then
        if CaspianUiServer.sendTicketSnapshot then
            CaspianUiServer.sendTicketSnapshot(player)
        end
        return
    end
    if panelId == "donation" then
        if CaspianUiServer.sendDonationSnapshot then
            CaspianUiServer.sendDonationSnapshot(player)
        end
        return
    end
    if panelId == "inventory" then
        local inventory = resourceRunning("caspian_inventory")
        if inventory then
            triggerEvent("caspian:inventory:request", getResourceRootElement(inventory), player)
        end
        return
    end
    local builder = panelBuilders[panelId]
    if not builder then
        return
    end
    local ok, payload = pcall(builder, player)
    if not ok then
        log("Panel '" .. panelId .. "' failed: " .. tostring(payload))
        return
    end
    sendData(player, panelId, payload)
end)

addEvent("caspian:ui:saveSettings", true)
addEventHandler("caspian:ui:saveSettings", root, function(settings)
    local player = client
    if not player or not isReady(player) then
        return
    end
    local clean = sanitizeSettings(settings)
    saveSettings(accountNameOf(player), clean)
    triggerClientEvent(player, "caspian:ui:settings", player, clean)
end)

addEvent("caspian:ui:service", true)
addEventHandler("caspian:ui:service", root, function(slug, text)
    local player = client
    if not player or not isReady(player) then
        return
    end
    if type(slug) ~= "string" or not serviceSlugs[slug:lower()] then
        notify(player, "سازمان انتخابی معتبر نیست.", "error")
        return
    end
    local description = cleanText(text, 90)
    if not description or #description < 4 then
        notify(player, "شرح درخواست باید بین ۴ تا ۹۰ نویسه باشد.", "warn")
        return
    end
    if not runCommand(player, "service", slug:lower(), description) then
        notify(player, "ثبت درخواست انجام نشد؛ سیستم سازمان‌ها در دسترس نیست.", "error")
        return
    end
    notify(player, "درخواست شما برای سازمان ثبت شد.", "ok")
    audit(player, "ui.service", slug, description, "ok")
end)

addEvent("caspian:ui:runCommand", true)
addEventHandler("caspian:ui:runCommand", root, function(name)
    local player = client
    if not player or not isReady(player) or type(name) ~= "string" then
        return
    end
    if not commandWhitelist[name] then
        return
    end
    runCommand(player, name)
end)

addEvent("caspian:ui:vehicleAction", true)
addEventHandler("caspian:ui:vehicleAction", root, function(action)
    local player = client
    if not player or not isReady(player) or type(action) ~= "string" then
        return
    end
    local now = getTickCount()
    if now - (lastVehicleAction[player] or 0) < 400 then
        return
    end
    lastVehicleAction[player] = now

    local vehicle = getPedOccupiedVehicle(player)
    if not vehicle then
        notify(player, "برای این کار باید سوار خودرو باشید.", "warn")
        return
    end
    local driver = getVehicleOccupant(vehicle, 0)
    local owner = getElementData(vehicle, "caspian:vehicle.owner")
    local account = accountNameOf(player)
    local ownsVehicle = owner and (owner == account or owner == getPlayerName(player)
        or owner == getPlayerName(player):gsub("#%x%x%x%x%x%x", ""))
    if driver ~= player and not ownsVehicle then
        notify(player, "فقط راننده یا مالک خودرو می‌تواند این تنظیمات را تغییر دهد.", "error")
        return
    end

    if action == "lock" then
        local locked = getVehicleLocked(vehicle)
        setVehicleLocked(vehicle, not locked)
        notify(player, not locked and "خودرو قفل شد." or "قفل خودرو باز شد.", "ok")
    elseif action == "engine" then
        local engine = getVehicleEngineState(vehicle)
        setVehicleEngineState(vehicle, not engine)
        notify(player, not engine and "موتور روشن شد." or "موتور خاموش شد.", "ok")
    elseif action == "lights" then
        local current = getVehicleOverrideLights(vehicle) or 0
        setVehicleOverrideLights(vehicle, current == 2 and 1 or 2)
        notify(player, "وضعیت چراغ‌ها تغییر کرد.", "info")
    end
end)

-- Periodic sync: money / bank / clock / online count for the HUD.
setTimer(function()
    local online = #getElementsByType("player")
    local real = getRealTime()
    for _, player in ipairs(getElementsByType("player")) do
        if isReady(player) then
            local bank = bankBalance(player)
            triggerClientEvent(player, "caspian:ui:sync", player, {
                online = online,
                bank = bank,
                tier = adminTier(player),
                time = { hour = real.hour, minute = real.minute, day = real.monthday, month = real.month + 1 },
                inventory = inventorySummary(player),
            })
        end
    end
end, 5000, 0)

addEventHandler("onPlayerQuit", root, function()
    lastVehicleAction[source] = nil
end)

addEventHandler("onResourceStart", resourceRoot, function()
    db = dbConnect("sqlite", "caspian_ui.db")
    if not db then
        log("Could not open caspian_ui.db; stopping resource.")
        stopResource(getThisResource())
        return
    end
    if not dbExec(db, [[
        CREATE TABLE IF NOT EXISTS ui_settings (
            account TEXT PRIMARY KEY,
            payload TEXT NOT NULL DEFAULT '{}'
        )
    ]]) then
        log("Could not create ui_settings; stopping resource.")
        stopResource(getThisResource())
        return
    end
    log("Caspian UI ready.")
end)

-- Shared with the admin module.
CaspianUiServer = CaspianUiServer or {}
CaspianUiServer.accountNameOf = accountNameOf
CaspianUiServer.isReady = isReady
CaspianUiServer.adminTier = adminTier
CaspianUiServer.hasPermission = hasPermission
CaspianUiServer.audit = audit
CaspianUiServer.notify = notify
CaspianUiServer.startedAt = function()
    return startedAt
end
CaspianUiServer.safeCall = safeCall
CaspianUiServer.resourceRunning = resourceRunning
CaspianUiServer.log = log
