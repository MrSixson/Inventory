--[[
Caspian UI - panel shell. One window hosts the remaining panels (admin,
inventory), with a right hand navigation rail, a shared header and a footer.
]]

local UI = CaspianUI
local theme = UI.theme

local WINDOW_WIDTH, WINDOW_HEIGHT = 1180, 684

local lastRefresh = 0

local function panelById(id)
    return UI.panels[id]
end

local function drawChrome(x, y, width, height, panel)
    -- Window body
    UI.roundRect(x, y, width, height, UI.px(12), theme.bg, true)
    UI.outline(x, y, width, height, theme.line, 1, true)
    UI.roundRect(x, y, UI.px(4), height, UI.px(2), theme.gold, true)

    -- Header
    local headerHeight = UI.px(66)
    UI.roundRect(x, y, width, headerHeight, UI.px(12), tocolor(14, 20, 33, 250), true)
    UI.rect(x + UI.px(4), y + headerHeight - 1, width - UI.px(4), 1, theme.lineSoft, true)

    UI.text("C A S P I A N", x + width - UI.px(238), y + UI.px(12), UI.px(210), UI.px(16),
        theme.gold, 0.68 * (UI.scale or 1), "default-bold", "right", "center", true, true)
    UI.text(panel.title or "پنل", x + width - UI.px(238), y + UI.px(28), UI.px(210), UI.px(24),
        theme.text, 1.15 * (UI.scale or 1), "default-bold", "right", "center", true, true)
    if panel.subtitle then
        UI.text(panel.subtitle, x + UI.px(220), y + UI.px(40), width - UI.px(470), UI.px(16),
            theme.muted, 0.7 * (UI.scale or 1), "default", "right", "center", true, true)
    end

    -- Close button
    local closeSize = UI.px(34)
    local closeX = x + UI.px(18)
    local closeY = y + UI.px(16)
    local closeHovered = UI.hover(closeX, closeY, closeSize, closeSize)
    UI.roundRect(closeX, closeY, closeSize, closeSize, UI.px(6),
        closeHovered and tocolor(120, 42, 52, 240) or tocolor(24, 32, 48, 220), true)
    UI.text("×", closeX, closeY + UI.px(1), closeSize, closeSize,
        closeHovered and theme.white or theme.muted, 1.15 * (UI.scale or 1), "default-bold", "center", "center", true, true)
    if UI.click(closeX, closeY, closeSize, closeSize) then
        UI.close()
        return nil
    end

    -- Navigation rail (right side, RTL)
    local railWidth = UI.px(160)
    local railX = x + width - railWidth - UI.px(6)
    local railY = y + headerHeight + UI.px(12)
    local railHeight = height - headerHeight - UI.px(24)
    UI.roundRect(railX, railY, railWidth, railHeight, UI.px(9), tocolor(12, 17, 29, 235), true)

    local entryHeight = UI.px(46)
    local cursorY = railY + UI.px(10)
    for _, entry in ipairs(UI.panelOrder) do
        local hidden = type(entry.hidden) == "function" and entry.hidden() or entry.hidden
        if not hidden then
            local active = UI.openId == entry.id
            local hovered = UI.hover(railX + UI.px(6), cursorY, railWidth - UI.px(12), entryHeight - UI.px(4))
            if active or hovered then
                local fill = active and tocolor(46, 34, 17, 245) or theme.surfaceHover
                UI.roundRect(railX + UI.px(6), cursorY, railWidth - UI.px(12), entryHeight - UI.px(4), UI.px(6), fill, true)
            end
            if active then
                UI.roundRect(railX + railWidth - UI.px(9), cursorY + UI.px(6), UI.px(3),
                    entryHeight - UI.px(16), UI.px(1.5), theme.gold, true)
            end
            UI.text(entry.key or "", railX + UI.px(64), cursorY + UI.px(2), UI.px(34), UI.px(16),
                active and theme.gold or theme.dim, 0.6 * (UI.scale or 1), "default-bold", "center", "center", true, true)
            UI.text(entry.navTitle or entry.title, railX + UI.px(10), cursorY + UI.px(12),
                railWidth - UI.px(74), entryHeight - UI.px(18),
                active and theme.text or (hovered and theme.text or theme.muted),
                0.78 * (UI.scale or 1), "default-bold", "right", "center", true, true)
            if UI.click(railX + UI.px(6), cursorY, railWidth - UI.px(12), entryHeight - UI.px(4)) then
                if UI.openId ~= entry.id then
                    UI.open(entry.id)
                end
            end
            cursorY = cursorY + entryHeight
        end
    end

    -- Footer
    UI.rect(x + UI.px(4), y + height - UI.px(34), width - UI.px(8), 1, theme.lineSoft, true)
    UI.text(panel.footer or "کلید Escape بستن پنجره  •  چرخ ماوس برای پیمایش",
        x + UI.px(200), y + height - UI.px(30), width - UI.px(380), UI.px(24),
        theme.dim, 0.68 * (UI.scale or 1), "default", "right", "center", true, true)
    if panel.footerLeft then
        UI.text(panel.footerLeft, x + UI.px(30), y + height - UI.px(30), UI.px(220), UI.px(24),
            theme.dim, 0.68 * (UI.scale or 1), "default", "left", "center", true, true)
    end

    return {
        x = x + UI.px(22),
        y = y + headerHeight + UI.px(14),
        w = width - railWidth - UI.px(50),
        h = height - headerHeight - UI.px(56),
    }
end

local function drawEmptyState(rect, message)
    UI.text(message or "اطلاعاتی برای نمایش نیست.", rect.x, rect.y, rect.w, rect.h,
        theme.dim, 0.9 * (UI.scale or 1), "default", "center", "center", true, true)
end

addEventHandler("onClientRender", root, function()
    if UI.sw ~= guiGetScreenSize() then
        UI.refresh()
    end
    UI.drawToasts()

    if not UI.openId then
        UI.releaseFields()
        UI.clickPending = false
        return
    end
    if not UI.isAuthed() then
        UI.close()
        return
    end

    local panel = panelById(UI.openId)
    if not panel then
        UI.close()
        return
    end
    if panel.canOpen and panel.canOpen() == false then
        UI.close()
        return
    end

    local now = getTickCount()
    if panel.refreshEvery and now - lastRefresh > panel.refreshEvery then
        lastRefresh = now
        triggerServerEvent("caspian:ui:request", resourceRoot, UI.openId)
    end

    local width, height = UI.px(WINDOW_WIDTH), UI.px(WINDOW_HEIGHT)
    local x = UI.sw / 2 - width / 2
    local y = UI.sh / 2 - height / 2 + UI.px(6)

    -- Dim the world behind the window.
    UI.rect(0, 0, UI.sw, UI.sh, tocolor(3, 5, 12, 120), false)

    -- Panels that support drag and drop use this to test "outside the window".
    UI.frameRect = { x = x, y = y, w = width, h = height }

    local content = drawChrome(x, y, width, height, panel)
    if content then
        local ok, err = pcall(function()
            panel.render(content)
        end)
        if not ok then
            UI.text("خطای نمایش پنل: " .. tostring(err), content.x, content.y, content.w, content.h,
                theme.red, 0.8 * (UI.scale or 1), "default", "center", "center", true, true)
            outputDebugString("[Caspian UI] panel '" .. tostring(UI.openId) .. "' render error: " .. tostring(err), 2)
        end
        if panel.renderFooter then
            panel.renderFooter(content)
        end
    end

    UI.releaseFields()
    -- Clicking the dark backdrop closes the window.
    if UI.clickPending and not UI.clickConsumed
        and not UI.hover(x, y, width, height) then
        UI.close()
    end
    UI.clickPending = false
end)

-- F1 is the player's own profile; every signed-in player may open it.
addEventHandler("onClientKey", root, function(key, pressed)
    if not pressed or key ~= "f1" then
        return
    end
    if UI.editActive then
        return
    end
    if not UI.isAuthed() then
        return
    end
    cancelEvent()
    UI.toggle("profile")
end)

-- F2 is the player support center. Staff reach the same panel in manager mode
-- through /adminticket, so the key never needs a permission check of its own.
addEventHandler("onClientKey", root, function(key, pressed)
    if not pressed or key ~= "f2" then
        return
    end
    if UI.editActive or not UI.isAuthed() then
        return
    end
    cancelEvent()
    UI.ticketAdminMode = false
    UI.toggle("ticket")
end)

addEvent("caspian:ui:openAdmin", true)
addEventHandler("caspian:ui:openAdmin", root, function()
    UI.open("admin")
end)

addEvent("caspian:ui:openAdminTickets", true)
addEventHandler("caspian:ui:openAdminTickets", root, function()
    UI.ticketAdminMode = true
    UI.open("ticket")
end)

addEvent("caspian:ui:openAdminDonations", true)
addEventHandler("caspian:ui:openAdminDonations", root, function()
    UI.donationAdminMode = true
    UI.open("donation")
end)

addEventHandler("onClientResourceStop", resourceRoot, function()
    if UI.openId then
        showCursor(false)
        guiSetInputMode("allow_binds")
    end
end)
