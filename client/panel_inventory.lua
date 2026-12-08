-- Caspian Inventory - Native MTA DX edition
-- Replaces the old CEF bridge. Rendering is attached only while the panel is open.

local opened = false
local items, itemBySlot = {}, {}
local selectedSlot = false
local playerInfo = { name = "Player", id = 0, cash = 0, bank = 0, maxWeight = 45 }
local totalWeight = 0
local maxSlots = 30 -- Caspian inventory gameplay configuration; server payload may override it.
local activeCategory = "all"
local searchText = ""
local scrollRow = 0
local pressedSlot = false
local dragTarget = false
local dragMoved = false
local dragStartX, dragStartY = 0, 0
local lastActionTick = 0
local clickPending, clickX, clickY = false, 0, 0
local textures = {}
local searchEdit
local modal = false
local modalEdit
local textInputFocused = false
local lastRequest = 0
local PANEL = {}
local renderInventory
local SW, SH, SCALE = 0, 0, 1
local layout = {}

local C = {
    bg = tocolor(7, 11, 20, 248),
    panel = tocolor(12, 18, 30, 250),
    panel2 = tocolor(17, 25, 40, 255),
    slot = tocolor(14, 20, 33, 255),
    slotHover = tocolor(26, 37, 56, 255),
    line = tocolor(55, 72, 98, 210),
    lineSoft = tocolor(55, 72, 98, 105),
    gold = tocolor(244, 201, 107, 255),
    goldSoft = tocolor(244, 201, 107, 55),
    blue = tocolor(30, 174, 218, 255),
    green = tocolor(63, 205, 154, 255),
    red = tocolor(235, 82, 105, 255),
    text = tocolor(235, 241, 250, 255),
    muted = tocolor(151, 166, 188, 255),
    dim = tocolor(95, 112, 137, 255),
    white = tocolor(255, 255, 255, 255),
}

local assetPaths = {
    logo = "assets/inventory-ref/LOGO.png",
    frame = "assets/inventory-ref/Bagrand.png",
    search = "assets/inventory-ref/JOST VA JO.png",
    slotEmpty = "assets/inventory-ref/item.png",
    slotSelected = "assets/inventory-ref/6.png",
    close = "assets/inventory-ref/15.png",
    slotGold = "assets/inventory-ref/5.png",
    slotBlue = "assets/inventory-ref/14.png",
    slotBadge = "assets/inventory-ref/7.png",
    divider = "assets/inventory-ref/19.png",
    capacity = "assets/inventory-ref/CAPACITY.png",
    bank = "assets/inventory-ref/hasab banky.png",
    cash = "assets/inventory-ref/pol nagd.png",
    all = "assets/inventory-ref/All item.png",
    weapon = "assets/inventory-ref/Selah.png",
    documents = "assets/inventory-ref/Madarek.png",
    misc = "assets/inventory-ref/item.png",
    use = "assets/inventory-ref/USE.png",
    give = "assets/inventory-ref/Entagal.png",
    split = "assets/inventory-ref/Tagsim.png",
    drop = "assets/inventory-ref/Rozamin Andakhtan.png",
    consumable = "assets/inventory-ref/masrafy.png",
}

local function loadTextures()
    for key, path in pairs(assetPaths) do
        if fileExists(path) then
            local texture = dxCreateTexture(path, "argb", true, "clamp")
            if texture then textures[key] = texture end
        end
    end
end

local function destroyTextures()
    for key, texture in pairs(textures) do
        if isElement(texture) then destroyElement(texture) end
        textures[key] = nil
    end
end

local function refreshScreen()
    SW, SH = guiGetScreenSize()
    SCALE = math.max(0.72, math.min(1.15, math.min(SW / 1440, SH / 900)))
    local widthRatio = SW < 1100 and 0.88 or 0.56
    local heightRatio = SH < 700 and 0.82 or 0.58
    local w = math.min(SW - 24, math.max(700 * SCALE, SW * widthRatio))
    local h = math.min(SH - 24, math.max(470 * SCALE, SH * heightRatio))
    local x, y = math.floor((SW - w) / 2), math.floor((SH - h) / 2)
    local pad = 16 * SCALE
    local headerH, tabsH, footerH = 62 * SCALE, 42 * SCALE, 25 * SCALE
    local bodyY = y + headerH + tabsH + 10 * SCALE
    local bodyH = h - headerH - tabsH - footerH - 20 * SCALE
    local bodyW = w - pad * 2
    local inspectorW = math.max(220 * SCALE, bodyW * 0.34)
    local gap = 14 * SCALE
    local gridX = x + pad + inspectorW + gap
    local gridW = bodyW - inspectorW - gap
    local gridY = bodyY + 2 * SCALE
    local gridH = bodyH - 4 * SCALE
    local slotGap = 7 * SCALE
    local slotSize = math.min((gridW - slotGap * 6) / 7, (gridH - slotGap * 4) / 5)
    layout = {
        x=x, y=y, w=w, h=h, pad=pad, headerH=headerH, tabsH=tabsH,
        bodyY=bodyY, bodyH=bodyH, inspectorX=x+pad, inspectorW=inspectorW,
        gridX=gridX, gridY=gridY, gridW=gridW, gridH=gridH,
        slotGap=slotGap, slotSize=slotSize, footerY=y+h-footerH,
    }
end

local function drawText(text, x, y, w, h, color, scale, align)
    dxDrawText(tostring(text or ""), x, y, x+w, y+h, color or C.text,
        (scale or 0.82) * SCALE, "default-bold", align or "right", "center",
        true, false, true, false, true)
end

local function drawPanel(x, y, w, h, color, border)
    dxDrawRectangle(x, y, w, h, color or C.panel, true)
    dxDrawRectangle(x, y, w, 1, border or C.line, true)
    dxDrawRectangle(x, y+h-1, w, 1, border or C.line, true)
    dxDrawRectangle(x, y, 1, h, border or C.line, true)
    dxDrawRectangle(x+w-1, y, 1, h, border or C.line, true)
end

local function drawImage(key, x, y, w, h, alpha)
    local texture = textures[key]
    if texture and isElement(texture) then
        dxDrawImage(x, y, w, h, texture, 0, 0, 0, tocolor(255,255,255,alpha or 255), true)
        return true
    end
    return false
end

local function hovered(x, y, w, h)
    local mx, my = getCursorPosition()
    if not mx then return false end
    mx, my = mx * SW, my * SH
    return mx >= x and mx <= x+w and my >= y and my <= y+h
end

local function clicked(x, y, w, h)
    if not clickPending then return false end
    if clickX >= x and clickX <= x+w and clickY >= y and clickY <= y+h then
        clickPending = false
        return true
    end
    return false
end

local function button(label, x, y, w, h, key, color)
    local over = hovered(x,y,w,h)
    if key and (key=="use" or key=="give" or key=="split" or key=="drop" or key=="close") then
        drawImage(key,x,y,w,h)
        if over then dxDrawRectangle(x,y,w,h,tocolor(255,255,255,18),true) end
        return clicked(x,y,w,h)
    end
    dxDrawRectangle(x, y, w, h, over and tocolor(31,45,65,255) or (color or C.panel2), true)
    dxDrawRectangle(x, y, w, 1, over and C.gold or C.line, true)
    dxDrawRectangle(x, y+h-1, w, 1, C.line, true)
    dxDrawRectangle(x, y, 1, h, C.line, true)
    dxDrawRectangle(x+w-1, y, 1, h, C.line, true)
    local iconW = h * 0.62
    if key then drawImage(key, x+w-iconW-5*SCALE, y+(h-iconW)/2, iconW, iconW) end
    drawText(label, x+5*SCALE, y, w-iconW-10*SCALE, h, C.text, 0.72, "center")
    return clicked(x,y,w,h)
end

local function categoryOf(def)
    local c = tostring(def.category or "misc"):lower()
    if c == "weapon" or c == "ammo" then return "weapon" end
    if c == "food" or c == "drink" or c == "medical" or c == "drug" then return "consumable" end
    if c == "key" then return "key" end
    if c == "document" or c == "documents" or c == "license" then return "documents" end
    return "misc"
end

local function normalize(payload)
    local catalog = {}
    for _, def in ipairs(type(payload.catalog) == "table" and payload.catalog or {}) do
        if type(def) == "table" and def.key then catalog[tostring(def.key)] = def end
    end
    items, itemBySlot, totalWeight = {}, {}, 0
    maxSlots = math.max(1, math.min(35, math.floor(tonumber(payload.maxSlots or payload.slotLimit) or 30)))
    for _, slotData in ipairs(type(payload.slots) == "table" and payload.slots or {}) do
        if type(slotData) == "table" then
            local slot = math.floor(tonumber(slotData.slot) or 0)
            local key = tostring(slotData.item or "")
            local def = catalog[key]
            if slot >= 1 and slot <= maxSlots and key ~= "" and def then
                local count = math.max(1, math.floor(tonumber(slotData.count) or 1))
                local weight = math.max(0, tonumber(def.weight) or 0)
                local category = categoryOf(def)
                local item = {
                    slot=slot, id=key, name=tostring(def.name or key),
                    category=category, count=count, weight=weight,
                    durability=tonumber(slotData.durability) or tonumber(def.durability) or 100,
                    desc=tostring(def.description or "توضیحی برای این آیتم ثبت نشده است."),
                }
                items[#items+1] = item
                itemBySlot[slot] = item
                totalWeight = totalWeight + weight * count
            end
        end
    end
    table.sort(items, function(a,b) return a.slot < b.slot end)
    local pid = getElementData(localPlayer,"playerid") or getElementData(localPlayer,"id")
        or getElementData(localPlayer,"caspian:id") or 0
    local bank = getElementData(localPlayer,"bank") or getElementData(localPlayer,"caspian:bank") or 0
    playerInfo = {
        name=(getPlayerName(localPlayer) or "Player"):gsub("#%x%x%x%x%x%x",""),
        id=tonumber(pid) or 0, cash=tonumber(payload.money) or getPlayerMoney(localPlayer) or 0,
        bank=tonumber(payload.bank) or tonumber(bank) or 0,
        maxWeight=math.max(1,tonumber(payload.maxWeight) or 45),
    }
end

local function inventoryResourceRoot()
    local resource = getResourceFromName("caspian_inventory")
    if resource and getResourceState(resource) == "running" then
        return getResourceRootElement(resource)
    end
    return false
end

local function requestData()
    local rootElement = inventoryResourceRoot()
    if rootElement and getElementData(localPlayer,"caspian:authenticated") == true then
        triggerServerEvent("caspian:inventory:request", rootElement)
        lastRequest = getTickCount()
    end
end

local function sendAction(action, slot, value)
    local rootElement = inventoryResourceRoot()
    local now = getTickCount()
    if now - lastActionTick < 180 then return false end
    if rootElement then
        lastActionTick = now
        triggerServerEvent("caspian:inventory:action", rootElement, action, slot, value)
        return true
    else
        outputDebugString("[Caspian Inventory] caspian_inventory resource is not running.", 2)
    end
end

local function closeInventory()
    if not opened then return end
    opened, modal, pressedSlot, clickPending = false, false, false, false
    if isElement(searchEdit) then guiSetVisible(searchEdit, false) end
    if isElement(modalEdit) then guiSetVisible(modalEdit, false) end
    showCursor(false)
    guiSetInputMode("allow_binds")
    removeEventHandler("onClientRender", root, renderInventory)
end

local function openInventory()
    if opened or getElementData(localPlayer,"caspian:authenticated") ~= true then return end
    opened = true
    selectedSlot = selectedSlot or false
    modal = false
    refreshScreen()
    if not isElement(searchEdit) then
        searchEdit = guiCreateEdit(0,0,10,10,"",false)
        guiSetAlpha(searchEdit,0)
        guiEditSetMaxLength(searchEdit,32)
    end
    guiSetVisible(searchEdit,true)
    guiSetText(searchEdit,searchText)
    showCursor(true)
    guiSetInputMode("no_binds_when_editing")
    addEventHandler("onClientRender", root, renderInventory)
    requestData()
end

local function firstFreeSlot()
    for slot=1,maxSlots do if not itemBySlot[slot] then return slot end end
    return 0
end

local function filteredItems()
    local result = {}
    local needle = tostring(searchText or ""):lower()
    for _, item in ipairs(items) do
        local categoryMatch = activeCategory == "all"
            or (activeCategory == "weapon" and item.category == "weapon")
            or (activeCategory == "consumable" and item.category == "consumable")
            or (activeCategory == "documents" and item.category == "documents")
            or (activeCategory == "misc" and (item.category == "misc" or item.category == "key"))
        local searchMatch = needle == "" or item.name:lower():find(needle,1,true)
            or item.id:lower():find(needle,1,true)
        if categoryMatch and searchMatch then result[#result+1] = item end
    end
    return result
end

local function slotAt(mx,my)
    local l=layout
    local size,gap=l.slotSize,l.slotGap
    for row=0,4 do
        for col=0,6 do
            local x=l.gridX+col*(size+gap)
            local y=l.gridY+row*(size+gap)
            if mx>=x and mx<=x+size and my>=y and my<=y+size then
                local slot = row*7+col+1
                return slot <= maxSlots and slot or false
            end
        end
    end
    return false
end

local function drawHeader()
    local l=layout
    dxDrawRectangle(l.x,l.y,l.w,l.h,C.bg,true)
    dxDrawRectangle(l.x,l.y,l.w,2*SCALE,C.gold,true)
    dxDrawRectangle(l.x,l.y+l.h-2*SCALE,l.w,2*SCALE,C.blue,true)
    drawImage("frame",l.x,l.y,l.w,l.h)
    local logoSize=42*SCALE
    drawImage("logo",l.x+l.w-58*SCALE,l.y+10*SCALE,logoSize,logoSize)
    drawText("CASPIAN ROLEPLAY",l.x+l.w-270*SCALE,l.y+9*SCALE,205*SCALE,22*SCALE,C.gold,1.0)
    drawText("ID: "..tostring(playerInfo.id),l.x+l.w-345*SCALE,l.y+13*SCALE,65*SCALE,17*SCALE,C.blue,0.68,"center")
    drawText(playerInfo.name,l.x+l.w-390*SCALE,l.y+32*SCALE,325*SCALE,18*SCALE,C.muted,0.68)
    local capX=l.x+18*SCALE
    drawImage("capacity",capX,l.y+12*SCALE,170*SCALE,38*SCALE)
    drawText(string.format("%.1f/%.1f kg",totalWeight,playerInfo.maxWeight),capX+3*SCALE,l.y+7*SCALE,105*SCALE,17*SCALE,C.gold,0.67,"center")
    local cashX=capX+178*SCALE
    drawImage("cash",cashX,l.y+12*SCALE,98*SCALE,38*SCALE)
    drawText("$ "..tostring(math.floor(playerInfo.cash)),cashX+5*SCALE,l.y+18*SCALE,70*SCALE,20*SCALE,C.green,0.78,"center")
    local bankX=cashX+105*SCALE
    drawImage("bank",bankX,l.y+12*SCALE,98*SCALE,38*SCALE)
    drawText("$ "..tostring(math.floor(playerInfo.bank)),bankX+5*SCALE,l.y+18*SCALE,70*SCALE,20*SCALE,C.blue,0.78,"center")
    if button("",l.x+10*SCALE,l.y+12*SCALE,32*SCALE,32*SCALE,"close") then closeInventory() end
end

local function drawTabs()
    local l=layout
    local tabs={
        {id="all",label="همه",asset="all",w=74},
        {id="weapon",label="سلاح و مهمات",asset="weapon",w=120},
        {id="consumable",label="مصرفی",asset="consumable",w=88},
        {id="documents",label="کلید و مدارک",asset="documents",w=105},
        {id="misc",label="سایر",asset=false,w=70},
    }
    local x=l.x+l.w-12*SCALE
    local y=l.y+l.headerH+5*SCALE
    for _,tab in ipairs(tabs) do
        local w=tab.w*SCALE
        x=x-w
        local active=activeCategory==tab.id
        local over=hovered(x,y,w,30*SCALE)
        if tab.asset then
            drawImage(tab.asset,x,y,w,30*SCALE)
            if active or over then dxDrawRectangle(x,y,w,30*SCALE,tocolor(255,255,255,active and 16 or 9),true) end
        else
            dxDrawRectangle(x,y,w,30*SCALE,active and tocolor(43,35,20,255) or (over and C.slotHover or C.panel2),true)
            dxDrawRectangle(x,y,w,1,active and C.gold or C.line,true)
            drawText(tab.label,x+4*SCALE,y,w-8*SCALE,30*SCALE,active and C.gold or C.muted,0.68,"center")
        end
        if clicked(x,y,w,30*SCALE) then activeCategory=tab.id; scrollRow=0 end
        x=x-6*SCALE
    end
    local searchX=l.x+14*SCALE
    local searchY=y
    local searchW=190*SCALE
    drawImage("search",searchX,searchY,searchW,30*SCALE)
    guiSetPosition(searchEdit,searchX+5*SCALE,searchY+3*SCALE,false)
    guiSetSize(searchEdit,searchW-10*SCALE,24*SCALE,false)
    searchText=guiGetText(searchEdit) or ""
    drawText(searchText=="" and "جستجوی آیتم..." or searchText,searchX+8*SCALE,searchY,searchW-16*SCALE,30*SCALE,C.muted,0.68)
end

local function drawSlots()
    local l=layout
    local size,gap=l.slotSize,l.slotGap
    local filtered=filteredItems()
    local visible={}
    for _,item in ipairs(filtered) do visible[item.slot]=item end
    for row=0,4 do
        for col=0,6 do
            local slot=row*7+col+1
            local x=l.gridX+col*(size+gap)
            local y=l.gridY+row*(size+gap)
            local item=visible[slot]
            local isAvailable=slot<=maxSlots
            local isSelected=selectedSlot==slot
            local isDragTarget=dragTarget==slot and pressedSlot and pressedSlot~=slot
            local over=hovered(x,y,size,size)
            drawImage(isSelected and "slotSelected" or "slotEmpty",x,y,size,size,isAvailable and 255 or 70)
            if over and isAvailable then dxDrawRectangle(x,y,size,size,tocolor(255,255,255,12),true) end
            if isDragTarget and isAvailable then
                dxDrawRectangle(x,y,size,size,tocolor(42,190,145,48),true)
                dxDrawRectangle(x,y,size,2*SCALE,C.green,true)
                dxDrawRectangle(x,y+size-2*SCALE,size,2*SCALE,C.green,true)
                dxDrawRectangle(x,y,2*SCALE,size,C.green,true)
                dxDrawRectangle(x+size-2*SCALE,y,2*SCALE,size,C.green,true)
            end
            if isAvailable then drawText(slot,x+3*SCALE,y+2*SCALE,16*SCALE,12*SCALE,C.blue,0.55,"left") end
            if item then
                local iconLabel=item.category=="weapon" and "W"
                    or item.category=="consumable" and "C"
                    or item.category=="documents" and "D"
                    or item.category=="key" and "K" or "I"
                local iconColor=item.category=="weapon" and C.gold
                    or item.category=="consumable" and C.green
                    or item.category=="documents" and C.blue or C.text
                drawText(iconLabel,x+size*0.18,y+size*0.18,size*0.64,size*0.60,iconColor,1.35,"center")
                if item.category=="weapon" then drawImage("slotGold",x+size-25*SCALE,y+3*SCALE,21*SCALE,10*SCALE)
                elseif item.category=="documents" then drawImage("slotBlue",x+size-25*SCALE,y+3*SCALE,21*SCALE,10*SCALE) end
                if item.count>1 then
                    drawImage("slotBadge",x+size-31*SCALE,y+size-17*SCALE,28*SCALE,13*SCALE)
                    drawText("x"..item.count,x+size-31*SCALE,y+size-17*SCALE,28*SCALE,13*SCALE,C.text,0.55,"center")
                end
                if isSelected then
                    dxDrawRectangle(x+size-7*SCALE,y+4*SCALE,4*SCALE,4*SCALE,C.blue,true)
                end
            end
        end
    end
end

local function drawDragPreview()
    if not pressedSlot or not dragMoved then return end
    local item = itemBySlot[pressedSlot]
    local mx,my = getCursorPosition()
    if not item or not mx then return end
    mx,my = mx*SW,my*SH
    local size = layout.slotSize*0.82
    local x,y = mx-size/2,my-size/2
    dxDrawRectangle(x,y,size,size,tocolor(9,15,27,225),true)
    dxDrawRectangle(x,y,size,2*SCALE,C.gold,true)
    dxDrawRectangle(x,y+size-2*SCALE,size,2*SCALE,C.gold,true)
    drawText(item.category=="weapon" and "W" or item.category=="consumable" and "C" or item.category=="documents" and "D" or "I",x,y,size,size,C.gold,1.1,"center")
    if item.count>1 then drawText("x"..item.count,x,y+size-18*SCALE,size,15*SCALE,C.text,0.62,"center") end
end

local function drawInspector()
    local l=layout
    local x,y,w,h=l.inspectorX,l.bodyY,l.inspectorW,l.bodyH
    drawPanel(x,y,w,h,C.panel,C.line)
    drawText("بازرسی آیتم  (INSPECTOR)",x+12*SCALE,y+8*SCALE,w-24*SCALE,24*SCALE,C.muted,0.72)
    dxDrawRectangle(x+12*SCALE,y+37*SCALE,w-24*SCALE,1,C.lineSoft,true)
    local item=selectedSlot and itemBySlot[selectedSlot]
    if not item then
        drawImage("misc",x+w*0.34,y+h*0.22,w*0.32,w*0.32,120)
        drawText("یک آیتم را انتخاب کنید",x+12*SCALE,y+h*0.52,w-24*SCALE,28*SCALE,C.muted,0.78,"center")
        drawText("جزئیات و عملیات آیتم اینجا نمایش داده می‌شود",x+12*SCALE,y+h*0.60,w-24*SCALE,24*SCALE,C.dim,0.62,"center")
        return
    end
    drawImage("slotSelected",x+w-72*SCALE,y+48*SCALE,52*SCALE,52*SCALE)
    local detailIcon=item.category=="weapon" and "W" or item.category=="consumable" and "C"
        or item.category=="documents" and "D" or item.category=="key" and "K" or "I"
    drawText(detailIcon,x+w-72*SCALE,y+48*SCALE,52*SCALE,52*SCALE,C.gold,1.25,"center")
    drawText(item.name,x+12*SCALE,y+47*SCALE,w-88*SCALE,24*SCALE,C.text,0.82)
    drawText(string.format("%.2f kg",item.weight*item.count),x+12*SCALE,y+73*SCALE,82*SCALE,18*SCALE,C.gold,0.65,"left")
    drawText(item.category=="weapon" and "سلاح و مهمات" or item.category=="consumable" and "مصرفی" or item.category=="documents" and "کلید و مدارک" or "متفرقه",
        x+98*SCALE,y+72*SCALE,w-112*SCALE,20*SCALE,C.muted,0.62)
    local descY=y+112*SCALE
    drawImage("divider",x+12*SCALE,descY,w-24*SCALE,56*SCALE)
    drawText(item.desc,x+20*SCALE,descY+4*SCALE,w-40*SCALE,48*SCALE,C.muted,0.66)
    local durability=math.max(0,math.min(100,item.durability))
    drawText("سلامت / دوام",x+12*SCALE,descY+62*SCALE,w-24*SCALE,18*SCALE,C.muted,0.62)
    drawText(tostring(math.floor(durability)).."%",x+12*SCALE,descY+80*SCALE,50*SCALE,16*SCALE,C.blue,0.66,"left")
    dxDrawRectangle(x+12*SCALE,descY+101*SCALE,w-24*SCALE,4*SCALE,tocolor(40,52,70,255),true)
    dxDrawRectangle(x+12*SCALE,descY+101*SCALE,(w-24*SCALE)*durability/100,4*SCALE,C.green,true)
    local by=descY+114*SCALE
    local bh=31*SCALE
    if button("استفاده / تجهیز",x+12*SCALE,by,w-24*SCALE,bh,"use",tocolor(77,59,23,255)) then
        sendAction("use",item.slot)
    end
    by=by+bh+7*SCALE
    local half=(w-31*SCALE)/2
    if button("انتقال به فرد",x+12*SCALE,by,half,bh,"give",tocolor(9,74,108,255)) then
        modal={kind="give",slot=item.slot,title="انتقال آیتم",hint="شناسه بازیکن و تعداد را با ویرگول جدا کنید (مثلاً 42,2)"}
    end
    if button("تقسیم تعداد",x+19*SCALE+half,by,half,bh,"split",tocolor(29,38,55,255)) then
        modal={kind="split",slot=item.slot,title="تقسیم آیتم",hint="تعداد مورد نظر را وارد کنید"}
    end
    by=by+bh+7*SCALE
    if button("دور انداختن روی زمین",x+12*SCALE,by,w-24*SCALE,bh,"drop",tocolor(65,13,29,255)) then
        modal={kind="drop",slot=item.slot,title="انداختن آیتم",hint="تعداد مورد نظر را وارد کنید"}
    end
end

local function drawModal()
    if not modal then return end
    local l=layout
    local w,h=310*SCALE,190*SCALE
    local x,y=l.x+(l.w-w)/2,l.y+(l.h-h)/2
    dxDrawRectangle(0,0,SW,SH,tocolor(0,0,0,155),true)
    drawPanel(x,y,w,h,C.panel,C.gold)
    drawText(modal.title,x+12*SCALE,y+10*SCALE,w-24*SCALE,25*SCALE,C.gold,0.86)
    drawText(modal.hint,x+12*SCALE,y+40*SCALE,w-24*SCALE,28*SCALE,C.muted,0.68)
    if not isElement(modalEdit) then
        modalEdit=guiCreateEdit(0,0,10,10,"",false)
        guiSetAlpha(modalEdit,0)
        guiEditSetMaxLength(modalEdit,12)
    end
    guiSetVisible(modalEdit,true)
    guiSetPosition(modalEdit,x+16*SCALE,y+78*SCALE,false)
    guiSetSize(modalEdit,w-32*SCALE,30*SCALE,false)
    dxDrawRectangle(x+12*SCALE,y+76*SCALE,w-24*SCALE,34*SCALE,C.panel2,true)
    dxDrawRectangle(x+12*SCALE,y+76*SCALE,w-24*SCALE,1,C.line,true)
    drawText(guiGetText(modalEdit),x+18*SCALE,y+77*SCALE,w-36*SCALE,32*SCALE,C.text,0.75)
    if button("تأیید",x+12*SCALE,y+h-48*SCALE,(w-30*SCALE)/2,32*SCALE,nil,tocolor(75,58,25,255)) then
        local raw=guiGetText(modalEdit) or ""
        if modal.kind=="give" then
            local targetId, amount=raw:match("^%s*(%d+)%s*,%s*(%d+)%s*$")
            if targetId and amount and tonumber(amount)>0 then
                sendAction("give",modal.slot,{item=tostring(math.floor(tonumber(targetId))),amount=math.floor(tonumber(amount))})
            end
        else
            local value=tonumber(raw)
            if value and value>0 then
                if modal.kind=="split" then
                    local target=firstFreeSlot()
                    if target>0 then sendAction("split",modal.slot,{target=target,amount=math.floor(value)}) end
                elseif modal.kind=="drop" then
                    sendAction("drop",modal.slot,math.floor(value))
                end
            end
        end
        modal=false
        guiSetVisible(modalEdit,false)
    end
    if button("انصراف",x+w/2+3*SCALE,y+h-48*SCALE,(w-30*SCALE)/2,32*SCALE,nil,tocolor(35,42,58,255)) then
        modal=false
        guiSetVisible(modalEdit,false)
    end
end

renderInventory = function()
    if not opened then return end
    if SW~=guiGetScreenSize() then refreshScreen() end
    if pressedSlot then
        local mx,my=getCursorPosition()
        if mx then
            mx,my=mx*SW,my*SH
            if math.abs(mx-dragStartX)>5*SCALE or math.abs(my-dragStartY)>5*SCALE then dragMoved=true end
            dragTarget=slotAt(mx,my)
        end
    end
    dxDrawRectangle(0,0,SW,SH,tocolor(2,4,9,130),false)
    drawHeader()
    drawTabs()
    drawInspector()
    drawSlots()
    drawDragPreview()
    drawText("آماده دریافت دستورات سرور Caspian RP",layout.x+20*SCALE,layout.footerY,layout.w-40*SCALE,20*SCALE,C.dim,0.62)
    if modal then drawModal() end
    if clickPending then clickPending=false end
end

addEvent("caspian:inventory:data",true)
addEventHandler("caspian:inventory:data",root,function(payload)
    if type(payload)~="table" then return end
    normalize(payload)
end)

addEvent("caspian:inventory:open",true)
addEventHandler("caspian:inventory:open",root,openInventory)

addEvent("caspian:closeInventory",true)
addEventHandler("caspian:closeInventory",root,closeInventory)

addEvent("caspian:inventoryReady",true)
addEventHandler("caspian:inventoryReady",root,requestData)

-- Compatibility with existing Lua callers from other resources.
addEvent("caspian:moveItem",true)
addEventHandler("caspian:moveItem",root,function(fromSlot,toSlot)
    sendAction("move",tonumber(fromSlot),tonumber(toSlot))
end)
addEvent("caspian:useItem",true)
addEventHandler("caspian:useItem",root,function(slot) sendAction("use",tonumber(slot)) end)
addEvent("caspian:splitItem",true)
addEventHandler("caspian:splitItem",root,function(slot,target,amount)
    sendAction("split",tonumber(slot),{target=tonumber(target),amount=tonumber(amount)})
end)
addEvent("caspian:giveItem",true)
addEventHandler("caspian:giveItem",root,function(slot,itemId,amount)
    sendAction("give",tonumber(slot),{item=tostring(itemId or ""),amount=tonumber(amount)})
end)
addEvent("caspian:dropItem",true)
addEventHandler("caspian:dropItem",root,function(slot,itemId,amount)
    sendAction("drop",tonumber(slot),tonumber(amount))
end)
addEvent("caspian:inventory:result",true)
addEventHandler("caspian:inventory:result",root,function(ok,message)
    if message and tostring(message) ~= "" then
        outputChatBox("#DCC17A[Caspian Inventory] #FFFFFF" .. tostring(message), 255,255,255, true)
    end
    if ok == true then requestData() end
end)

addEventHandler("onClientClick",root,function(buttonName,state,absoluteX,absoluteY)
    if not opened or buttonName~="left" then return end
    if state=="down" then
        pressedSlot=slotAt(absoluteX,absoluteY)
        dragTarget=false
        dragMoved=false
        dragStartX,dragStartY=absoluteX,absoluteY
    elseif state=="up" then
        local sourceSlot=pressedSlot
        local targetSlot=slotAt(absoluteX,absoluteY)
        if sourceSlot and itemBySlot[sourceSlot] then
            if targetSlot and targetSlot~=sourceSlot then
                sendAction("move",sourceSlot,targetSlot)
            elseif targetSlot==sourceSlot then
                selectedSlot=sourceSlot
            end
        elseif targetSlot then
            selectedSlot=targetSlot
        end
        pressedSlot=false
        dragTarget=false
        dragMoved=false
        clickX,clickY=absoluteX,absoluteY
        clickPending=true
    end
end)

addEventHandler("onClientKey",root,function(key,press)
    if not opened or not press then return end
    if key=="escape" then
        if modal then
            modal=false
            if isElement(modalEdit) then guiSetVisible(modalEdit,false) end
        else
            closeInventory()
        end
        cancelEvent()
    elseif key=="mouse_wheel_up" or key=="mouse_wheel_down" then
        -- The 35-slot view is fixed; wheel is intentionally consumed to prevent
        -- the game camera from reacting while the cursor is over the inventory.
        cancelEvent()
    end
end)

addEventHandler("onClientGUIFocus",root,function()
    if source==searchEdit or source==modalEdit then textInputFocused=true end
end)
addEventHandler("onClientGUIBlur",root,function()
    if source==searchEdit or source==modalEdit then textInputFocused=false end
end)

bindKey("e","down",function()
    if textInputFocused or isMTAWindowActive() or isChatBoxInputActive() or isConsoleActive() then return end
    if opened then closeInventory() else openInventory() end
end)

addEventHandler("onClientResourceStart",resourceRoot,function()
    loadTextures()
end)

addEventHandler("onClientResourceStop",resourceRoot,function()
    if opened then
        opened=false
        removeEventHandler("onClientRender",root,renderInventory)
        showCursor(false)
        guiSetInputMode("allow_binds")
    end
    if isElement(searchEdit) then destroyElement(searchEdit) end
    if isElement(modalEdit) then destroyElement(modalEdit) end
    destroyTextures()
end)
