-- CritBurst bug report (/cb report)
--
-- Everything needed to find out why a number was missing, wrong or too
-- many, in one window to copy (e.g. into Discord):
--   * version, client, class, group, settings (only what differs)
--   * hints: settings and states that explain missing / extra numbers
--   * Lua errors of CritBurst (this and the last session)
--   * the log: what CritBurst saw and decided for every hit (Core.lua)
--   * replay data: the raw events of the last minute in a compact form,
--     which tests/lib/replay.lua turns back into a fight (Replay.FromReport)
-- Nothing goes to chat. At logout the full report is also written to the
-- SavedVariables (CritBurstDB.diag), so the file
-- WTF/Account/<account>/SavedVariables/CritBurst.lua can be sent as well.
-- No names of characters or realms are kept, and no GUIDs (units get
-- short ids). Secret values are never read, only marked "?".

local ADDON, ns = ...
local L = ns.L
local issecret = ns.issecret
local C_Timer = ns.Timer

local REPORT_SPAN = 60      -- seconds of log and replay data in the window
local MAX_LOG_LINES = 400   -- newest lines kept in the window
local MAX_EVENT_LINES = 700
local MARK_REACH = 180      -- a mark this recent widens the window back to it
local EVENTS = ns.NewRing(2500)
ns.events = EVENTS

------------------------------------------------------------------------
-- Raw event capture (always on, cheap: one short string per event)
------------------------------------------------------------------------
local function Call(f, ...)
    if not f then return nil end
    local ok, v = pcall(f, ...)
    if ok then return v end
    return nil
end

-- one value as a token: "-" nil, "?" secret, "''" empty string
local function V(v)
    if v == nil then return "-" end
    if issecret(v) then return "?" end
    local t = type(v)
    if t == "number" then
        if v == math.floor(v) then return string.format("%d", v) end
        return string.format("%.3f", v)
    end
    if t == "boolean" then return v and "true" or "false" end
    local s = tostring(v)
    if s == "" then return "''" end
    return (s:gsub("%s", "_"))
end

-- a yes/no the game said: 1, 0, ? (secret), - (nothing)
local function B(v)
    if issecret(v) then return "?" end
    if v == nil then return "-" end
    return v and "1" or "0"
end

-- short ids instead of GUIDs (the same mob keeps its id)
local guidIds, tokenIds, nextId, guidCount = {}, {}, 0, 0
local function NewId(token)
    nextId = nextId + 1
    tokenIds[token] = "u" .. nextId
end
local function IdFor(token)
    local g = Call(UnitGUID, token)
    if not issecret(g) and type(g) == "string" then
        local id = guidIds[g]
        if not id then
            if guidCount > 3000 then guidIds, guidCount = {}, 0 end
            nextId, guidCount = nextId + 1, guidCount + 1
            id = "g" .. nextId
            guidIds[g] = id
        end
        return id
    end
    if not tokenIds[token] then NewId(token) end
    return tokenIds[token]
end

-- what CritBurst could see about a unit: id/TADHPF
--   T your target, A you can attack it, D dead, H health (1 some, 0 none),
--   P has a nameplate, F friendly.  "x": no such unit, "me": you
local function Snap(token)
    local ex = Call(UnitExists, token)
    if not issecret(ex) and not ex then return "x" end
    local me = Call(UnitIsUnit, token, "player")
    if not issecret(me) and me then return "me" end
    local hp = Call(UnitHealth, token)
    local h = "-"
    if issecret(hp) then h = "?" elseif type(hp) == "number" then h = (hp > 0) and "1" or "0" end
    local plate = "-"
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local ok, p = pcall(C_NamePlate.GetNamePlateForUnit, token)
        if ok then plate = issecret(p) and "?" or (p ~= nil and "1" or "0") end
    end
    return IdFor(token) .. "/" .. B(Call(UnitIsUnit, token, "target")) .. B(Call(UnitCanAttack, "player", token))
        .. B(Call(UnitIsDead, token)) .. h .. plate .. B(Call(UnitIsFriend, "player", token))
end

-- you: in combat, in a group
local function P()
    return "p" .. B(Call(UnitAffectingCombat, "player")) .. B(IsInGroup and IsInGroup() or false)
end

local function Add(line)
    EVENTS.Push(GetTime(), line)
end

local capture = {}
function capture.UNIT_COMBAT(unit, action, flag, amount, school)
    if issecret(unit) or type(unit) ~= "string" then return end
    if unit ~= "player" and unit ~= "target" and not unit:find("^nameplate") then
        -- group members: only heals (a heal of yours uses up its line)
        if not (unit:find("^party") or unit:find("^raid")) then return end
        if issecret(action) or action ~= "HEAL" then return end
    end
    Add(string.format("UC %s %s %s %s %s %s %s", unit, V(action), V(flag), V(amount), V(school),
        unit == "player" and "me" or Snap(unit), P()))
end
function capture.COMBAT_LOG_MESSAGE(_, _, _, _, order)
    Add("CL " .. V(order))
end
function capture.PLAYER_SWING(duration, swingType)
    Add(string.format("SW %s %s %s %s", V(swingType), V(duration), P(), Snap("target")))
end
function capture.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
    if unit ~= "player" then return end
    local helpful
    if not issecret(spellID) and spellID and C_Spell and C_Spell.IsSpellHelpful then
        helpful = Call(C_Spell.IsSpellHelpful, spellID)
    end
    Add(string.format("CA %s %s %s %s", V(spellID), B(helpful), P(), Snap("target")))
end
function capture.UNIT_HEALTH(unit)
    if issecret(unit) or type(unit) ~= "string" then return end
    if unit ~= "target" and not unit:find("^nameplate") then return end
    -- health changes come all the time: only your target's, and deaths
    if unit ~= "target" then
        local dead = Call(UnitIsDead, unit)
        if not issecret(dead) and not dead then return end
    end
    Add("UH " .. unit .. " " .. Snap(unit))
end
function capture.NAME_PLATE_UNIT_ADDED(unit)
    if issecret(unit) or type(unit) ~= "string" then return end
    NewId(unit)
    Add("PA " .. unit .. " " .. Snap(unit))
end
function capture.NAME_PLATE_UNIT_REMOVED(unit)
    if issecret(unit) or type(unit) ~= "string" then return end
    Add("PR " .. unit .. " " .. Snap(unit))
end
function capture.PLAYER_TARGET_CHANGED()
    NewId("target")
    -- the target may be a mob that has a nameplate: the same id then
    for token, id in pairs(tokenIds) do
        if token:find("^nameplate") then
            local same = Call(UnitIsUnit, token, "target")
            if not issecret(same) and same then tokenIds.target = id end
        end
    end
    Add("TC " .. Snap("target"))
end
function capture.PLAYER_REGEN_DISABLED() Add("RD") end
function capture.PLAYER_REGEN_ENABLED() Add("RE") end
function capture.GROUP_ROSTER_UPDATE() Add("GR " .. P()) end

-- /cb mark [note]: a marker in the log and the replay data
function ns.Mark(note)
    note = (note and not issecret(note)) and tostring(note) or ""
    Add("MK " .. (note ~= "" and note:gsub("[\r\n]", " ") or "-"))
    ns.Trace("MARK by you%s", note ~= "" and (": " .. note) or "")
    ns.lastMarkAt = GetTime()
    ns.Print(L.MARKED)
end

------------------------------------------------------------------------
-- The report
------------------------------------------------------------------------
local function GameInfo()
    local version, build, _, interface = "?", "?", nil, "?"
    if GetBuildInfo then version, build, _, interface = GetBuildInfo() end
    local locale = GetLocale and GetLocale() or "?"
    return string.format("WoW %s build %s (interface %s, project %s) | %s", V(version), V(build), V(interface),
        V(WOW_PROJECT_ID), V(locale))
end

local function CharInfo()
    local _, class = UnitClass("player")
    local parts = { string.format("%s level %s", V(class), V(Call(UnitLevel, "player"))) }
    -- (C_SpecializationInfo: in the Forever API dump; what it says on
    -- Classic content is not known: API-Existenz prüfen)
    local si = C_SpecializationInfo
    if si and si.GetSpecialization and si.GetSpecializationInfo then
        local idx = Call(si.GetSpecialization)
        local name
        if type(idx) == "number" and idx > 0 then
            local ok, _, n = pcall(si.GetSpecializationInfo, idx)
            if ok and not issecret(n) then name = n end
        end
        parts[#parts + 1] = "spec " .. V(name or idx)
    end
    if GetShapeshiftForm then parts[#parts + 1] = "form " .. V(Call(GetShapeshiftForm)) end
    local group = "solo"
    if IsInRaid and IsInRaid() then group = "raid of " .. V(Call(GetNumGroupMembers))
    elseif IsInGroup and IsInGroup() then group = "party of " .. V(Call(GetNumGroupMembers)) end
    parts[#parts + 1] = group
    if IsInInstance then
        local ok, inside, kind = pcall(IsInInstance)
        if ok and not issecret(inside) then parts[#parts + 1] = inside and ("in a " .. V(kind) .. " instance") or "outside" end
    end
    parts[#parts + 1] = "in combat " .. B(Call(UnitAffectingCombat, "player"))
    return table.concat(parts, ", ")
end

-- other addons: names only (an addon showing numbers of its own explains
-- "too many numbers")
local NUMBER_ADDONS = { "combattext", "battletext", "sct", "msbt", "parrot", "xct", "damagenumber", "floatingtext",
    "numbers", "damagetext", "mik" }
local function OtherAddons()
    local all, numbers = {}, {}
    local A = C_AddOns
    if not (A and A.GetNumAddOns and A.GetAddOnInfo and A.IsAddOnLoaded) then return all, numbers end
    local n = Call(A.GetNumAddOns) or 0
    for i = 1, math.min(type(n) == "number" and n or 0, 200) do
        local name = Call(A.GetAddOnInfo, i)
        if type(name) == "string" and name ~= ADDON and Call(A.IsAddOnLoaded, i) == true then
            all[#all + 1] = name
            local low = name:lower()
            for _, k in ipairs(NUMBER_ADDONS) do
                if low:find(k, 1, true) then numbers[#numbers + 1] = name break end
            end
        end
    end
    table.sort(all)
    return all, numbers
end

-- a setting's value in one line
local function Flat(v)
    if type(v) ~= "table" then return V(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "=" .. Flat(v[k]) end
    return "{" .. table.concat(out, " ") .. "}"
end

local SKIP_SETTINGS = { profiles = true, diag = true, blizzOriginal = true, soundMemory = true,
    blizzSet = true, welcomed = true, smartOffered = true } -- (bookkeeping, not settings)
-- settings that differ from the defaults: list of "key = value"; also the
-- plain ones as "key=value" tokens (for the replay)
local function ChangedSettings()
    local db, out, plain = ns.db, {}, {}
    local keys = {}
    for k in pairs(ns.defaults) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        if not SKIP_SETTINGS[k] then
            local have, want = Flat(db[k]), Flat(ns.defaults[k])
            if have ~= want then
                out[#out + 1] = k .. " = " .. have
                if type(db[k]) ~= "table" then plain[#plain + 1] = k .. "=" .. have end
            end
        end
    end
    return out, plain
end

local function Cvar(name)
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    return V(Call(getter, name))
end

local function FilteredOn()
    if C_CombatLog and C_CombatLog.AreFilteredEventsEnabled then return Call(C_CombatLog.AreFilteredEventsEnabled) end
    return nil
end

-- what may explain missing or extra numbers (localized)
local function Hints(numberAddons)
    local db, st, out = ns.db, ns.smartStats, {}
    local function H(s) out[#out + 1] = "* " .. s end
    local errs = 0
    for _, e in ipairs(ns.errors) do if not e.prev then errs = errs + 1 end end
    if errs > 0 then H(string.format(L.H_ERRORS, errs)) end
    if not db.enabled then H(L.H_OFF) end
    if ns.linesDry then H(L.H_DRY)
    elseif st.lines == 0 then H(L.H_NOLINES) end
    if ns.linesThin or ((st.castsUnlined or 0) >= 3 and (st.castsUnlined or 0) > (st.castsLined or 0)) then
        H(string.format(L.H_CASTS, st.castsUnlined or 0))
    end
    local f = FilteredOn()
    if not issecret(f) and f == false then H(L.H_FILTERED_OFF) end
    local grouped = IsInGroup and IsInGroup()
    if grouped and db.groupMode ~= "smart" then H(string.format(L.H_GROUP_HIDE, tostring(db.groupMode)))
    elseif grouped then H(L.H_GROUP_SMART) end
    if st.dropped > 0 then H(string.format(L.H_LEFTOUT, st.dropped, st.droppedPhys or 0, st.droppedMagic or 0)) end
    if (st.notAttackable or 0) > 0 then H(string.format(L.H_NOTATTACK, st.notAttackable)) end
    if db.minAmount > 0 and (st.belowMin or 0) > 0 then H(string.format(L.H_BELOWMIN, st.belowMin, db.minAmount)) end
    if db.critsOnly then H(L.H_CRITSONLY) end
    if db.mode ~= "all" and (st.otherMobHits or 0) > 0 then H(string.format(L.H_MODE_TARGET, st.otherMobHits)) end
    if db.merge then H(L.H_MERGE) end
    local blizzWanted = grouped and db.groupMode == "blizzard"
    if not blizzWanted and (Cvar("floatingCombatTextCombatDamage") == "1" or Cvar("floatingCombatTextCombatDamage_v2") == "1") then
        H(L.H_BLIZZ)
    end
    if #numberAddons > 0 then H(string.format(L.H_OTHER, table.concat(numberAddons, ", "))) end
    if #out == 0 then H(L.H_NONE) end
    return out
end

-- span: seconds of log and replay data (nil: all that's kept)
function ns.BuildReport(span)
    local db, st, now = ns.db, ns.smartStats, GetTime()
    local since = span and (now - span) or nil
    -- a mark of the last 3 minutes: the report reaches back to 15 s before it
    -- (as far as the logs still hold), so you can fight on after /cb mark
    local maxLog, maxEvents = MAX_LOG_LINES, MAX_EVENT_LINES
    if since and ns.lastMarkAt and now - ns.lastMarkAt <= MARK_REACH then
        since = math.min(since, ns.lastMarkAt - 15)
        span = math.ceil(now - since)
        maxLog, maxEvents = 1500, 2500
    end
    local lines = {}
    local function Out(s) lines[#lines + 1] = s end
    local all, numberAddons = OtherAddons()

    Out("=== CritBurst bug report ===")
    local tocVersion = C_AddOns and C_AddOns.GetAddOnMetadata and Call(C_AddOns.GetAddOnMetadata, ADDON, "Version")
    Out(string.format("CritBurst %s%s | %s | %s", ns.VERSION,
        (type(tocVersion) == "string" and tocVersion ~= ns.VERSION) and (" (TOC says " .. tocVersion .. ": files of two versions mixed?)") or "",
        GameInfo(), date and date("%Y-%m-%d %H:%M") or "?"))
    Out("Character: " .. CharInfo())
    local state = ns.linesDry and "NO LINES (solo fallback on)" or ns.linesSeen and "working" or "waiting for the first line"
    Out(string.format("Combat Log: %s, %d lines, last %s | casts with a line %d, without %d | filtered events on: %s | turned off by the game and back on: %d",
        state, st.lines, st.lastLineAt and string.format("%.1fs ago", now - st.lastLineAt) or "never",
        st.castsLined or 0, st.castsUnlined or 0, B(FilteredOn()), st.reenabled or 0))
    Out("Combat Log start: " .. tostring(ns.lastStart or "not tried yet"))
    Out(string.format("Counts this session: shown %d, left out %d (%d physical, %d magic, %d in a row now), not attackable %d, below 'Hide small numbers' %d, hidden amounts %d",
        st.shown, st.dropped, st.droppedPhys or 0, st.droppedMagic or 0, st.dryDrops, st.notAttackable or 0,
        st.belowMin or 0, st.hiddenAmounts or 0))
    Out(string.format("K.O.: %d on a number, %d on their own, %d doubles blocked",
        st.koShown or 0, st.koFallback or 0, st.koDupesBlocked or 0))
    Out(string.format("Blizzard numbers: damage %s / %s, healing %s / %s",
        Cvar("floatingCombatTextCombatDamage"), Cvar("floatingCombatTextCombatDamage_v2"),
        Cvar("floatingCombatTextCombatHealing"), Cvar("floatingCombatTextCombatHealing_v2")))
    local evf = ns.eventFrame
    local function Reg(e) return evf and evf.IsEventRegistered and B(Call(evf.IsEventRegistered, evf, e)) or "-" end
    Out(string.format("API: COMBAT_LOG_MESSAGE %s, PLAYER_SWING %s, UNIT_SPELLCAST_SUCCEEDED %s, issecretvalue %s, SetFilteredEventsEnabled %s, TruncateWhenZero %s, WrapString %s",
        Reg("COMBAT_LOG_MESSAGE"), Reg("PLAYER_SWING"), Reg("UNIT_SPELLCAST_SUCCEEDED"), B(issecretvalue ~= nil),
        B(C_CombatLog ~= nil and C_CombatLog.SetFilteredEventsEnabled ~= nil),
        B(C_StringUtil ~= nil and C_StringUtil.TruncateWhenZero ~= nil), B(C_StringUtil ~= nil and C_StringUtil.WrapString ~= nil)))
    local mem
    if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        pcall(UpdateAddOnMemoryUsage)
        mem = Call(GetAddOnMemoryUsage, ADDON)
    end
    Out(string.format("Memory: %s KB | debug %s, trace %s", type(mem) == "number" and string.format("%.0f", mem) or "?",
        B(ns.debugOn), B(ns.traceOn)))
    if ns.lastSessionCrashed then
        Out("Last session ended without a normal logout (crash, Alt+F4 or disconnect?) at " .. tostring(ns.lastSessionCrashed))
    end
    Out("Other addons: " .. (#all > 0 and table.concat(all, ", ") or "none"))

    Out("")
    Out("--- What may explain it ---")
    for _, h in ipairs(Hints(numberAddons)) do Out(h) end

    Out("")
    Out("--- Settings that differ from the defaults ---")
    local changed, plain = ChangedSettings()
    if #changed == 0 then Out("(none, all defaults)") end
    for _, c in ipairs(changed) do Out(c) end

    Out("")
    Out("--- Lua errors of CritBurst ---")
    if #ns.errors == 0 then Out("(none)") end
    for _, e in ipairs(ns.errors) do
        Out(string.format("%dx %s %s-%s (v%s): %s", e.count, e.prev and "LAST SESSION" or "this session",
            tostring(e.first), tostring(e.last), tostring(e.version), e.msg))
    end

    -- the log: newest MAX_LOG_LINES of the span
    local log = {}
    ns.log.Each(since, function(at, text) log[#log + 1] = string.format("%8.2f %s", at - now, text) end)
    Out("")
    Out(string.format("--- What CritBurst saw and decided%s (seconds before now) ---",
        span and string.format(", last %d s", span) or ""))
    if #log == 0 then Out("(nothing yet)") end
    for i = math.max(1, #log - (span and maxLog or #log) + 1), #log do Out(log[i]) end

    -- replay data
    local ev = {}
    EVENTS.Each(since, function(at, text) ev[#ev + 1] = { at, text } end)
    local first = math.max(1, #ev - (span and maxEvents or #ev) + 1)
    Out("")
    Out("--- Replay data (for the developer) ---")
    local _, class = UnitClass("player")
    Out(string.format("CBR1 info class=%s group=%s version=%s", V(class), B(IsInGroup and IsInGroup() or false), ns.VERSION))
    if #plain > 0 then Out("CBR1 set " .. table.concat(plain, " ")) end
    local t0 = ev[first] and ev[first][1] or now
    for i = first, #ev do Out(string.format("CBR1 %.3f %s", ev[i][1] - t0, ev[i][2])) end
    Out("CBR1 end")
    return table.concat(lines, "\n"), lines
end

------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------
local win
local function MakeButton(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", ns.Guard(onClick))
    return b
end

-- (templates from Mainline: BasicFrameTemplateWithInset and
-- UIPanelScrollFrameTemplate; API-Existenz prüfen, plain frames if missing)
local function BuildWindow()
    local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", nil, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
    end
    f:SetSize(680, 480)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local title = type(f.TitleText) == "table" and f.TitleText or nil
    if not title then
        title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        title:SetPoint("TOP", 0, -6)
    end
    title:SetText(L["CritBurst bug report"])
    if type(f.CloseButton) ~= "table" then
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 0, 0)
    end

    local intro = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 14, -30)
    intro:SetWidth(650)
    intro:SetJustifyH("LEFT")
    intro:SetText(L.REPORT_INTRO)

    local sok, scroll = pcall(CreateFrame, "ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    if not sok or not scroll then
        scroll = CreateFrame("ScrollFrame", nil, f)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local v = (self:GetVerticalScroll() or 0) - delta * 40
            self:SetVerticalScroll(math.max(0, math.min(v, self:GetVerticalScrollRange() or 0)))
        end)
    end
    scroll:SetPoint("TOPLEFT", 14, -70)
    scroll:SetPoint("BOTTOMRIGHT", -34, 64)

    local eb = CreateFrame("EditBox", nil, scroll)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(0)
    eb:SetFont(STANDARD_TEXT_FONT, 11, "")
    eb:SetWidth(620)
    eb:SetTextInsets(2, 2, 2, 2)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)
    -- read only: typing puts the report back
    eb:SetScript("OnTextChanged", function(self, userInput)
        if userInput and f.text then
            self:SetText(f.text)
            self:HighlightText()
        end
    end)
    scroll:SetScrollChild(eb)
    f.edit = eb

    local hint = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", 14, 40)
    hint:SetWidth(650)
    hint:SetJustifyH("LEFT")
    hint:SetText("")
    f.hint = hint

    local bCopy = MakeButton(f, L["Select all (to copy)"], 190, function()
        eb:SetFocus()
        eb:HighlightText()
        hint:SetText(L.COPY_HINT)
    end)
    bCopy:SetPoint("BOTTOMLEFT", 12, 12)
    f.copyButton = bCopy
    local bRefresh = MakeButton(f, L["Refresh"], 120, function() ns.OpenReport() end)
    bRefresh:SetPoint("LEFT", bCopy, "RIGHT", 8, 0)
    local bClear = MakeButton(f, L["Clear log"], 130, function()
        ns.ClearDiagnostics()
        ns.Print(L.LOG_CLEARED)
        ns.OpenReport()
    end)
    bClear:SetPoint("LEFT", bRefresh, "RIGHT", 8, 0)
    local bClose = MakeButton(f, L["Close"], 100, function() f:Hide() end)
    bClose:SetPoint("BOTTOMRIGHT", -12, 12)

    f:Hide()
    return f
end

function ns.OpenReport()
    win = win or BuildWindow()
    local text = ns.BuildReport(REPORT_SPAN)
    win.text = text
    win.edit:SetText(text)
    win.edit:SetCursorPosition(0)
    win.hint:SetText("")
    win:Show()
    return win
end

-- empty the log, the replay data and this session's errors
function ns.ClearDiagnostics()
    ns.log.Clear()
    EVENTS.Clear()
    for i = #ns.errors, 1, -1 do table.remove(ns.errors, i) end
    if ns.db then ns.db.diag = nil end
end

------------------------------------------------------------------------
-- Events: capture, and the SavedVariables copy
------------------------------------------------------------------------
local f = CreateFrame("Frame")
for event in pairs(capture) do
    if event ~= "UNIT_SPELLCAST_SUCCEEDED" then pcall(f.RegisterEvent, f, event) end
end
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGOUT")
f:SetScript("OnEvent", ns.Guard(function(_, event, ...)
    local h = capture[event]
    if h then
        -- (never let the capture break anything: its own errors are noted only)
        local ok, err = pcall(h, ...)
        if not ok then pcall(ns.CaptureError, "report capture " .. event .. ": " .. tostring(err)) end
        return
    end
    if event == "ADDON_LOADED" and ... == ADDON then
        local db = ns.db or CritBurstDB
        local diag = type(db) == "table" and db.diag
        if type(diag) == "table" then
            -- errors of the last session stay in the report
            if type(diag.errors) == "table" then
                for _, e in ipairs(diag.errors) do
                    if type(e) == "table" and type(e.msg) == "string" and #ns.errors < 10 then
                        table.insert(ns.errors, { msg = e.msg, count = tonumber(e.count) or 1, first = e.first,
                            last = e.last, version = e.version, prev = true })
                    end
                end
            end
            if diag.running then ns.lastSessionCrashed = diag.startedAt or "?" end
        end
        if type(db) == "table" then
            db.diag = type(diag) == "table" and diag or {}
            db.diag.running = true
            db.diag.startedAt = date and date("%Y-%m-%d %H:%M") or "?"
        end
    elseif event == "PLAYER_LOGOUT" then
        local db = ns.db
        if not db then return end
        local errors = {}
        for _, e in ipairs(ns.errors) do
            if not e.prev then
                errors[#errors + 1] = { msg = e.msg, count = e.count, first = e.first, last = e.last, version = e.version }
            end
        end
        local ok, text, lines = pcall(ns.BuildReport, nil)
        db.diag = {
            running = false,
            written = date and date("%Y-%m-%d %H:%M") or "?",
            version = ns.VERSION,
            errors = errors,
            report = ok and lines or { "report failed: " .. tostring(text) },
        }
    end
end))
