-- Caspian Inventory CEF bridge, optimized for FPS.
-- The browser is created once, preloaded while hidden, and reused between opens.

local browserGui
local browser
local opened = false
local browserReady = false
local pendingItems
local pendingInfo

local PANEL_W, PANEL_H = 720, 560

local function inventoryRoot()
    local resource = getResourceFromName("caspian_inventory")
    if resource and getResourceState(resource) == "running" then
        return getResourceRootElement(resource)
    end
end

local function authed()
    return getElementData(localPlayer, "caspian:authenticated") == true
end

local function requestData()
    local root = inventoryRoot()
    if root and authed() then
        triggerServerEvent("caspian:inventory:request", root)
    end
end

local function sendAction(name, slot, value)
    local root = inventoryRoot()
    if root then
        triggerServerEvent("caspian:inventory:action", root, name, slot, value)
    end
end

local function categoryFor(def)
    local category = tostring(def.category or "misc")
    if category == "weapon" or category == "ammo" then return "weapon" end
    if category == "food" or category == "drink" or category == "medical" or category == "drug" then return "consumable" end
    if category == "key" then return "key" end
    return "misc"
end

local iconByKey = {
    phone = "fa-mobile-screen-button",
    id_card = "fa-id-card",
    license = "fa-address-card",
    water = "fa-bottle-water",
    bread = "fa-bread-slice",
    bandage = "fa-kit-medical",
    medkit = "fa-kit-medical",
    radio = "fa-walkie-talkie",
    car_key = "fa-key",
}

local function iconFor(key, def)
    if iconByKey[key] then return iconByKey[key] end
    local category = tostring(def.category or "misc")
    if category == "weapon" then return "fa-gun" end
    if category == "ammo" then return "fa-bullets" end
    if category == "food" then return "fa-utensils" end
    if category == "drink" then return "fa-bottle-water" end
    if category == "medical" then return "fa-kit-medical" end
    if category == "key" then return "fa-key" end
    if category == "tool" then return "fa-screwdriver-wrench" end
    return "fa-box-open"
end

local function colorFor(category)
    if category == "weapon" then return "text-[#F3CE68]" end
    if category == "consumable" then return "text-emerald-400" end
    if category == "key" then return "text-sky-400" end
    return "text-slate-300"
end

local function normalizeItems(payload)
    local catalog = {}
    for _, def in ipairs(payload.catalog or {}) do catalog[def.key] = def end
    local result = {}
    for _, slot in ipairs(payload.slots or {}) do
        local def = slot.item and catalog[slot.item]
        if def then
            local category = categoryFor(def)
            result[#result + 1] = {
                slot = tonumber(slot.slot) or 1,
                id = slot.item,
                name = def.name or slot.item,
                category = category,
                count = tonumber(slot.count) or 1,
                weight = tonumber(def.weight) or 0,
                durability = 100,
                icon = iconFor(slot.item, def),
                color = colorFor(category),
                desc = def.description or "توضیحی برای این آیتم ثبت نشده است.",
            }
        end
    end
    return result
end

local function playerInfo(payload)
    local playerId = getElementData(localPlayer, "playerid")
        or getElementData(localPlayer, "id")
        or getElementData(localPlayer, "caspian:id")
        or 0
    local bank = getElementData(localPlayer, "bank")
        or getElementData(localPlayer, "caspian:bank")
        or 0
    return {
        name = (getPlayerName(localPlayer) or "Player"):gsub("#%x%x%x%x%x%x", ""),
        id = tonumber(playerId) or 0,
        cash = tonumber(payload.money) or 0,
        bank = tonumber(bank) or 0,
        maxWeight = tonumber(payload.maxWeight) or 45,
    }
end

local function executeJavascript(functionName, value)
    if not browserReady or not browser or not isElement(browser) then return false end
    local json = toJSON(value)
    if not json then return false end
    executeBrowserJavascript(browser,
        "if (window." .. functionName .. ") window." .. functionName .. "(" .. json .. ");")
    return true
end

local function flushData()
    if pendingItems then
        if executeJavascript("updateInventoryFromMTA", pendingItems) then pendingItems = nil end
    end
    if pendingInfo then
        if executeJavascript("setPlayerInfo", pendingInfo) then pendingInfo = nil end
    end
end

local function closeInventory()
    opened = false
    pendingItems = nil
    pendingInfo = nil
    if browserGui and isElement(browserGui) then guiSetVisible(browserGui, false) end
    showCursor(false)
    guiSetInputEnabled(false)
end

local function positionBrowser()
    if not browserGui or not isElement(browserGui) then return end
    local sw, sh = guiGetScreenSize()
    local width = math.min(PANEL_W, math.max(520, sw - 24))
    local height = math.min(PANEL_H, math.max(420, sh - 24))
    local x, y = math.floor((sw - width) / 2), math.floor((sh - height) / 2)
    guiSetPosition(browserGui, x, y, false)
    guiSetSize(browserGui, width, height, false)
end

local function createBrowserOnce()
    if browserGui and isElement(browserGui) then return true end
    browserGui = guiCreateBrowser(0, 0, PANEL_W, PANEL_H, true, false, false)
    if not browserGui then
        outputChatBox("[Inventory] ساخت پنل CEF ممکن نشد.", 255, 100, 100)
        return false
    end
    browser = guiGetBrowser(browserGui)
    guiSetVisible(browserGui, false)
    positionBrowser()
    return true
end

local function openInventory()
    if opened or not authed() then return end
    if not createBrowserOnce() then return end
    positionBrowser()
    opened = true
    if browserReady then guiSetVisible(browserGui, true) end
    showCursor(true)
    guiSetInputEnabled(true)
    requestData()
end

addEvent("caspian:inventory:data", true)
addEventHandler("caspian:inventory:data", root, function(payload)
    if type(payload) ~= "table" or not opened then return end
    pendingItems = normalizeItems(payload)
    pendingInfo = playerInfo(payload)
    flushData()
end)

addEvent("caspian:inventory:open", true)
addEventHandler("caspian:inventory:open", root, openInventory)

addEvent("caspian:closeInventory", true)
addEventHandler("caspian:closeInventory", root, closeInventory)

addEvent("caspian:inventoryReady", true)
addEventHandler("caspian:inventoryReady", root, requestData)

addEvent("caspian:moveItem", true)
addEventHandler("caspian:moveItem", root, function(fromSlot, toSlot)
    sendAction("move", tonumber(fromSlot), tonumber(toSlot))
end)

addEvent("caspian:useItem", true)
addEventHandler("caspian:useItem", root, function(slot)
    sendAction("use", tonumber(slot))
end)

addEvent("caspian:splitItem", true)
addEventHandler("caspian:splitItem", root, function(slot, targetSlot, amount)
    sendAction("split", tonumber(slot), { target = tonumber(targetSlot), amount = tonumber(amount) })
end)

addEvent("caspian:giveItem", true)
addEventHandler("caspian:giveItem", root, function(slot, itemId, amount)
    sendAction("give", tonumber(slot), { item = tostring(itemId or ""), amount = tonumber(amount) })
end)

addEvent("caspian:dropItem", true)
addEventHandler("caspian:dropItem", root, function(slot, itemId, amount)
    sendAction("drop", tonumber(slot), tonumber(amount))
end)

addEvent("caspian:inventory:result", true)
addEventHandler("caspian:inventory:result", root, function(ok, message)
    if message then executeJavascript("setInventoryStatusFromLua", { ok = ok == true, message = tostring(message) }) end
end)

bindKey("e", "down", function()
    if isMTAWindowActive() or isChatBoxInputActive() or isConsoleActive() then return end
    if opened then closeInventory() else openInventory() end
end)

addEventHandler("onClientBrowserCreated", root, function()
    if source ~= browser then return end
    loadBrowserURL(source, "http://mta/local/inventory.html")
end)

addEventHandler("onClientBrowserDocumentReady", root, function()
    if source ~= browser then return end
    browserReady = true
    if opened and browserGui and isElement(browserGui) then guiSetVisible(browserGui, true) end
    flushData()
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
    createBrowserOnce()
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    if browserGui and isElement(browserGui) then destroyElement(browserGui) end
    browserGui, browser = nil, nil
end)
