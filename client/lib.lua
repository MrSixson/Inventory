--[[
Caspian UI - shared drawing kit for the HUD and the F-key panels.
Everything here is drawn with dx primitives so the interface stays identical
on every resolution and does not depend on any imported GUI framework.
]]

CaspianUI = CaspianUI or {}

local UI = CaspianUI

UI.version = "1.0.0"
UI.panels = {}
UI.panelOrder = {}
UI.openId = false
UI.state = {}
UI.toasts = {}
UI.wheel = 0
UI.clickConsumed = true
UI.editActive = false
UI.editUsed = false
UI.scriptLoadedAt = getTickCount()

UI.settings = {
    hud = true,
    hudScale = 1.0,
    hints = true,
    notify = true,
    panelScale = 1.0,
}

local theme = {
    bg = tocolor(9, 13, 25, 246),
    bgDeep = tocolor(5, 8, 17, 250),
    surface = tocolor(17, 24, 39, 255),
    surfaceAlt = tocolor(24, 34, 54, 255),
    surfaceHover = tocolor(33, 46, 70, 255),
    line = tocolor(54, 71, 101, 200),
    lineSoft = tocolor(54, 71, 101, 90),
    gold = tocolor(226, 180, 88, 255),
    goldDim = tocolor(226, 180, 88, 55),
    goldDeep = tocolor(92, 71, 33, 255),
    text = tocolor(237, 242, 251, 255),
    muted = tocolor(157, 170, 193, 255),
    dim = tocolor(104, 118, 143, 255),
    green = tocolor(83, 205, 149, 255),
    red = tocolor(238, 105, 115, 255),
    blue = tocolor(88, 155, 246, 255),
    purple = tocolor(180, 132, 233, 255),
    amber = tocolor(241, 186, 88, 255),
    shadow = tocolor(0, 0, 0, 150),
    white = tocolor(255, 255, 255, 255),
}
UI.theme = theme

local faDigits = {
    ["0"] = "۰", ["1"] = "۱", ["2"] = "۲", ["3"] = "۳", ["4"] = "۴",
    ["5"] = "۵", ["6"] = "۶", ["7"] = "۷", ["8"] = "۸", ["9"] = "۹",
}

function UI.fa(value)
    return (tostring(value):gsub("[0-9]", function(digit) return faDigits[digit] end))
end

function UI.money(amount)
    local value = math.floor(tonumber(amount) or 0)
    local text = tostring(math.abs(value))
    local grouped = text:reverse():gsub("(%d%d%d)", "%1,"):gsub(",$", ""):reverse()
    if value < 0 then
        grouped = "-" .. grouped
    end
    return UI.fa(grouped) .. " $"
end

function UI.refresh()
    UI.sw, UI.sh = guiGetScreenSize()
    local panelScale = tonumber(UI.settings.panelScale) or 1
    UI.scale = math.min(UI.sw / 1920, UI.sh / 1080) * panelScale
    UI.hudScale = math.min(UI.sw / 1920, UI.sh / 1080) * (tonumber(UI.settings.hudScale) or 1)
    local mx, my = getCursorPosition()
    if mx and my then
        UI.mouseX, UI.mouseY = mx * UI.sw, my * UI.sh
    else
        UI.mouseX, UI.mouseY = nil, nil
    end
end

function UI.px(value)
    return value * (UI.scale or 1)
end

function UI.hpx(value)
    return value * (UI.hudScale or 1)
end

function UI.rect(x, y, width, height, color, post)
    dxDrawRectangle(x, y, width, height, color, post or false)
end

function UI.roundRect(x, y, width, height, radius, color, post)
    post = post or false
    radius = math.min(radius or 0, width / 2, height / 2)
    if radius <= 0.5 then
        dxDrawRectangle(x, y, width, height, color, post)
        return
    end
    dxDrawRectangle(x + radius, y, width - radius * 2, height, color, post)
    dxDrawRectangle(x, y + radius, radius, height - radius * 2, color, post)
    dxDrawRectangle(x + width - radius, y + radius, radius, height - radius * 2, color, post)
    dxDrawCircle(x + radius, y + radius, radius, 180, 270, color, color, 14, 1, post)
    dxDrawCircle(x + width - radius, y + radius, radius, 270, 360, color, color, 14, 1, post)
    dxDrawCircle(x + width - radius, y + height - radius, radius, 0, 90, color, color, 14, 1, post)
    dxDrawCircle(x + radius, y + height - radius, radius, 90, 180, color, color, 14, 1, post)
end

function UI.outline(x, y, width, height, color, thickness, post)
    thickness = math.max(1, thickness or 1)
    dxDrawRectangle(x, y, width, thickness, color, post or false)
    dxDrawRectangle(x, y + height - thickness, width, thickness, color, post or false)
    dxDrawRectangle(x, y, thickness, height, color, post or false)
    dxDrawRectangle(x + width - thickness, y, thickness, height, color, post or false)
end

function UI.gradient(x, y, width, height, fromColor, toColor, vertical, post)
    local steps = 24
    for index = 0, steps - 1 do
        local ratio = index / (steps - 1)
        local color = tocolor(
            fromColor[1] + (toColor[1] - fromColor[1]) * ratio,
            fromColor[2] + (toColor[2] - fromColor[2]) * ratio,
            fromColor[3] + (toColor[3] - fromColor[3]) * ratio,
            fromColor[4] + (toColor[4] - fromColor[4]) * ratio
        )
        if vertical then
            dxDrawRectangle(x, y + height * (index / steps), width, height / steps + 1, color, post or false)
        else
            dxDrawRectangle(x + width * (index / steps), y, width / steps + 1, height, color, post or false)
        end
    end
end

function UI.text(value, x, y, width, height, color, scale, font, alignX, alignY, clip, post)
    if value == nil then
        return
    end
    dxDrawText(
        tostring(value), x, y, x + width, y + height,
        color or theme.text, scale or 1, font or "default-bold",
        alignX or "right", alignY or "center",
        clip or false, false, post or false, false, true
    )
end

function UI.textW(value, scale, font)
    return dxGetTextWidth(tostring(value or ""), scale or 1, font or "default-bold")
end

function UI.hover(x, y, width, height)
    local mx, my = UI.mouseX, UI.mouseY
    return mx ~= nil and my ~= nil
        and mx >= x and mx <= x + width and my >= y and my <= y + height
end

-- A click is consumed by the first element under the cursor so overlapping
-- panels never react twice to the same mouse release.
function UI.click(x, y, width, height)
    if not UI.clickPending then
        return false
    end
    local inside = UI.clickX >= x and UI.clickX <= x + width
        and UI.clickY >= y and UI.clickY <= y + height
    if inside and not UI.clickConsumed then
        UI.clickConsumed = true
        return true
    end
    return false
end

function UI.button(label, x, y, width, height, options)
    options = options or {}
    local hovered = UI.hover(x, y, width, height)
    local fill = options.color or theme.surfaceAlt
    if options.primary then
        fill = hovered and tocolor(120, 96, 46, 255) or theme.goldDeep
    elseif hovered then
        fill = theme.surfaceHover
    end
    if options.disabled then
        fill = tocolor(20, 26, 40, 190)
    end
    UI.roundRect(x, y, width, height, UI.px(7), fill, true)
    UI.outline(x, y, width, height,
        options.primary and (hovered and theme.gold or tocolor(226, 180, 88, 150))
            or (hovered and theme.gold or theme.line), 1, true)
    local textColor = options.textColor or (options.disabled and theme.dim or theme.text)
    if options.primary then
        textColor = options.disabled and theme.dim or (hovered and theme.white or theme.gold)
    end
    UI.text(label, x + UI.px(6), y, width - UI.px(12), height, textColor,
        (options.textScale or 0.82) * (UI.scale or 1), options.font or "default-bold", "center", "center", true, true)
    if options.iconText then
        UI.text(options.iconText, x + UI.px(8), y, UI.px(22), height, theme.gold,
            (options.textScale or 0.8) * (UI.scale or 1), "default-bold", "center", "center", true, true)
    end
    local clicked = UI.click(x, y, width, height)
    return clicked, hovered
end

-- Returns true when this button was released on in the current frame.
function UI.pressed(label, x, y, width, height, options)
    local clicked, hovered = UI.button(label, x, y, width, height, options)
    return clicked, hovered
end

function UI.badge(text, x, y, color, textScale)
    local padding = UI.px(7)
    local scale = textScale or 0.66
    local width = UI.textW(text, UI.px(1) * scale) + padding * 2
    local height = UI.px(17)
    UI.roundRect(x, y, width, height, UI.px(4), tocolor(color[1], color[2], color[3], 55), true)
    UI.text(text, x, y, width, height, tocolor(color[1], color[2], color[3], 255),
        scale, "default-bold", "center", "center", true, true)
    return width
end

function UI.progress(x, y, width, height, ratio, color, background)
    ratio = math.max(0, math.min(1, ratio or 0))
    UI.roundRect(x, y, width, height, height / 2, background or tocolor(0, 0, 0, 110), true)
    if ratio > 0 then
        UI.roundRect(x, y, math.max(height, width * ratio), height, height / 2, color, true)
    end
end

function UI.notify(message, kind, icon)
    if not UI.settings.notify then
        return
    end
    table.insert(UI.toasts, 1, {
        text = tostring(message or ""),
        kind = kind or "info",
        icon = icon,
        added = getTickCount(),
    })
    if #UI.toasts > 4 then
        table.remove(UI.toasts)
    end
end

local toastColors = {
    info = { 88, 155, 246 },
    ok = { 83, 205, 149 },
    warn = { 241, 186, 88 },
    error = { 238, 105, 115 },
}

function UI.drawToasts()
    if not UI.settings.notify or #UI.toasts == 0 then
        return
    end
    local now = getTickCount()
    local centerX = UI.sw / 2
    local offsetY = UI.hpx(26)
    for index = #UI.toasts, 1, -1 do
        local toast = UI.toasts[index]
        local age = now - toast.added
        if age > 4200 then
            table.remove(UI.toasts, index)
        end
    end
    for index, toast in ipairs(UI.toasts) do
        local age = now - toast.added
        local alpha = math.min(1, age / 160) * (1 - math.max(0, age - 3600) / 600)
        alpha = math.max(0, math.min(1, alpha))
        local color = toastColors[toast.kind] or toastColors.info
        local scale = 0.82 * (UI.hudScale or 1)
        local textWidth = UI.textW(toast.text, scale) + UI.hpx(58)
        local width = math.min(UI.hpx(620), math.max(UI.hpx(220), textWidth))
        local height = UI.hpx(38)
        local x = centerX - width / 2
        local y = offsetY + (index - 1) * (height + UI.hpx(8)) - (1 - alpha) * UI.hpx(10)
        UI.roundRect(x, y, width, height, UI.hpx(7), tocolor(12, 17, 30, 235 * alpha), false)
        UI.roundRect(x, y, UI.hpx(4), height, UI.hpx(2), tocolor(color[1], color[2], color[3], 255 * alpha), false)
        UI.text(toast.text, x + UI.hpx(16), y, width - UI.hpx(28), height,
            tocolor(236, 241, 250, 255 * alpha), scale, "default-bold", "right", "center", true, false)
    end
end

function UI.card(x, y, width, height, title, accent, subtitle)
    UI.roundRect(x, y, width, height, UI.px(9), tocolor(15, 21, 35, 240), true)
    UI.outline(x, y, width, height, theme.line, 1, true)
    if title then
        UI.roundRect(x, y, UI.px(3), UI.px(30), UI.px(1.5), accent or theme.gold, true)
        UI.text(title, x + UI.px(14), y + UI.px(7), width - UI.px(28), UI.px(20),
            theme.text, 0.9 * (UI.scale or 1), "default-bold", "right", "center", true, true)
        if subtitle then
            UI.text(subtitle, x + UI.px(14), y + UI.px(24), width - UI.px(28), UI.px(16),
                theme.dim, 0.66 * (UI.scale or 1), "default", "right", "center", true, true)
        end
        UI.rect(x + UI.px(14), y + UI.px(42), width - UI.px(28), 1, theme.lineSoft, true)
    end
    return {
        x = x + UI.px(14),
        y = y + UI.px(title and 50 or 12),
        w = width - UI.px(28),
        h = height - UI.px(title and 60 or 20),
    }
end

function UI.labelValue(label, value, x, y, width, valueColor, height)
    local rowHeight = height or UI.px(22)
    UI.text(label, x, y, width * 0.52, rowHeight, theme.dim,
        0.7 * (UI.scale or 1), "default", "right", "center", true, true)
    UI.text(value, x + width * 0.46, y, width * 0.54, rowHeight, valueColor or theme.text,
        0.76 * (UI.scale or 1), "default-bold", "left", "center", true, true)
end

function UI.toggle(x, y, width, height, state)
    local hovered = UI.hover(x, y, width, height)
    local trackColor = state and tocolor(70, 132, 104, 235) or tocolor(38, 48, 68, 235)
    UI.roundRect(x, y, width, height, height / 2, trackColor, true)
    if hovered then
        UI.outline(x, y, width, height, theme.gold, 1, true)
    end
    local knob = height - UI.px(6)
    local knobX = state and (x + width - knob - UI.px(3)) or (x + UI.px(3))
    UI.roundRect(knobX, y + UI.px(3), knob, knob, knob / 2, state and theme.green or theme.muted, true)
    local clicked = UI.click(x, y, width, height)
    return clicked, hovered
end

function UI.setPanel(id, definition)
    definition.id = id
    UI.panels[id] = definition
    UI.panelOrder[#UI.panelOrder + 1] = definition
end

function UI.isAuthed()
    return getElementData(localPlayer, "caspian:authenticated") == true
end

function UI.tierName(tier)
    local names = { "بازیکن", "مدریتور", "سوپر مدریتور", "ادمین", "فاندر" }
    return names[tonumber(tier) + 1] or names[1]
end

function UI.tier()
    return tonumber(UI.state.tier) or 0
end

function UI.open(id)
    local panel = UI.panels[id]
    if not panel then
        return
    end
    if not UI.isAuthed() then
        UI.notify("ابتدا وارد حساب خود شوید.", "warn")
        return
    end
    if panel.canOpen and panel.canOpen() == false then
        UI.notify(panel.deniedMessage or "شما به این بخش دسترسی ندارید.", "error")
        return
    end
    if UI.openId and UI.openId ~= id then
        UI.closeSilently()
    end
    UI.openId = id
    UI.wheel = 0
    UI.editActive = false
    UI.drag = nil
    if panel.onOpen then
        panel.onOpen()
    end
    if panel.needsData ~= false then
        triggerServerEvent("caspian:ui:request", resourceRoot, id)
    end
    showCursor(true)
    guiSetInputMode("no_binds_when_editing")
end

function UI.closeSilently()
    if isElement(UI.editElement) then
        guiSetVisible(UI.editElement, false)
    end
    UI.editActive = false
    UI.openId = false
    UI.drag = nil
end

function UI.close()
    UI.closeSilently()
    showCursor(false)
    guiSetInputMode("allow_binds")
end

function UI.toggle(id)
    if UI.openId == id then
        UI.close()
    else
        UI.open(id)
    end
end

function UI.applySettings(settings)
    if type(settings) ~= "table" then
        return
    end
    for key, value in pairs(settings) do
        if UI.settings[key] ~= nil then
            UI.settings[key] = value
        end
    end
    UI.refresh()
end

-- Single invisible gui edit reused by every search / reason field.
function UI.editField(x, y, width, height, value, placeholder, maxLength)
    if not isElement(UI.editElement) then
        UI.editElement = guiCreateEdit(0, 0, 10, 10, "", false)
        guiSetAlpha(UI.editElement, 0)
        guiEditSetMaxLength(UI.editElement, 64)
    end
    UI.editUsed = true
    UI.editRectX, UI.editRectY, UI.editRectW, UI.editRectH = x, y, width, height
    guiSetPosition(UI.editElement, x + UI.px(12), y + UI.px(8), false)
    guiSetSize(UI.editElement, math.max(20, width - UI.px(24)), math.max(18, height - UI.px(14)), false)
    guiSetVisible(UI.editElement, true)
    guiEditSetMaxLength(UI.editElement, maxLength or 64)
    if value ~= nil and guiGetText(UI.editElement) ~= value and not UI.editActive then
        guiSetText(UI.editElement, value)
    end
    UI.roundRect(x, y, width, height, UI.px(6), tocolor(8, 12, 22, 230), true)
    UI.outline(x, y, width, height, UI.editActive and theme.gold or theme.line, 1, true)
    local text = guiGetText(UI.editElement)
    if text == "" then
        UI.text(placeholder or "", x + UI.px(12), y, width - UI.px(24), height, theme.dim,
            0.8 * (UI.scale or 1), "default", "right", "center", true, true)
    else
        UI.text(text, x + UI.px(12), y, width - UI.px(24), height, theme.text,
            0.8 * (UI.scale or 1), "default-bold", "right", "center", true, true)
    end
    UI.click(x, y, width, height)
    return text
end

function UI.releaseFields()
    if not UI.editUsed then
        if isElement(UI.editElement) then
            guiSetVisible(UI.editElement, false)
            UI.editActive = false
        end
    end
    UI.editUsed = false
end

addEventHandler("onClientGUIFocus", root, function()
    if isElement(UI.editElement) and source == UI.editElement then
        UI.editActive = true
    end
end)

addEventHandler("onClientGUIBlur", root, function()
    if isElement(UI.editElement) and source == UI.editElement then
        UI.editActive = false
    end
end)

addEventHandler("onClientKey", root, function(key, pressed)
    if key and (key == "mouse_wheel_up" or key == "mouse_wheel_down") then
        if UI.openId then
            cancelEvent()
            local direction = key == "mouse_wheel_up" and -1 or 1
            local panel = UI.panels[UI.openId]
            if panel and panel.onWheel then
                panel.onWheel(direction)
            else
                UI.wheel = UI.wheel + direction
            end
        end
        return
    end
    if not pressed or not UI.openId or UI.editActive then
        return
    end
    if key == "escape" then
        cancelEvent()
        UI.close()
    end
end)

addEventHandler("onClientClick", root, function(button, state, absoluteX, absoluteY)
    if button ~= "left" then
        return
    end
    if state == "down" then
        UI.dragFrom = { x = absoluteX, y = absoluteY }
        UI.mouseDown = true
        local panel = UI.panels[UI.openId]
        if panel and panel.onMouseDown then
            panel.onMouseDown(absoluteX, absoluteY)
        end
        return
    end
    UI.mouseDown = false
    UI.clickPending = true
    UI.clickConsumed = false
    UI.clickX, UI.clickY = absoluteX, absoluteY
    UI.clickFrame = getTickCount()
    local panel = UI.panels[UI.openId]
    if panel and panel.onMouseUp then
        panel.onMouseUp(absoluteX, absoluteY)
    end
end)

addEvent("caspian:notify", true)
addEventHandler("caspian:notify", root, function(message, kind)
    UI.notify(message, kind or "info")
end)

addEvent("caspian:ui:data", true)
addEventHandler("caspian:ui:data", root, function(id, payload)
    UI.state[id] = payload
    local panel = UI.panels[id]
    if panel and panel.onData then
        panel.onData(payload)
    end
end)

addEvent("caspian:ui:sync", true)
addEventHandler("caspian:ui:sync", root, function(payload)
    if type(payload) == "table" then
        for key, value in pairs(payload) do
            UI.state[key] = value
        end
    end
end)

addEvent("caspian:ui:settings", true)
addEventHandler("caspian:ui:settings", root, function(payload)
    UI.applySettings(payload)
end)

addEventHandler("onClientResourceStart", resourceRoot, function()
    UI.refresh()
    triggerServerEvent("caspian:ui:ready", resourceRoot)
end)

addEventHandler("onClientElementDataChange", localPlayer, function(key)
    if key == "caspian:authenticated" and not UI.isAuthed() and UI.openId then
        UI.close()
    end
end)

-- Staff invisibility is synced through element data so every client hides the
-- same player instead of relying on a non-networked alpha change.
local function applyInvisibility(element)
    if not isElement(element) or getElementType(element) ~= "player" then
        return
    end
    local hidden = getElementData(element, "caspian.ui.invisible") == true
    setElementAlpha(element, hidden and 0 or 255)
end

addEventHandler("onClientElementDataChange", root, function(key)
    if key == "caspian.ui.invisible" then
        applyInvisibility(source)
    end
end)

setTimer(function()
    for _, player in ipairs(getElementsByType("player")) do
        applyInvisibility(player)
    end
end, 4000, 0)

-- The richer organisation panel still lives in caspian_factions, so the UI
-- hands over to its client export instead of duplicating that screen.
function UI.openFactionOps()
    local resource = getResourceFromName("caspian_factions")
    if not resource or getResourceState(resource) ~= "running" then
        UI.notify("سیستم سازمان‌ها در دسترس نیست.", "error")
        return
    end
    UI.close()
    local ok = pcall(function()
        exports.caspian_factions:toggleFactionOpsPanel()
    end)
    if not ok then
        UI.notify("باز کردن پنل عملیات ممکن نشد.", "error")
    end
end
