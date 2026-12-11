-- CritBurst settings page: Options > AddOns > CritBurst
-- Live preview on top, settings in tabs below.

local ADDON, ns = ...
local random = math.random
local C_Timer = ns.Timer -- (callbacks guarded: errors end up in /cb report)
local L = ns.L

local category, panel
local widgets = {}
local tabs, tabButtons = {}, {}

------------------------------------------------------------------------
-- Small widget kit (built by hand so it doesn't depend on templates
-- that change between client versions)
------------------------------------------------------------------------
local function ClickSound(on)
    if SOUNDKIT then
        pcall(PlaySound, on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
end

local function AddTooltip(frame, title, text)
    if not text then return end
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Header(parent, text)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    fs:SetText(text)
    return fs
end

local function Note(parent, text, width)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWidth(width or 280)
    fs:SetText(text)
    fs:SetTextColor(0.75, 0.75, 0.75)
    return fs
end

local function Button(parent, text, w, onClick, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    AddTooltip(b, text, tip)
    return b
end

local function Checkbox(parent, label, tip, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("LEFT", cb, "RIGHT", 6, 1)
    fs:SetText(label)
    cb:SetHitRectInsets(0, -(fs:GetStringWidth() + 10), 0, 0)
    cb:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        set(v)
        ClickSound(v)
    end)
    AddTooltip(cb, label, tip)
    cb.Refresh = function() cb:SetChecked(get() and true or false) end
    widgets[#widgets + 1] = cb
    return cb
end

------------------------------------------------------------------------
-- Dropdown: a box showing the current choice; click it for a list.
-- options: a list of { value, text } or a function returning one.
------------------------------------------------------------------------
local openList -- the dropdown whose list is showing
local listFrame, catcher

local function CloseList()
    if listFrame then listFrame:Hide() end
    if catcher then catcher:Hide() end
    openList = nil
end
ns.CloseDropdown = CloseList

local function BuildListFrame()
    -- click anywhere else to close
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", CloseList)
    catcher:Hide()

    listFrame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    listFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    listFrame:SetFrameLevel(10)
    listFrame:SetClampedToScreen(true)
    listFrame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    listFrame:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    listFrame:SetBackdropBorderColor(0.65, 0.55, 0.35, 1)
    listFrame:EnableMouse(true)
    listFrame.items = {}
    listFrame:Hide()
end

local function ListItem(i)
    local b = listFrame.items[i]
    if b then return b end
    b = CreateFrame("Button", nil, listFrame)
    b:SetHeight(20)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.1, 0.18)
    b.check = b:CreateTexture(nil, "ARTWORK")
    b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.check:SetSize(16, 16)
    b.check:SetPoint("LEFT", 4, 0)
    b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    b.text:SetPoint("LEFT", 24, 0)
    b.text:SetPoint("RIGHT", -6, 0)
    b.text:SetJustifyH("LEFT")
    listFrame.items[i] = b
    return b
end

local function Dropdown(parent, label, tip, options, get, set, boxWidth)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(280, 48)

    local fs = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", 4, 0)
    fs:SetText(label)

    local box = CreateFrame("Button", nil, f, "BackdropTemplate")
    box:SetSize(boxWidth or 210, 24)
    box:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", -2, -5)
    box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    box:SetBackdropColor(0, 0, 0, 0.6)
    box:SetBackdropBorderColor(0.45, 0.4, 0.3, 1)
    local txt = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    txt:SetPoint("LEFT", 8, 0)
    txt:SetPoint("RIGHT", -26, 0)
    txt:SetJustifyH("LEFT")
    local arrow = box:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    arrow:SetSize(22, 22)
    arrow:SetPoint("RIGHT", 0, 0)
    box:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(1, 0.82, 0.1, 1)
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tip, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    box:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.45, 0.4, 0.3, 1)
        GameTooltip:Hide()
    end)

    local function List()
        return type(options) == "function" and options() or options
    end
    local function Current(list)
        local v = get()
        for _, o in ipairs(list) do
            if o.value == v then return o end
        end
        return list[1]
    end
    f.Refresh = function()
        local o = Current(List())
        txt:SetText(o and o.text or "(none)")
        txt:SetTextColor(o and 1 or 0.5, o and 1 or 0.5, o and 1 or 0.5)
    end

    local function Open()
        if openList == f then CloseList() return end
        CloseList()
        GameTooltip:Hide()
        local list = List()
        if #list == 0 then return end
        if not listFrame then BuildListFrame() end
        local cur = Current(list)
        for i, o in ipairs(list) do
            local b = ListItem(i)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 4, -4 - (i - 1) * 20)
            b:SetPoint("RIGHT", listFrame, "RIGHT", -4, 0)
            b.text:SetText(o.text)
            b.check:SetShown(cur and o.value == cur.value)
            b:SetScript("OnClick", function()
                CloseList()
                set(o.value)
                f.Refresh()
                ClickSound(true)
            end)
            b:Show()
        end
        for i = #list + 1, #listFrame.items do listFrame.items[i]:Hide() end
        listFrame:SetSize(box:GetWidth(), #list * 20 + 8)
        listFrame:ClearAllPoints()
        listFrame:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2)
        catcher:Show()
        listFrame:Show()
        openList = f
        ClickSound(true)
    end
    box:SetScript("OnClick", Open)
    f:SetScript("OnHide", function() if openList == f then CloseList() end end)

    widgets[#widgets + 1] = f
    return f
end

local function Slider(parent, label, tip, minV, maxV, step, get, set, fmt)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(280, 46)

    local fs = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", 4, 0)
    fs:SetText(label)

    local s = CreateFrame("Slider", nil, f, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetSize(200, 16)
    s:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -8)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
        tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:EnableMouseWheel(true)

    local val = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    val:SetPoint("LEFT", s, "RIGHT", 10, 0)

    -- snap to the step; the string round trip drops float noise (0.85, not 0.8500000001)
    local function Round(v) return tonumber(string.format("%.4f", math.floor(v / step + 0.5) * step)) end
    s:SetScript("OnValueChanged", function(_, v)
        v = Round(v)
        val:SetText(fmt(v))
        if not f.updating then set(v) end
    end)
    s:SetScript("OnMouseWheel", function(self, d)
        self:SetValue(math.max(minV, math.min(maxV, self:GetValue() + d * step)))
    end)
    AddTooltip(s, label, tip)

    f.Refresh = function()
        f.updating = true
        s:SetValue(get())
        val:SetText(fmt(get()))
        f.updating = false
    end
    widgets[#widgets + 1] = f
    return f
end

-- A color square that opens Blizzard's color picker
local function ColorSwatch(parent, key)
    local label = ns.COLOR_NAMES[key]
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(24, 24)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    b:SetBackdropBorderColor(0.85, 0.85, 0.85, 1)
    local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("LEFT", b, "RIGHT", 8, 0)
    fs:SetText(label)
    b:SetHitRectInsets(0, -(fs:GetStringWidth() + 10), 0, 0)

    b.Refresh = function()
        local c = ns.COLOR[key]
        b:SetBackdropColor(c[1], c[2], c[3], 1)
    end
    b:SetScript("OnClick", function()
        local c = ns.COLOR[key]
        local r0, g0, b0 = c[1], c[2], c[3]
        local function Apply(r, g, bl)
            ns.SetColor(key, r, g, bl)
            b.Refresh()
        end
        local function Changed()
            local r, g, bl = ColorPickerFrame:GetColorRGB()
            Apply(r, g, bl)
        end
        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow({
                r = r0, g = g0, b = b0, hasOpacity = false,
                swatchFunc = Changed,
                cancelFunc = function() Apply(r0, g0, b0) end,
            })
        else
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.func = Changed
            ColorPickerFrame.cancelFunc = function() Apply(r0, g0, b0) end
            ColorPickerFrame:SetColorRGB(r0, g0, b0)
            ColorPickerFrame:Show()
        end
    end)
    AddTooltip(b, label, "Click to pick a color.")
    widgets[#widgets + 1] = b
    return b
end

local function RefreshAll()
    for _, w in ipairs(widgets) do w.Refresh() end
end
ns.RefreshOptions = RefreshAll

------------------------------------------------------------------------
-- Live preview
------------------------------------------------------------------------
local preview, previewLayer, dummyBar

local function PreviewPos()
    local w, h = preview:GetWidth(), preview:GetHeight()
    return { tx = w / 2, ty = 62, ix = w * 0.16, iy = h * 0.62, hx = w * 0.84, hy = 36 }
end

local function HurtDummy(amount)
    local v = dummyBar:GetValue() - amount
    if v <= 0 then v = (amount >= 1) and 0 or 1 end
    dummyBar:SetValue(v)
end

local SCH = { 1, 1, 4, 16, 32, 8, 64 }

local function RandomPreviewEvent()
    local L, p, v = previewLayer, PreviewPos(), random()
    if v < 0.62 then
        -- an auto attack or an ability (for "Auto attacks and abilities in their own colors")
        local white = random() < 0.5
        ns.Emit(L, "out", "hit", random(60, 900), false, white and 1 or SCH[random(#SCH)], nil, p, false, white)
        HurtDummy(0.02)
    elseif v < 0.78 then
        ns.Emit(L, "out", "hit", random(1200, 2400), true, SCH[random(#SCH)], nil, p, false)
        HurtDummy(0.05)
    elseif v < 0.82 then
        ns.Emit(L, "out", "hit", random(4800, 6800), true, 1, nil, p, ns.db.bigHits)
        HurtDummy(0.12)
    elseif v < 0.88 then
        local m = ns.MISS_TEXT
        local list = { m.DODGE, m.PARRY, m.MISS }
        ns.Emit(L, "out", "miss", list[random(3)], false, nil, nil, p, false)
    elseif v < 0.95 then
        ns.Emit(L, "in", "hit", random(80, 400), false, 1, nil, p, false)
    else
        ns.Emit(L, "self", "heal", random(200, 600), false, nil, nil, p, false)
    end
end

local function BuildPreview(parent)
    preview = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    preview:SetPoint("TOPLEFT", 16, -50)
    preview:SetPoint("TOPRIGHT", -16, -50)
    preview:SetHeight(180)
    preview:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    preview:SetBackdropColor(0.06, 0.08, 0.12, 0.95)
    preview:SetBackdropBorderColor(0.65, 0.55, 0.35, 1)
    preview:SetClipsChildren(true)

    local hint = preview:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 10, -8)
    hint:SetText("Live preview - changes apply instantly")

    dummyBar = CreateFrame("StatusBar", nil, preview)
    dummyBar:SetSize(140, 10)
    dummyBar:SetPoint("BOTTOM", preview, "BOTTOM", 0, 28)
    dummyBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    dummyBar:SetStatusBarColor(0.8, 0.15, 0.1)
    dummyBar:SetMinMaxValues(0, 1)
    dummyBar:SetValue(1)
    local bg = dummyBar:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", 1, -1)
    bg:SetColorTexture(0, 0, 0, 0.9)
    local name = dummyBar:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    name:SetPoint("BOTTOM", dummyBar, "TOP", 0, 3)
    name:SetText("Training Dummy")

    local you = preview:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    you:SetPoint("BOTTOMLEFT", 10, 8)
    you:SetText("Incoming damage")
    local heal = preview:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    heal:SetPoint("BOTTOMRIGHT", -10, 8)
    heal:SetText("Your heals")

    previewLayer = ns.NewLayer(preview)
    previewLayer.root:SetFrameLevel(preview:GetFrameLevel() + 5)
    previewLayer.silent = true -- no sounds from the endless preview

    local bCrit = Button(parent, "Crit", 80, function()
        ns.Emit(previewLayer, "out", "hit", random(1400, 2600), true, 1, nil, PreviewPos(), false)
        ns.PlayHitSound(ns.db.critSound, true)
        HurtDummy(0.05)
    end, "Show a critical hit in the preview.")
    bCrit:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 0, -6)

    local bMega = Button(parent, "Mega hit", 90, function()
        ns.Emit(previewLayer, "out", "hit", random(5000, 7000), true, 1, nil, PreviewPos(), ns.db.bigHits)
        ns.PlayHitSound(ns.db.bigHits and ns.db.megaSound or ns.db.critSound, true)
        HurtDummy(0.12)
    end, "Show a mega hit in the preview (a hit far above your recent average).")
    bMega:SetPoint("LEFT", bCrit, "RIGHT", 6, 0)

    local bDemo = Button(parent, "Full demo", 90, function()
        previewLayer:Clear()
        ns.PlayDemo(previewLayer, nil, PreviewPos())
    end, "Play every effect once in the preview.")
    bDemo:SetPoint("LEFT", bMega, "RIGHT", 6, 0)

    local bFin = Button(parent, "Finisher", 86, function()
        ns.PlayFinisher(previewLayer, PreviewPos())
        ns.PlayHitSound(ns.db.finisherSound, true)
        HurtDummy(1)
        C_Timer.After(1.6, function() if dummyBar then dummyBar:SetValue(1) end end)
    end, "Show a killing blow: when your hit kills the mob, its number gets the big finish.")
    bFin:SetPoint("LEFT", bDemo, "RIGHT", 6, 0)

    local bWorld = Button(parent, "Test in world", 120, function()
        if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
        C_Timer.After(0.25, ns.PlayWorldDemo)
    end, "Closes the options and plays the demo on your target (or above your character).")
    bWorld:SetPoint("TOPRIGHT", preview, "BOTTOMRIGHT", 0, -6)
end

------------------------------------------------------------------------
-- Unlock mode: drag the spots where numbers appear
------------------------------------------------------------------------
local MOVERS = {
    { key = "target",   label = "Numbers on your target\n(when it has no nameplate)" },
    { key = "incoming", label = "Damage you take" },
    { key = "heal",     label = "Heals on you" },
}
local movers, moverBar, moverTicker

local function PlaceMover(f)
    local p = ns.db.pos[f.key]
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", p.x, p.y)
end

local function BuildMovers()
    movers = {}
    for _, m in ipairs(MOVERS) do
        local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        f.key = m.key
        f:SetSize(190, 46)
        f:SetFrameStrata("DIALOG")
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        f:SetBackdropColor(1, 0.55, 0.1, 0.25)
        f:SetBackdropBorderColor(1, 0.82, 0.1, 1)
        local fs = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("CENTER")
        fs:SetText(m.label)
        f:SetMovable(true)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local cx, cy = self:GetCenter()
            local ux, uy = UIParent:GetCenter()
            ns.db.pos[self.key] = { x = math.floor(cx - ux + 0.5), y = math.floor(cy - uy + 0.5) }
            PlaceMover(self)
        end)
        f:Hide()
        movers[#movers + 1] = f
    end

    moverBar = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    moverBar:SetSize(420, 70)
    moverBar:SetPoint("TOP", UIParent, "TOP", 0, -120)
    moverBar:SetFrameStrata("DIALOG")
    moverBar:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    moverBar:SetBackdropColor(0.06, 0.08, 0.12, 0.95)
    moverBar:SetBackdropBorderColor(0.65, 0.55, 0.35, 1)
    local t = moverBar:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    t:SetPoint("TOP", 0, -10)
    t:SetText("|cffff8800Crit|r|cffffd200Burst|r: drag the orange boxes where you want the numbers")
    local done = Button(moverBar, "Done", 100, function() ns.LockPositions(true) end, "Save the positions and go back to the settings.")
    done:SetPoint("BOTTOMRIGHT", moverBar, "BOTTOM", -4, 10)
    local reset = Button(moverBar, "Reset positions", 130, function()
        ns.db.pos = ns.Copy(ns.defaults.pos)
        for _, f in ipairs(movers) do PlaceMover(f) end
    end, "Put all three spots back where they started.")
    reset:SetPoint("BOTTOMLEFT", moverBar, "BOTTOM", 4, 10)
    moverBar:Hide()
end

function ns.UnlockPositions()
    if InCombatLockdown() then
        ns.Print("You can move the numbers after combat.")
        return
    end
    if not movers then BuildMovers() end
    ns.main.silent = true
    if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
    for _, f in ipairs(movers) do PlaceMover(f); f:Show() end
    moverBar:Show()
    -- sample numbers on each spot while you move them
    if moverTicker then moverTicker:Cancel() end
    moverTicker = C_Timer.NewTicker(0.8, function()
        local pos = ns.WorldPositions()
        local v = random()
        if v < 0.6 then
            local white = random() < 0.5
            ns.Emit(ns.main, "out", "hit", random(200, 900), false, white and 1 or SCH[random(#SCH)], nil, pos, false, white)
        else
            ns.Emit(ns.main, "out", "hit", random(1200, 2400), true, 1, nil, pos, false)
        end
        ns.Emit(ns.main, "in", "hit", random(80, 400), false, 1, nil, pos, false)
        if random() < 0.5 then ns.Emit(ns.main, "self", "heal", random(200, 600), false, nil, nil, pos, false) end
    end)
end

function ns.LockPositions(reopen)
    if moverTicker then moverTicker:Cancel(); moverTicker = nil end
    ns.main.silent = nil
    if movers then
        for _, f in ipairs(movers) do f:Hide() end
        moverBar:Hide()
    end
    if reopen then ns.OpenSettings("General") end
end

------------------------------------------------------------------------
-- Tabs
------------------------------------------------------------------------
local TAB_NAMES = { "Quick", "General", "Text", "Effects", "Filters", "Colors", "Profiles" }

-- Simple view: only the Quick page. All settings: every tab.
local function UpdateTabButtons()
    local adv = ns.db.advancedUI
    for n, b in pairs(tabButtons) do b:SetShown(adv or n == "Quick") end
    if tabs.Quick and tabs.Quick.UpdateMode then tabs.Quick.UpdateMode() end
end

local function ShowTab(name)
    if name ~= "Quick" and not ns.db.advancedUI then
        ns.db.advancedUI = true -- something asked for a detail tab
        UpdateTabButtons()
    end
    for n, f in pairs(tabs) do f:SetShown(n == name) end
    for n, b in pairs(tabButtons) do
        if n == name then b:LockHighlight() else b:UnlockHighlight() end
    end
    panel.currentTab = name
end
ns.ShowOptionsTab = function(name) if panel and tabs[name] then ShowTab(name) end end

local function BuildTabs(parent, anchor)
    local last
    for _, name in ipairs(TAB_NAMES) do
        local b = Button(parent, name, 82, function() ShowTab(name); ClickSound(true) end)
        if last then b:SetPoint("LEFT", last, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -36) end
        tabButtons[name] = b
        last = b

        local f = CreateFrame("Frame", nil, parent)
        f:SetPoint("TOPLEFT", tabButtons[TAB_NAMES[1]], "BOTTOMLEFT", 0, -12)
        f:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
        f:SetHeight(300)
        f:Hide()
        tabs[name] = f
    end
end

------------------------------------------------------------------------
-- Tab contents
------------------------------------------------------------------------
-- The quick page: a look, a size and five switches. Everything else is
-- behind "All settings".
local function BuildQuick(f, db)
    local function Changed() RefreshAll() end

    local h1 = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h1:SetPoint("TOPLEFT", 2, 0)
    h1:SetText("Look")
    local last = h1
    local tiles = {}
    for _, p in ipairs(ns.PRESETS) do
        local b = Button(f, p.name, 130, function()
            ns.ApplyPreset(p.key)
            ClickSound(true)
            Changed()
        end, p.desc)
        b:SetPoint("TOPLEFT", last, "BOTTOMLEFT", last == h1 and -2 or 0, last == h1 and -8 or -6)
        local d = Note(f, p.desc, 150)
        d:SetPoint("LEFT", b, "RIGHT", 8, 0)
        tiles[p.key] = b
        last = b
    end
    local custom = Note(f, "", 280)
    custom:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 2, -6)
    widgets[#widgets + 1] = { Refresh = function()
        local active = ns.ActivePreset()
        for key, b in pairs(tiles) do
            if key == active then b:LockHighlight() else b:UnlockHighlight() end
        end
        custom:SetText(active and "" or "|cffffd200Your own look|r (changed under All settings)")
    end }

    local sScale = Slider(f, "Size", "Makes everything bigger or smaller at once: all numbers, the bursts and the movement.", 0.5, 3, 0.05,
        function() return db.scale end, function(v) db.scale = v; Changed() end,
        function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end)
    sScale:SetPoint("TOPLEFT", custom, "BOTTOMLEFT", -2, -14)

    -- right column: the switches
    local h2 = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h2:SetPoint("TOPLEFT", f, "TOP", 24, 0)
    h2:SetText("Switches")
    local switches = {
        { "Crit effects", "Star bursts and shake on crits, and the extra big mega hits.",
          function() return db.critBurst or db.critShake or db.bigHits end,
          function(v) db.critBurst, db.critShake, db.bigHits = v, v, v end },
        { "Killing blow finisher", "When your hit kills the mob, its number slams in with a K.O. label and a skull.",
          function() return db.finisher end, function(v) db.finisher = v end },
        { "Sounds", "Sounds on crits, mega hits and killing blows. Pick other sounds under All settings > Effects.",
          function() return ns.SoundsOn() end,
          function(v) ns.SetSounds(v); if v then ns.PlayHitSound(db.critSound, true) end end },
        { "Damage on me and heals", "Damage you take falls down in red, heals on you rise in green.",
          function() return db.incoming or db.heals end, function(v) db.incoming, db.heals = v, v end },
        { "Hide small numbers", "Hides the small stuff: numbers below the limit set under All settings > Filters.",
          function() return db.minAmount > 0 end,
          function(v) db.minAmount = v and (db.hideSmallAt or 200) or 0 end },
    }
    local prev = h2
    for _, e in ipairs(switches) do
        local get, set = e[3], e[4]
        local cb = Checkbox(f, e[1], e[2], get, function(v) set(v); Changed() end)
        cb:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", prev == h2 and -4 or 0, prev == h2 and -6 or -2)
        prev = cb
    end
    local limit = Note(f, "", 240)
    limit:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 32, -1)
    widgets[#widgets + 1] = { Refresh = function()
        limit:SetText(db.minAmount > 0 and ("below " .. db.minAmount) or "")
    end }

    local bMode = Button(f, "All settings", 150, function()
        db.advancedUI = not db.advancedUI
        UpdateTabButtons()
        ClickSound(true)
    end)
    bMode:SetPoint("TOPLEFT", limit, "BOTTOMLEFT", -30, -16)
    local modeNote = Note(f, "", 260)
    modeNote:SetPoint("TOPLEFT", bMode, "BOTTOMLEFT", 2, -4)
    f.UpdateMode = function()
        if db.advancedUI then
            bMode:SetText("Simple view")
            modeNote:SetText("Hides the detail tabs again. Nothing you set there is lost.")
        else
            bMode:SetText("All settings  >")
            modeNote:SetText("Fonts, colors, positions, filters, sounds, group play and profiles.")
        end
    end
end

local function BuildGeneral(f, db)
    local cEnable = Checkbox(f, "Enable CritBurst", "Turn all CritBurst numbers in the world on or off.",
        function() return db.enabled end, function(v) db.enabled = v end)
    cEnable:SetPoint("TOPLEFT", -2, 0)

    local cStyle = Dropdown(f, "Animation style", "How normal (non-crit) hits move.\nFountain: arc with gravity.\nRise: straight up.\nZoom pop: pops in and drifts.",
        ns.STYLES, function() return db.style end, function(v) db.style = v end)
    cStyle:SetPoint("TOPLEFT", cEnable, "BOTTOMLEFT", 2, -8)

    local hint = Note(f, "Font, font sizes and overall size are on the |cffffd200Text|r tab.", 260)
    hint:SetPoint("TOPLEFT", cStyle, "BOTTOMLEFT", 4, -8)

    -- right column
    local cMode = Dropdown(f, "Show numbers on", "Current target: numbers only on the unit you target.\nAll nameplates: numbers on every enemy with a visible nameplate (busier in groups).",
        { { value = "target", text = "Current target" }, { value = "all", text = "All nameplates" } },
        function() return db.mode end, function(v) db.mode = v end)
    cMode:SetPoint("TOPLEFT", f, "TOP", 20, 0)

    local cGroup = Dropdown(f, "In a group",
        "CritBurst only shows YOUR damage on enemies, solo and in groups. WoW Forever doesn't tell addons who dealt a hit, so CritBurst matches every hit against your own actions in the Combat Log (keep the Combat Log chat tab on its 'My actions' filter). In a group this matching is good, not perfect: now and then a hit of someone else's that lands in the same moment as yours can show up.\n\n"
        .. "If the Combat Log lines stop coming, CritBurst shows every hit on your target while you're solo, and none on enemies in a group, until the lines are back.\n\n"
        .. "|cffffd200CritBurst numbers|r (default): your hits with every CritBurst effect.\n"
        .. "|cffffd200Blizzard numbers|r: in a group CritBurst steps aside on enemies and Blizzard's own numbers show (no effects).\n"
        .. "|cffffd200Hide|r: no numbers on enemies while grouped.\n\n"
        .. "Damage you take and heals on you always stay CritBurst. Your heals on others always show as Blizzard's numbers.",
        { { value = "smart", text = "CritBurst numbers" }, { value = "blizzard", text = "Blizzard numbers" },
          { value = "hide", text = "Hide" } },
        function() return db.groupMode end, function(v)
            db.groupMode = v
            ns.AfterChange()
        end)
    cGroup:SetPoint("TOPLEFT", cMode, "BOTTOMLEFT", 0, -4)

    -- is the smart filter working?
    local status = Note(f, "", 270)
    status:SetPoint("TOPLEFT", cGroup, "BOTTOMLEFT", 4, -2)
    f.UpdateStatus = function()
        local st = ns.smartStats
        if ns.linesSeen then
            local ago = st.lastLineAt and math.floor(GetTime() - st.lastLineAt) or 0
            status:SetText("|cff33ff33\226\151\143|r Smart filter active. Your last action " .. ago .. "s ago, "
                .. st.shown .. " hits shown, " .. st.dropped .. " left out.")
        elseif ns.linesDry then
            status:SetText("|cffff9900\226\151\143|r No Combat Log lines. Solo: all hits on your target are shown, "
                .. "in a group: none. Open the Combat Log chat tab once and set it to |cffffd200My actions|r.")
        else
            status:SetText("|cffff9900\226\151\143|r Waiting for the Combat Log. Attack something. "
                .. "If this stays orange in a fight, open the Combat Log chat tab once and set it to |cffffd200My actions|r.")
        end
    end

    local hPos = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hPos:SetPoint("TOPLEFT", cGroup, "BOTTOMLEFT", 4, -38)
    hPos:SetText("Positions")
    local bUnlock = Button(f, "Move numbers", 130, function() ns.UnlockPositions() end,
        "Shows boxes for your incoming damage, your heals and target numbers without a nameplate. Drag them where you want, then click Done.")
    bUnlock:SetPoint("TOPLEFT", hPos, "BOTTOMLEFT", -2, -6)
    local bReset = Button(f, "Reset", 80, function() db.pos = ns.Copy(ns.defaults.pos) end,
        "Put the number positions back where they started.")
    bReset:SetPoint("LEFT", bUnlock, "RIGHT", 6, 0)

    local bReport = Button(f, L["Report a bug"], 130, function() ns.OpenReport() end, L.REPORT_TIP)
    bReport:SetPoint("TOPLEFT", bUnlock, "BOTTOMLEFT", 0, -10)
    f.reportButton = bReport

    local foot = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    foot:SetPoint("TOPLEFT", bReport, "BOTTOMLEFT", 2, -14)
    foot:SetText("Open this page any time with |cffffd200/cb|r")
end

local function BuildText(f, db)
    local fontOpts = {}
    for i, fo in ipairs(ns.FONTS) do fontOpts[i] = { value = fo.key, text = fo.name } end
    local cFont = Dropdown(f, "Font", "Font for the numbers. Cinzel Black, Bangers and Luckiest Guy come with CritBurst. Dodge and miss texts always use the game font, so they read right in every client language.",
        fontOpts, function() return db.font end, function(v) db.font = v end)
    cFont:SetPoint("TOPLEFT", 0, 0)

    local function pt(v) return v .. " pt" end
    local sNormal = Slider(f, "Normal hits", "Font size of your normal hits. Dodge and miss texts are a bit smaller.", 10, 48, 1,
        function() return db.sizeNormal end, function(v) db.sizeNormal = v end, pt)
    sNormal:SetPoint("TOPLEFT", cFont, "BOTTOMLEFT", 0, -6)

    local sCrit = Slider(f, "Crits", "Font size of your crits. Mega hits are a quarter bigger. This is the size after the impact animation.", 10, 60, 1,
        function() return db.sizeCrit end, function(v) db.sizeCrit = v end, pt)
    sCrit:SetPoint("TOPLEFT", sNormal, "BOTTOMLEFT", 0, -6)

    -- right column
    local sHeal = Slider(f, "Healing", "Font size of heals on you.", 10, 48, 1,
        function() return db.sizeHeal end, function(v) db.sizeHeal = v end, pt)
    sHeal:SetPoint("TOPLEFT", f, "TOP", 20, 0)

    local sIn = Slider(f, "Damage you take", "Font size of incoming damage.", 10, 48, 1,
        function() return db.sizeIncoming end, function(v) db.sizeIncoming = v end, pt)
    sIn:SetPoint("TOPLEFT", sHeal, "BOTTOMLEFT", 0, -6)

    local sScale = Slider(f, "Overall size", "Makes everything bigger or smaller at once: all numbers, the crit bursts and the movement.", 0.5, 3, 0.05,
        function() return db.scale end, function(v) db.scale = v end,
        function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end)
    sScale:SetPoint("TOPLEFT", sIn, "BOTTOMLEFT", 0, -6)

    local reset = Button(f, "Reset sizes", 120, function()
        for _, k in ipairs({ "sizeNormal", "sizeCrit", "sizeHeal", "sizeIncoming", "scale" }) do db[k] = ns.defaults[k] end
        RefreshAll()
    end, "Back to the standard font sizes and 100% overall size.")
    reset:SetPoint("TOPLEFT", sCrit, "BOTTOMLEFT", 2, -12)
end

local function BuildEffects(f, db)
    local list = {
        { "Crit burst", "A star explosion behind critical hits.", "critBurst" },
        { "Crit shake", "Critical and mega hits shake when they land.", "critShake" },
        { "Mega hits", "Hits far above your recent average get a bigger orange number and a starburst.", "bigHits" },
        { "Killing blow finisher", "When your hit kills the mob, its number gets the big finish: it slams in, shakes, and gets a K.O. label with a skull.", "finisher" },
        { "Incoming damage", "Damage you take falls down in red.", "incoming" },
        { "Heals on you", "Heals on you rise up in green. (Your heals on others show as Blizzard's own numbers.)", "heals" },
        { "Dodge, parry and miss", "Show avoided attacks in grey, in your client's language.", "misses" },
    }
    local last
    for i, e in ipairs(list) do
        local key = e[3]
        local cb = Checkbox(f, e[1], e[2], function() return db[key] end, function(v) db[key] = v end)
        if last then cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2) else cb:SetPoint("TOPLEFT", -2, 0) end
        last = cb
    end

    -- right column: sounds
    local h = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    h:SetPoint("TOPLEFT", f, "TOP", 24, -2)
    h:SetText("Sounds")
    local cCrit = Dropdown(f, "Sound on crits", "Plays when one of your crits lands. Choosing a sound plays it once so you can hear it.\n\n|cffff9a2eOrange|r: CritBurst's own sounds. The short ones (Punch to 8-bit coin) suit crits, the big ones (Boom to 8-bit fanfare) mega hits.",
        ns.SOUNDS, function() return db.critSound end, function(v) db.critSound = v; ns.PlayHitSound(v, true) end)
    cCrit:SetPoint("TOPLEFT", h, "BOTTOMLEFT", -4, -8)
    local cMega = Dropdown(f, "Sound on mega hits", "Plays when one of your mega hits lands (instead of the crit sound).\n\n|cffff9a2eOrange|r: CritBurst's own sounds.",
        ns.SOUNDS, function() return db.megaSound end, function(v) db.megaSound = v; ns.PlayHitSound(v, true, true) end)
    cMega:SetPoint("TOPLEFT", cCrit, "BOTTOMLEFT", 0, -4)
    local cFin = Dropdown(f, "Sound on killing blows", "Plays when your hit kills the mob (with the killing blow finisher on).\n\n|cffff9a2eOrange|r: CritBurst's own sounds. K.O. impact is made for this.",
        ns.SOUNDS, function() return db.finisherSound end, function(v) db.finisherSound = v; ns.PlayHitSound(v, true) end)
    cFin:SetPoint("TOPLEFT", cMega, "BOTTOMLEFT", 0, -4)
    local n = Note(f, "Crit sounds play at most about eight times a second. New CritBurst sounds need a game restart (not /reload) after updating.", 260)
    n:SetPoint("TOPLEFT", cFin, "BOTTOMLEFT", 4, -6)
end

local function BuildFilters(f, db)
    local cMerge = Checkbox(f, "Add up rapid hits", "Hits on the same target within half a second add up into one number, e.g. 1,240 (x5). Great against damage over time and area spells. Crits and mega hits always show on their own.",
        function() return db.merge end, function(v) db.merge = v end)
    cMerge:SetPoint("TOPLEFT", -2, 0)
    local n1 = Note(f, "1,240 (x5) instead of five small numbers.", 280)
    n1:SetPoint("TOPLEFT", cMerge, "BOTTOMLEFT", 32, -2)

    local cCrits = Checkbox(f, "Only show crits", "Your normal hits are hidden; crits and mega hits still show. Healing, damage you take and dodge texts are not affected.",
        function() return db.critsOnly end, function(v) db.critsOnly = v end)
    cCrits:SetPoint("TOPLEFT", cMerge, "BOTTOMLEFT", 0, -26)
    local n2 = Note(f, "Normal hits are hidden, crits and mega hits stay.", 280)
    n2:SetPoint("TOPLEFT", cCrits, "BOTTOMLEFT", 32, -2)

    local sMin = Slider(f, "Hide small numbers", "Numbers below this are not shown (damage, heals, incoming). Set it to Off to show everything. Amounts the game hides from addons are made invisible by the game itself.",
        0, 500, 5, function() return db.minAmount end, function(v)
            db.minAmount = v
            if v > 0 then db.hideSmallAt = v end -- the quick page's switch uses it
        end,
        function(v) return v == 0 and "Off" or ("below " .. v) end)
    sMin:SetPoint("TOPLEFT", f, "TOP", 20, 0)
    local n3 = Note(f, "Use the mouse wheel on the slider for fine steps.", 260)
    n3:SetPoint("TOPLEFT", sMin, "BOTTOMLEFT", 4, -2)

    -- WoW Forever often hides the amounts from addons: say what that means
    local hidden = Note(f, "", 270)
    hidden:SetPoint("TOPLEFT", n3, "BOTTOMLEFT", 0, -14)
    f.UpdateHidden = function()
        local n = ns.smartStats.hiddenAmounts or 0
        if n == 0 then
            hidden:SetText("")
        else
            hidden:SetText("|cffffd200Note:|r the game is hiding the amounts of your hits from addons right now ("
                .. n .. " so far). CritBurst still shows them, but can't add them up or spot mega hits. "
                .. "Small numbers are hidden by the game itself where it supports that.")
        end
    end
end

local function BuildColors(f, db)
    local cSchool = Checkbox(f, "Color hits by magic school", "Fire orange, frost light blue, nature green, shadow purple, arcane pink, holy yellow. Off: all normal hits use the 'Normal hits' color.",
        function() return db.schoolColors end, function(v) db.schoolColors = v; RefreshAll() end)
    cSchool:SetPoint("TOPLEFT", -2, 0)

    local last = cSchool
    local i = 0
    for _, key in ipairs(ns.COLOR_ORDER) do
        if key ~= "white" and key ~= "ability" then
            i = i + 1
            local sw = ColorSwatch(f, key)
            if i == 1 then
                sw:SetPoint("TOPLEFT", cSchool, "BOTTOMLEFT", 2, -12)
            elseif i == 4 then
                sw:SetPoint("TOPLEFT", f, "TOP", 24, -38)
            else
                sw:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -10)
            end
            last = sw
        end
    end

    -- auto attacks and abilities in their own colors
    local cSplit = Checkbox(f, "Auto attacks and abilities in their own colors",
        "Your auto attacks (white hits) and your abilities (Sinister Strike, Eviscerate, spells...) get the two colors below. "
            .. "Crits and mega hits keep their colors. With 'Color hits by magic school' on, spells and procs of a magic school "
            .. "(fire, nature poisons...) keep their school color; turn it off for one color for every ability.",
        function() return db.splitWhite end, function(v) db.splitWhite = v; RefreshAll() end)
    cSplit:SetPoint("TOPLEFT", f, "TOPLEFT", -2, -146)
    local swWhite = ColorSwatch(f, "white")
    swWhite:SetPoint("TOPLEFT", cSplit, "BOTTOMLEFT", 2, -10)
    local swAbility = ColorSwatch(f, "ability")
    swAbility:SetPoint("TOPLEFT", f, "TOP", 24, -184)
    -- what the two switches do together
    local splitNote = Note(f, "", 540)
    splitNote:SetPoint("TOPLEFT", swWhite, "BOTTOMLEFT", 0, -8)
    splitNote.Refresh = function()
        if not db.splitWhite then
            splitNote:SetText("Off: auto attacks and abilities look the same.")
        elseif db.schoolColors then
            splitNote:SetText("With school colors on: physical abilities get the ability color, "
                .. "spells and poisons keep their school color (poison green, fire orange...).")
        else
            splitNote:SetText("With school colors off: everything that isn't an auto attack gets the ability color, "
                .. "poisons and spells too.")
        end
    end
    widgets[#widgets + 1] = splitNote
    splitNote.Refresh()

    local reset = Button(f, "Reset colors", 120, function()
        ns.ResetColors()
        RefreshAll()
    end, "Back to CritBurst's own colors.")
    reset:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -262)
end

local function BuildProfiles(f, db)
    local h1 = Header(f, "Presets")
    h1:SetPoint("TOPLEFT", 0, 0)
    local last = h1
    for _, p in ipairs(ns.PRESETS) do
        local b = Button(f, p.name, 130, function()
            ns.ApplyPreset(p.key)
            RefreshAll()
            ClickSound(true)
            ns.Print("Preset '" .. p.name .. "' applied.")
        end, p.desc .. "\n\nYour positions, colors and group setting stay as they are.")
        b:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, last == h1 and -8 or -6)
        local d = Note(f, p.desc, 150)
        d:SetPoint("LEFT", b, "RIGHT", 8, 0)
        last = b
    end

    -- right column: your own profiles
    local h2 = Header(f, "Your profiles")
    h2:SetPoint("TOPLEFT", f, "TOP", 24, 0)

    local nameLabel = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    nameLabel:SetPoint("TOPLEFT", h2, "BOTTOMLEFT", 0, -10)
    nameLabel:SetText("Save the current settings as")
    local edit = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    edit:SetSize(160, 22)
    edit:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 6, -4)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(32)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    local selected
    local list -- the cycler, set below
    local function Save()
        local name = (edit:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then
            ns.Print("Type a name for the profile first.")
            return
        end
        local existed = db.profiles[name] ~= nil
        ns.SaveProfile(name)
        selected = name
        edit:SetText("")
        edit:ClearFocus()
        list.Refresh()
        ClickSound(true)
        ns.Print("Profile '" .. name .. "' " .. (existed and "updated." or "saved."))
    end
    edit:SetScript("OnEnterPressed", Save)
    local bSave = Button(f, "Save", 70, Save, "Saves everything you see on these tabs (look, effects, filters, colors, sounds and positions) under this name. Using an existing name updates that profile.")
    bSave:SetPoint("LEFT", edit, "RIGHT", 6, 0)

    list = Dropdown(f, "Saved profiles", "Your saved profiles. Pick one, then Load or Delete it.",
        function()
            local out = {}
            for _, name in ipairs(ns.ProfileNames()) do out[#out + 1] = { value = name, text = name } end
            return out
        end,
        function()
            if selected and db.profiles[selected] then return selected end
            selected = ns.ProfileNames()[1]
            return selected
        end,
        function(v) selected = v end, 200)
    list:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", -10, -12)

    local bLoad = Button(f, "Load", 80, function()
        if selected and ns.LoadProfile(selected) then
            RefreshAll()
            ClickSound(true)
            ns.Print("Profile '" .. selected .. "' loaded.")
        end
    end, "Switch to the selected profile.")
    bLoad:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 2, -2)

    local bDelete = Button(f, "Delete", 80, function()
        if not selected or not db.profiles[selected] then return end
        if f.confirmDelete ~= selected then
            f.confirmDelete = selected
            ns.Print("Click Delete again to remove profile '" .. selected .. "'.")
            C_Timer.After(4, function() f.confirmDelete = nil end)
            return
        end
        ns.DeleteProfile(selected)
        ns.Print("Profile '" .. selected .. "' deleted.")
        selected, f.confirmDelete = nil, nil
        list.Refresh()
    end, "Remove the selected profile. Click twice to confirm.")
    bDelete:SetPoint("LEFT", bLoad, "RIGHT", 6, 0)

    local n = Note(f, "Profiles are shared by all your characters.", 260)
    n:SetPoint("TOPLEFT", bLoad, "BOTTOMLEFT", 0, -10)
end

------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------
function ns.BuildOptions()
    if panel then return end
    local db = ns.db

    panel = CreateFrame("Frame")
    panel.name = "CritBurst"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cffff8800Crit|r|cffffd200Burst|r")
    local ver = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    ver:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 3)
    ver:SetText("v" .. ns.VERSION .. "  -  damage numbers for WoW Forever")

    BuildPreview(panel)
    BuildTabs(panel, preview)
    BuildQuick(tabs.Quick, db)
    BuildGeneral(tabs.General, db)
    BuildText(tabs.Text, db)
    BuildEffects(tabs.Effects, db)
    BuildFilters(tabs.Filters, db)
    BuildColors(tabs.Colors, db)
    BuildProfiles(tabs.Profiles, db)
    UpdateTabButtons()
    ShowTab("Quick")

    local acc = 0
    panel:SetScript("OnShow", function()
        RefreshAll()
        previewLayer:Clear()
        dummyBar:SetValue(1)
        acc = 0
        C_Timer.After(0.1, function()
            if panel:IsVisible() then ns.PlayDemo(previewLayer, nil, PreviewPos()) end
        end)
    end)
    panel:SetScript("OnHide", function() previewLayer:Clear() end)
    local statusAcc = 1
    panel:SetScript("OnUpdate", ns.Guard(function(_, elapsed)
        acc = acc + elapsed
        if acc > 0.45 then
            acc = 0
            RandomPreviewEvent()
        end
        statusAcc = statusAcc + elapsed
        if statusAcc > 1 then
            statusAcc = 0
            tabs.General.UpdateStatus()
            tabs.Filters.UpdateHidden()
        end
    end))

    -- hooks the Settings panel calls on canvas pages
    panel.OnDefault = function() ns.ResetDefaults(); RefreshAll() end
    panel.OnRefresh = RefreshAll
    panel.OnCommit = function() end

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "CritBurst")
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

------------------------------------------------------------------------
-- Open the page (from /cb, the addon compartment button or the welcome)
------------------------------------------------------------------------
local pendingOpen = CreateFrame("Frame")
pendingOpen:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    ns.OpenSettings(self.tab)
end)

function ns.OpenSettings(tab)
    if InCombatLockdown() then
        ns.Print("Settings will open when you leave combat.")
        pendingOpen.tab = tab
        pendingOpen:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if tab then ns.ShowOptionsTab(tab) end
    if category and Settings and Settings.OpenToCategory then
        local id = category.GetID and category:GetID() or category.ID
        if not pcall(Settings.OpenToCategory, id) then
            pcall(Settings.OpenToCategory, category)
        end
    elseif InterfaceOptionsFrame_OpenToCategory and panel then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    else
        ns.Print("Could not open the settings. Find CritBurst under Options > AddOns.")
    end
end
