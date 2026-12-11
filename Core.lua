-- CritBurst - flashy damage numbers for WoW Forever (Interface 16001)
-- Built on UNIT_COMBAT, because COMBAT_LOG_EVENT_UNFILTERED is closed to
-- addons since the Midnight API. Values may be "secret": then they are
-- never compared or used in math, only passed straight to SetText.
-- Works on every client language: UNIT_COMBAT action tokens are always
-- English, and miss texts use Blizzard's localized global strings.

local ADDON, ns = ...

ns.VERSION = "1.15.0"

local issecret = issecretvalue or function() return false end
ns.issecret = issecret
local random, min, max, abs = math.random, math.min, math.max, math.abs

------------------------------------------------------------------------
-- Lua errors of CritBurst are kept for the bug report (/cb report).
-- Every entry point (events, timers, frame updates, the slash command)
-- runs through Guard: an error is noted, then handed to the game's error
-- handler as before, so BugSack and the error frame still show it.
------------------------------------------------------------------------
ns.errors = {}
local MAX_ERRORS = 20
function ns.CaptureError(err)
    local msg = issecret(err) and "(secret error message)" or tostring(err)
    for _, e in ipairs(ns.errors) do
        if e.msg == msg and not e.prev then
            e.count = e.count + 1
            e.last = date and date("%H:%M:%S") or "?"
            return
        end
    end
    if #ns.errors >= MAX_ERRORS then table.remove(ns.errors, 1) end
    local when = date and date("%H:%M:%S") or "?"
    ns.errors[#ns.errors + 1] = { msg = msg, count = 1, first = when, last = when, version = ns.VERSION }
    if ns.Trace then ns.Trace("LUA ERROR: %s", msg) end
end

local function Rethrow(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) else error(err, 0) end
end

-- f, run so that its errors end up in the bug report (and still show)
function ns.Guard(f)
    return function(...)
        local ok, err = pcall(f, ...)
        if not ok then
            pcall(ns.CaptureError, err)
            Rethrow(err)
        end
    end
end

-- C_Timer with guarded callbacks (most of CritBurst runs from timers)
local RealTimer = C_Timer
local C_Timer = {
    After = function(d, f) return RealTimer.After(d, ns.Guard(f)) end,
    NewTicker = function(d, f, n) return RealTimer.NewTicker(d, ns.Guard(f), n) end,
}
ns.Timer = C_Timer

-- A fixed-size ring of { time, text } entries (the bug report's logs).
-- Pushing never allocates more than the two strings' slots.
function ns.NewRing(size)
    local at, text, head, count = {}, {}, 0, 0
    local ring = {}
    function ring.Push(when, s)
        head = head % size + 1
        at[head], text[head] = when, s
        if count < size then count = count + 1 end
    end
    -- calls fn(time, text) for the entries from 'since' on, oldest first
    function ring.Each(since, fn)
        for i = count - 1, 0, -1 do
            local idx = (head - i - 1) % size + 1
            if not since or at[idx] >= since then fn(at[idx], text[idx]) end
        end
    end
    function ring.Count() return count end
    function ring.Clear() head, count = 0, 0 end
    return ring
end

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
ns.defaults = {
    enabled      = true,
    style        = "fountain", -- fountain | rise | zoom
    scale        = 1.0,        -- overall size (numbers and effects)
    sizeNormal   = 22,         -- font sizes in points, before the overall size
    sizeCrit     = 32,         -- mega hits are a quarter bigger than crits
    sizeHeal     = 20,
    sizeIncoming = 20,
    font         = "cinzel",   -- a key of ns.FONTS
    mode         = "target",   -- target | all
    critBurst    = true,
    critShake    = true,
    bigHits      = true,
    incoming     = true,
    heals        = true,
    misses       = true,
    groupMode    = "smart",    -- in a group: smart (CritBurst, filtered) | blizzard | hide
    blizzOriginal = nil,      -- Blizzard's number settings from before CritBurst, put back at logout
    merge        = false,      -- add up rapid hits: "1,240 (x5)"
    minAmount    = 0,          -- hide numbers below this (0 = off)
    critsOnly    = false,      -- outgoing damage: only crits and mega hits
    critSound    = "none",
    megaSound    = "none",
    finisher     = true,       -- killing blow: the last number gets a big finish
    finisherSound = "none",
    hideSmallAt  = 200,        -- the limit the quick page's "Hide small numbers" uses
    soundMemory  = nil,        -- the sounds picked before the quick page turned them off
    advancedUI   = false,      -- settings page: all tabs instead of the quick page
    schoolColors = true,
    splitWhite   = false,      -- own colors for auto attacks and abilities
    colors       = {},         -- overrides of ns.DEFAULT_COLORS
    pos          = {           -- offsets from the screen center
        target   = { x = 0,    y = 160 },
        incoming = { x = -150, y = -30 },
        heal     = { x = 150,  y = -30 },
    },
    profiles     = {},         -- saved by the player: name -> settings
    smartOffered = true,
    blizzSet     = false,
    welcomed     = false,
}

-- settings that belong to the addon, not to a look you'd save or share
local NOT_IN_PROFILE = { enabled = true, profiles = true, smartOffered = true, blizzSet = true, welcomed = true,
    blizzOriginal = true, advancedUI = true, soundMemory = true, diag = true }

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end
ns.Copy = Copy

-- fill in whatever is missing, also inside tables (positions)
local function FillDefaults(db, defaults)
    for k, v in pairs(defaults) do
        if db[k] == nil then
            db[k] = Copy(v)
        elseif type(v) == "table" and type(db[k]) == "table" and k ~= "profiles" and k ~= "colors" then
            FillDefaults(db[k], v)
        end
    end
end
ns.FillDefaults = FillDefaults

-- Font 1 is the client's own game font, so it has the right glyphs on
-- every locale (Russian, Korean, Chinese ...). Fonts 2-4 are Latin-only;
-- numbers look fine with them, miss texts always use font 1.
-- The first three come with CritBurst (Fonts folder, open licenses in
-- Fonts\LICENSES.txt) so the numbers don't look like the game's own.
local FONT_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"
ns.FONTS = {
    { key = "cinzel",  path = FONT_DIR .. "CinzelBlack.ttf", name = "Cinzel Black (epic)" },
    { key = "bangers", path = FONT_DIR .. "Bangers.ttf",     name = "Bangers (comic)" },
    { key = "lucky",   path = FONT_DIR .. "LuckiestGuy.ttf", name = "Luckiest Guy (chunky)" },
    { key = "game",    path = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", name = "Game font (WoW look)" },
    { key = "skurri",  path = "Fonts\\skurri.ttf",   name = "Skurri" },
    { key = "morpheus",path = "Fonts\\MORPHEUS.TTF", name = "Morpheus" },
    { key = "arialn",  path = "Fonts\\ARIALN.TTF",   name = "Arial Narrow" },
}
local FONTS = ns.FONTS
local FONT_BY_KEY = {}
for _, f in ipairs(FONTS) do FONT_BY_KEY[f.key] = f end
-- the game font has every client language's letters: used for dodge/miss texts
local GAME_FONT = FONT_BY_KEY.game.path
function ns.FontPath(key)
    local f = FONT_BY_KEY[key] or FONT_BY_KEY.cinzel
    return f.path
end
function ns.ValidFont(key) return FONT_BY_KEY[key] ~= nil end

ns.STYLES = {
    { value = "fountain", text = "Fountain" },
    { value = "rise",     text = "Rise" },
    { value = "zoom",     text = "Zoom pop" },
}
local STYLE_OK = { fountain = true, rise = true, zoom = true }

-- Colors per magic school (order = priority for mixed schools)
local SCHOOL_ORDER = { 4, 16, 8, 32, 64, 2, 1 }
local SCHOOL = {
    [1]  = { 1.00, 0.95, 0.80 }, -- Physical
    [2]  = { 1.00, 0.90, 0.40 }, -- Holy
    [4]  = { 1.00, 0.45, 0.10 }, -- Fire
    [8]  = { 0.45, 1.00, 0.30 }, -- Nature
    [16] = { 0.45, 0.85, 1.00 }, -- Frost
    [32] = { 0.70, 0.40, 1.00 }, -- Shadow
    [64] = { 1.00, 0.50, 1.00 }, -- Arcane
}

-- Blizzard's global strings are already translated to the client language
local MISS_TEXT = {
    DODGE = DODGE or "Dodge", PARRY = PARRY or "Parry", MISS = MISS or "Miss",
    BLOCK = BLOCK or "Block", RESIST = RESIST or "Resist", ABSORB = ABSORB or "Absorb",
    IMMUNE = IMMUNE or "Immune", EVADE = EVADE or "Evade", DEFLECT = DEFLECT or "Deflect",
    REFLECT = REFLECT or "Reflect",
}
ns.MISS_TEXT = MISS_TEXT

ns.DEFAULT_COLORS = {
    normal   = { 1, 0.95, 0.8 },   -- hits when school colors are off
    crit     = { 1, 0.82, 0.1 },
    mega     = { 1, 0.35, 0.1 },
    heal     = { 0.3, 1, 0.4 },
    incoming = { 1, 0.15, 0.15 },
    miss     = { 0.75, 0.75, 0.75 },
    white    = { 1, 1, 1 },         -- auto attacks ("Auto attacks / abilities" on)
    ability  = { 1, 0.9, 0.25 },    -- abilities ("Auto attacks / abilities" on)
}
ns.COLOR_ORDER = { "crit", "mega", "heal", "incoming", "miss", "normal", "white", "ability" }
ns.COLOR_NAMES = {
    crit = "Crits", mega = "Mega hits", heal = "Healing", incoming = "Incoming damage",
    miss = "Dodge, parry, miss", normal = "Normal hits (school colors off)",
    white = "Auto attacks", ability = "Abilities",
}
-- the colors in use (filled from the defaults and the player's choices)
ns.COLOR = Copy(ns.DEFAULT_COLORS)

function ns.ApplyColors()
    local db = ns.db
    for key, def in pairs(ns.DEFAULT_COLORS) do
        local c = db and db.colors and db.colors[key] or def
        ns.COLOR[key][1], ns.COLOR[key][2], ns.COLOR[key][3] = c[1], c[2], c[3]
    end
end

function ns.SetColor(key, r, g, b)
    ns.db.colors[key] = { r, g, b }
    ns.ApplyColors()
end

function ns.ResetColors()
    ns.db.colors = {}
    ns.ApplyColors()
end

------------------------------------------------------------------------
-- Sounds: CritBurst's own (files in Sounds\, orange in the list) and the
-- game's (only kits this client has are offered)
------------------------------------------------------------------------
local SOUND_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Sounds\\"
local function Own(name) return "|cffff9a2e" .. name .. "|r" end
local SOUND_LIST = {
    { key = "none" ,       name = "None" },
    -- short ones for crits
    { key = "cb_punch",    name = Own("Punch"),         file = "cb_punch" },
    { key = "cb_slash",    name = Own("Blade slash"),   file = "cb_slash" },
    { key = "cb_crack",    name = Own("Whip crack"),    file = "cb_crack" },
    { key = "cb_laser",    name = Own("Laser zap"),     file = "cb_laser" },
    { key = "cb_coin8",    name = Own("8-bit coin"),    file = "cb_coin8" },
    -- big ones for mega hits
    { key = "cb_boom",     name = Own("Boom"),          file = "cb_boom" },
    { key = "cb_bassdrop", name = Own("Bass drop"),     file = "cb_bassdrop" },
    { key = "cb_thunder",  name = Own("Thunder"),       file = "cb_thunder" },
    { key = "cb_shatter",  name = Own("Glass shatter"), file = "cb_shatter" },
    { key = "cb_gong",     name = Own("Gong"),          file = "cb_gong" },
    { key = "cb_fanfare",  name = Own("8-bit fanfare"), file = "cb_fanfare" },
    -- for the killing blow finisher
    { key = "cb_ko",       name = Own("K.O. impact"),   file = "cb_ko" },
    -- the game's
    { key = "raidwarning", name = "Raid warning",   kit = "RAID_WARNING",           id = 8959 },
    { key = "readycheck",  name = "Ready check",    kit = "READY_CHECK",            id = 8960 },
    { key = "ping",        name = "Map ping",       kit = "MAP_PING",               id = 3175 },
    { key = "coins",       name = "Coins",          kit = "LOOT_WINDOW_COIN_SOUND", id = 120 },
    { key = "whisper",     name = "Whisper",        kit = "TELL_MESSAGE",           id = 3081 },
    { key = "alarm",       name = "Alarm",          kit = "ALARM_CLOCK_WARNING_3",  id = 12889 },
    { key = "epicloot",    name = "Epic loot",      kit = "UI_EPICLOOT_TOAST",      id = 31578 },
    { key = "quest",       name = "Quest complete", kit = "IG_QUEST_LIST_COMPLETE" },
    { key = "levelup",     name = "Level up",       kit = "LEVELUPSOUND",           id = 888 },
}
ns.SOUNDS = {}
for _, e in ipairs(SOUND_LIST) do
    local id = e.kit and SOUNDKIT and SOUNDKIT[e.kit] or e.id
    if e.key == "none" or e.file or id then
        ns.SOUNDS[#ns.SOUNDS + 1] = { value = e.key, text = e.name, id = id,
            file = e.file and (SOUND_DIR .. e.file .. ".ogg") }
    end
end

-- No machine-gun sounds: crits at most about 8 a second. A mega hit has its
-- own, longer limit, so it's never swallowed by a crit sound just before it,
-- and its long tail doesn't pile up.
local lastSoundAt, lastMegaAt = 0, 0
function ns.PlayHitSound(key, force, mega)
    if not key or key == "none" then return end
    local now = GetTime()
    if not force then
        if mega then
            if now - lastMegaAt < 0.6 then return end
        elseif now - lastSoundAt < 0.12 then
            return
        end
    end
    for _, e in ipairs(ns.SOUNDS) do
        if e.value == key then
            if mega then lastMegaAt = now end
            lastSoundAt = now
            if e.file then
                pcall(PlaySoundFile, e.file, "SFX")
            elseif e.id then
                pcall(PlaySound, e.id, "SFX")
            end
            return
        end
    end
end

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
function ns.Print(msg)
    print("|cffff8800Crit|r|cffffd200Burst|r: " .. msg)
end

local function OutQuad(x) return 1 - (1 - x) * (1 - x) end
local function InQuad(x) return x * x end

local function SchoolColor(mask)
    local n = ns.COLOR.normal
    if not ns.db.schoolColors or issecret(mask) or mask == nil then return n[1], n[2], n[3], true end
    for _, b in ipairs(SCHOOL_ORDER) do
        if bit.band(mask, b) ~= 0 then
            local c = SCHOOL[b]
            return c[1], c[2], c[3], b == 1
        end
    end
    return n[1], n[2], n[3], true
end

-- (only for amounts CritBurst may read; hidden ones go through HiddenText)
local function FormatAmount(amount)
    amount = math.floor(amount + 0.5)
    -- the limits are where the rounded text would reach the next unit
    -- (999,500 is "1.0M", not "1000k"; 99,950 is "100k", not "100.0k")
    if amount >= 999500 then
        return string.format("%.1fM", amount / 1e6)
    elseif amount >= 99950 then
        return string.format("%.0fk", amount / 1e3)
    elseif amount >= 1e4 then
        return string.format("%.1fk", amount / 1e3)
    elseif amount >= 1e3 then
        return string.format("%d,%03d", math.floor(amount / 1e3), amount % 1e3) -- 1,240
    end
    return tostring(amount)
end

-- Mega hit detection: well above the average of the last 30 hits
local hist, histN, histI = {}, 0, 0
local function IsBigHit(amount)
    local sum = 0
    for i = 1, histN do sum = sum + hist[i] end
    local avg = histN > 0 and sum / histN or 0
    histI = histI % 30 + 1
    hist[histI] = amount
    if histN < 30 then histN = histN + 1 end
    return histN >= 8 and amount > avg * 2.5
end

local function PlateFor(unit)
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok and not issecret(plate) and plate then return plate end
end

local function SafeIsUnit(a, b)
    local ok, same = pcall(UnitIsUnit, a, b)
    return ok and not issecret(same) and same and true or false
end

-- Can you attack this unit? If the game won't say (error or secret value),
-- assume yes, so nothing that worked before gets filtered away.
local function SafeCanAttack(unit)
    local ok, can = pcall(UnitCanAttack, "player", unit)
    if not ok or issecret(can) or can == nil then return true end
    return can and true or false
end
ns.SafeCanAttack = SafeCanAttack

-- Is the unit dead? Every way the game may tell: UnitIsDead,
-- UnitIsDeadOrGhost, or health at 0 (in the moment the health hits 0,
-- UnitIsDead may still say no). Hidden values count as "don't know" (false).
local function IsDeadQuiet(unit)
    local ok, dead = pcall(UnitIsDead, unit)
    if ok and not issecret(dead) and dead ~= nil and dead then return true end
    local ok3, dg = pcall(UnitIsDeadOrGhost, unit)
    if ok3 and not issecret(dg) and dg ~= nil and dg then return true end
    local ok2, hp = pcall(UnitHealth, unit)
    if ok2 and not issecret(hp) and hp ~= nil and hp <= 0 then return true end
    return false
end

-- The unit's GUID, or nil if the game hides it
local function SafeGUID(unit)
    local ok, g = pcall(UnitGUID, unit)
    if ok and not issecret(g) and g ~= nil then return g end
    return nil
end

-- Are you in combat? UnitAffectingCombat first, InCombatLockdown as fallback
local function PlayerInCombat()
    local ok, c = pcall(UnitAffectingCombat, "player")
    if ok and not issecret(c) and c ~= nil then return c and true or false end
    return InCombatLockdown() and true or false
end

-- Debug output, toggled with /cb debug
ns.debugOn = false
local function Dbg(...)
    if ns.debugOn then print("|cffff9a2eCritBurst debug:|r", ...) end
end
ns.Debug = Dbg

-- a value for debug output (never reads a secret one)
local function Show(v)
    if v == nil then return "nil" end
    if issecret(v) then return "hidden" end
    return tostring(v)
end

-- The log (always on, for /cb report): what CritBurst saw and decided,
-- one line each, in a fixed-size ring. /cb trace additionally prints the
-- seconds before a death or a left-out hit in chat.
ns.traceOn = false
ns.logOn = true
local LOG = ns.NewRing(1500)
ns.log = LOG
local function Trace(fmt, ...)
    if not ns.logOn then return end
    local ok, s = pcall(string.format, fmt, ...)
    LOG.Push(GetTime(), ok and s or fmt)
end
ns.Trace = Trace

-- print what happened from 2 s before the death until now
local function PrintKillTrace(deathAt, why, what, span)
    if not ns.traceOn then return end
    if what then
        print(string.format("|cffff9a2eCritBurst trace|r (%s, at 0.00s)", why or "?"))
    else
        print(string.format("|cffff9a2eCritBurst kill trace|r (death seen by: %s)", why or "?"))
    end
    local n = 0
    LOG.Each(deathAt - (span or 2), function(at, text)
        print(string.format("  %+.2fs %s", at - deathAt, text))
        n = n + 1
    end)
    if n == 0 then print("  (nothing recorded)") end
end

------------------------------------------------------------------------
-- Animation
------------------------------------------------------------------------
local probe = UIParent:CreateFontString(nil, "OVERLAY")
local HAS_TEXTSCALE = probe.SetTextScale ~= nil
probe:Hide()

local PLATE_OFFSET = 30
local MAX_ACTIVE = 50
local FINISH_DUR, FINISH_FADE = 2.2, 0.6 -- killing blow: on screen 2.2 s, fading the last 0.6

local function SetTextScaleSafe(t, s)
    if HAS_TEXTSCALE then
        t.fs:SetTextScale(s)
    elseif abs(s - (t.lastS or 1)) > 0.05 then
        t.lastS = s
        t.fs:SetFont(t.fontPath, max(4, t.baseSize * s), t.flags)
    end
end

local function Animate(t, dt)
    local db = ns.db
    local a = t.age
    local p = a / t.dur
    local s, alpha = 1, 1
    local st = t.style

    if st == "fountain" then
        t.vy = t.vy - 320 * dt
        t.x = t.x + t.vx * dt
        t.y = t.y + t.vy * dt
        if a < 0.12 then s = 1.5 - 0.5 * (a / 0.12) end
    elseif st == "rise" then
        t.x = t.jx
        t.y = 100 * OutQuad(p)
        if a < 0.1 then s = 1.25 - 0.25 * (a / 0.1) end
    elseif st == "zoom" then
        if a < 0.12 then
            s = 0.3 + 1.0 * (a / 0.12)
        elseif a < 0.22 then
            s = 1.3 - 0.3 * ((a - 0.12) / 0.1)
        end
        t.x = t.jx
        t.y = 45 * p
    elseif st == "fall" then
        t.x = t.jx - 30 * p
        t.y = -120 * InQuad(p)
        if a < 0.1 then s = 1.3 - 0.3 * (a / 0.1) end
    elseif st == "miss" then
        t.x = t.jx
        t.y = 40 * p
        s = 1 - 0.25 * p
    elseif st == "crit" then
        local startS = t.big and 2.8 or 2.2
        local k = min(a / 0.15, 1)
        s = startS - (startS - 1) * OutQuad(k)
        if a < 0.15 then alpha = 0.35 + 0.65 * k end
        -- short pulse after the impact
        if a > 0.15 and a < 0.35 then
            s = s + 0.12 * math.sin((a - 0.15) / 0.2 * math.pi)
        end
        t.x = t.jx
        t.y = t.cy + 55 * OutQuad(max(0, (a - 0.45) / (t.dur - 0.45)))
        if db.critShake and a > 0.1 and a < 0.45 then
            local m = (1 - (a - 0.1) / 0.35) * (t.big and 9 or 5)
            t.x = t.x + (random() * 2 - 1) * m
            t.y = t.y + (random() * 2 - 1) * m
        end
    elseif st == "ko" then
        -- killing blow: slams in huge, overshoots, holds, then floats up
        if a < 0.16 then
            s = 3.4 - 2.2 * OutQuad(a / 0.16)
            alpha = 0.4 + 0.6 * (a / 0.16)
        elseif a < 0.36 then
            s = 1.2 + 0.18 * math.sin((a - 0.16) / 0.2 * math.pi)
        else
            s = 1.2
        end
        t.x = t.jx
        t.y = t.cy + 40 * InQuad(max(0, (a - 1.2) / (t.dur - 1.2)))
        if db.critShake and a > 0.12 and a < 0.6 then
            local m = (1 - (a - 0.12) / 0.48) * 13
            t.x = t.x + (random() * 2 - 1) * m
            t.y = t.y + (random() * 2 - 1) * m
        end
        -- the label pops in right after the impact
        local la = a - 0.14
        if la > 0 then
            local ls = la < 0.12 and (1.8 - 0.8 * OutQuad(la / 0.12)) or 1
            if HAS_TEXTSCALE then t.koLabel:SetTextScale(ls) end
            t.koLabel:SetAlpha(1)
            t.koSkull:SetAlpha(1)
        end
    end

    -- a merged hit pops a little
    if t.bump then
        if t.bump < 0.15 then
            s = s * (1.3 - 0.3 * (t.bump / 0.15))
            t.bump = t.bump + dt
        else
            t.bump = nil
        end
    end

    -- fade out over the last third; a finisher stays fully there until its
    -- last FINISH_FADE seconds
    local fadeAt = t.finished and (1 - FINISH_FADE / t.dur) or 0.65
    if p > fadeAt then alpha = alpha * (1 - (p - fadeAt) / (1 - fadeAt)) end
    t.fs:SetAlpha(max(0, alpha))
    if t.finished and p > fadeAt then
        t.koLabel:SetAlpha(max(0, alpha))
        t.koSkull:SetAlpha(max(0, alpha))
    end
    SetTextScaleSafe(t, s)

    if t.burstOn then
        local bk = min(a / 0.4, 1)
        if bk >= 1 then
            t.burst:Hide()
            t.burstOn = false
        else
            local size = (30 + (t.finished and 380 or t.big and 260 or 170) * OutQuad(bk)) * db.scale
            t.burst:SetSize(size, size)
            t.burst:SetAlpha(0.85 * (1 - bk))
            t.burst:SetRotation(a * (t.big and -4 or 2.5))
        end
    end
end

------------------------------------------------------------------------
-- Layers: a frame that owns a pool of animated numbers.
-- The game world uses one, the settings preview uses another.
------------------------------------------------------------------------
local Layer = {}
Layer.__index = Layer

function ns.NewLayer(parent)
    local root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints(parent)
    local L = setmetatable({ root = root, active = {}, pool = {}, critStack = 0, lastCrit = 0 }, Layer)
    root:SetScript("OnUpdate", ns.Guard(function(_, elapsed) L:Update(elapsed) end))
    return L
end

function Layer:NewText()
    local t = {}
    -- Each number sits in its own frame (holder) inside a clipping frame
    -- (clip) that is exactly as big as the fill of an invisible status bar
    -- (gate). A status bar may be given an amount the game hides from
    -- addons, so the game itself decides how full it is: empty below "Hide
    -- small numbers", full from there on. Empty fill = the number is cut
    -- away completely. See ns.HideIfBelow. CritBurst never reads the amount.
    local gate = CreateFrame("StatusBar", nil, self.root)
    gate:SetAllPoints(self.root)
    gate:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    gate:SetStatusBarColor(0, 0, 0, 0)
    gate:SetMinMaxValues(0, 1)
    gate:SetValue(1)
    gate:EnableMouse(false)
    local fill = gate:GetStatusBarTexture()
    local clip = CreateFrame("Frame", nil, self.root)
    if fill and clip.SetClipsChildren then
        clip:SetPoint("TOPLEFT", fill, "TOPLEFT")
        clip:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
        clip:SetClipsChildren(true)
        t.gate, t.clip = gate, clip
    end
    -- the number only moves into the clip while it's gated; anchored to the
    -- layer either way, so it never moves with the clip
    t.holder = CreateFrame("Frame", nil, self.root)
    t.holder:SetAllPoints(self.root)
    t.fs = t.holder:CreateFontString(nil, "OVERLAY")
    t.fs:SetShadowOffset(2, -2)
    t.fs:SetShadowColor(0, 0, 0, 0.9)
    t.burst = t.holder:CreateTexture(nil, "ARTWORK")
    t.burst:SetBlendMode("ADD")
    t.burst:SetPoint("CENTER", t.fs, "CENTER")
    t.burst:Hide()
    -- killing blow label under the number (see Layer:Finisher)
    t.koLabel = t.holder:CreateFontString(nil, "OVERLAY")
    t.koLabel:SetPoint("TOP", t.fs, "BOTTOM", 10, -2)
    t.koLabel:SetShadowOffset(2, -2)
    t.koLabel:SetShadowColor(0, 0, 0, 0.9)
    t.koLabel:Hide()
    t.koSkull = t.holder:CreateTexture(nil, "OVERLAY")
    t.koSkull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    t.koSkull:SetPoint("RIGHT", t.koLabel, "LEFT", -3, 0)
    t.koSkull:Hide()
    return t
end

function Layer:Release(i)
    local t = table.remove(self.active, i)
    if not t then return end
    t.fs:Hide()
    t.burst:Hide()
    t.koLabel:Hide()
    t.koSkull:Hide()
    t.finished = nil
    t.lastPX, t.lastPY = nil, nil
    t.anchor = nil
    t.mergeKey, t.sum, t.count, t.prefix, t.bump = nil, nil, nil, nil, nil
    if t.gated then -- out of the clip again for the next number
        t.holder:SetParent(self.root)
        t.gated = nil
    end
    self.pool[#self.pool + 1] = t
end

function Layer:Clear()
    for i = #self.active, 1, -1 do self:Release(i) end
end

function Layer:Acquire()
    if #self.active >= MAX_ACTIVE then
        -- make room: the oldest number, but never a killing blow finisher
        local idx = 1
        for i, a in ipairs(self.active) do
            if not a.finished then idx = i break end
        end
        self:Release(idx)
    end
    local t = table.remove(self.pool) or self:NewText()
    self.active[#self.active + 1] = t
    return t
end

function Layer:Center(dx, dy)
    return self.root:GetWidth() / 2 + dx, self.root:GetHeight() / 2 + dy
end

function Layer:Place(t)
    local fs = t.fs
    fs:ClearAllPoints()
    -- movement grows with the overall size, like the numbers do
    local sc = ns.db.scale
    local x, y = t.x * sc, t.y * sc
    if t.anchor then
        local okShown, shown = pcall(t.anchor.IsShown, t.anchor)
        if okShown and not issecret(shown) and shown then
            local ok = pcall(fs.SetPoint, fs, "CENTER", t.anchor, "CENTER", x, y + PLATE_OFFSET)
            if ok then
                -- remember where the nameplate is: when the mob dies and its
                -- nameplate goes, the number stays right there
                local px, py = self:PlatePoint(t.anchor)
                if px then t.lastPX, t.lastPY = px, py end
                return
            end
        end
        t.anchor = nil
        if t.lastPX then t.baseX, t.baseY = t.lastPX, t.lastPY end
    end
    fs:SetPoint("CENTER", self.root, "BOTTOMLEFT", t.baseX + x, t.baseY + y)
end

function Layer:Update(elapsed)
    for i = #self.active, 1, -1 do
        local t = self.active[i]
        t.age = t.age + elapsed
        if t.age >= t.dur then
            self:Release(i)
        else
            Animate(t, elapsed)
            self:Place(t)
        end
    end
end

-- Where a nameplate's numbers start, in this layer's coordinates (nil if
-- the game won't say)
function Layer:PlatePoint(plate)
    local ok, cx, cy = pcall(plate.GetCenter, plate)
    if not ok or issecret(cx) or not cx or issecret(cy) then return nil end
    local ok2, ps = pcall(plate.GetEffectiveScale, plate)
    if not ok2 or issecret(ps) or not ps then return nil end
    local s = ps / self.root:GetEffectiveScale()
    return cx * s, cy * s + PLATE_OFFSET
end

-- When a nameplate disappears, its numbers keep animating in place
function Layer:DetachPlate(plate)
    local px, py = self:PlatePoint(plate)
    for i = #self.active, 1, -1 do
        local t = self.active[i]
        if t.anchor == plate then
            px, py = px or t.lastPX, py or t.lastPY -- (where it was last seen)
            if px then
                t.anchor = nil
                t.baseX, t.baseY = px, py
            elseif t.finished then
                t.anchor = nil -- a finisher never just vanishes
            else
                self:Release(i)
            end
        end
    end
end

-- kind: hit | heal | miss | incoming
-- Add a hit to a number that is still fresh on the same spot ("1,240 (x5)")
local MERGE_WINDOW = 0.5
function Layer:Merge(key, amount)
    for i = #self.active, 1, -1 do
        local t = self.active[i]
        -- (a merged number lives at most 2s, else a steady stream of ticks
        -- would keep one number alive and falling forever)
        if t.mergeKey == key and t.age < MERGE_WINDOW and GetTime() - t.born < 2 then
            t.sum = t.sum + amount
            t.count = t.count + 1
            t.fs:SetText((t.prefix or "") .. FormatAmount(t.sum) .. " (x" .. t.count .. ")")
            t.age = min(t.age, 0.15)
            t.bump = 0
            if t.style == "fountain" then t.vy = max(t.vy, 60) end -- a little hop
            return t
        end
    end
    return false
end

function Layer:Spawn(kind, text, r, g, b, plate, fx, fy, crit, big, mergeKey, amount, prefix)
    local db = ns.db
    local t = self:Acquire()
    t.mergeKey, t.sum, t.count, t.prefix, t.bump = mergeKey, amount, 1, prefix, nil
    t.born = GetTime()
    t.age, t.x, t.y, t.lastS = 0, 0, 0, 1
    t.anchor = plate
    t.baseX, t.baseY = fx, fy
    t.jx = (random() - 0.5) * 40
    t.big = big
    t.burstOn = false

    local size, flags, dur = db.sizeNormal, "OUTLINE", 1.2
    if big then
        size, flags, dur = db.sizeCrit * 1.25, "THICKOUTLINE", 1.7
    elseif crit then
        size, flags, dur = db.sizeCrit, "THICKOUTLINE", 1.5
    elseif kind == "miss" then
        size, dur = db.sizeNormal * 0.78, 1.0
    elseif kind == "heal" then
        size, dur = db.sizeHeal, 1.3
    elseif kind == "incoming" then
        size, dur = db.sizeIncoming, 1.2
    end
    size = size * db.scale
    local fontPath = (kind == "miss") and GAME_FONT or ns.FontPath(db.font)
    t.baseSize, t.flags, t.fontPath, t.dur = size, flags, fontPath, dur

    local fs = t.fs
    -- a font this client doesn't have (e.g. Skurri on Asian clients): game font
    if fs:SetFont(t.fontPath, size, flags) == false then
        t.fontPath = GAME_FONT
        fs:SetFont(GAME_FONT, size, flags)
    end
    if HAS_TEXTSCALE then fs:SetTextScale(1) end
    fs:SetTextColor(r, g, b)
    fs:SetText(text) -- may be a secret value
    fs:SetAlpha(1)

    if crit or big then
        t.style = "crit"
        -- don't stack crits that land close together
        local now = GetTime()
        if now - self.lastCrit < 0.5 then self.critStack = (self.critStack + 1) % 4 else self.critStack = 0 end
        self.lastCrit = now
        t.cy = self.critStack * 28
        if db.critBurst then
            t.burst:SetTexture(big and "Interface\\Cooldown\\starburst" or "Interface\\Cooldown\\star4")
            t.burst:SetVertexColor(r, g, b)
            t.burst:SetSize(30, 30)
            t.burst:SetAlpha(0.85)
            t.burst:Show()
            t.burstOn = true
        end
    elseif kind == "incoming" then
        t.style = "fall"
    elseif kind == "heal" then
        t.style = "rise"
    elseif kind == "miss" then
        t.style = "miss"
    else
        t.style = db.style
        if t.style == "fountain" then
            t.vx = (random() - 0.5) * 150
            t.vy = 125 + random() * 50
        end
    end

    Animate(t, 0)
    self:Place(t)
    fs:Show()
    return t
end

-- Killing blow: this number (already showing) gets the big finish. It
-- starts over as a slam with a "K.O." label, a skull, a huge burst and a
-- strong shake. Works on hidden amounts too: only the animation changes.
local KO_COLOR = { 1, 0.82, 0.1 }
function Layer:Finisher(t)
    if t.finished then return end
    local db = ns.db
    t.finished = true
    t.style = "ko"
    t.age = 0
    t.dur = FINISH_DUR
    t.cy = 0
    t.mergeKey = nil -- no more hits added to it
    t.bump = nil
    t.big = true
    -- the mob is dead: stay where it died, not on its nameplate (which fades
    -- out and goes away while the finisher is still showing)
    if t.anchor then
        local px, py = self:PlatePoint(t.anchor)
        px, py = px or t.lastPX, py or t.lastPY
        if px then t.baseX, t.baseY = px, py end
        t.anchor = nil
    end
    local size = db.sizeCrit * 0.7 * db.scale
    if t.koLabel:SetFont(t.fontPath, size, "THICKOUTLINE") == false then
        t.koLabel:SetFont(GAME_FONT, size, "THICKOUTLINE")
    end
    t.koLabel:SetText("K.O.")
    t.koLabel:SetTextColor(KO_COLOR[1], KO_COLOR[2], KO_COLOR[3])
    t.koLabel:SetAlpha(0)
    if HAS_TEXTSCALE then t.koLabel:SetTextScale(1) end
    t.koLabel:Show()
    t.koSkull:SetSize(size * 0.9, size * 0.9)
    t.koSkull:SetAlpha(0)
    t.koSkull:Show()
    if db.critBurst then
        t.burst:SetTexture("Interface\\Cooldown\\starburst")
        t.burst:SetVertexColor(1, 0.55, 0.15)
        t.burst:SetSize(30, 30)
        t.burst:SetAlpha(0.85)
        t.burst:Show()
        t.burstOn = true
    end
    if not self.silent then ns.PlayHitSound(db.finisherSound, true) end
end

-- Killing blow without a number (the game didn't report the last hit):
-- the K.O. on its own, at x, y in this layer
function Layer:LoneFinisher(x, y)
    local t = self:Spawn("hit", "", KO_COLOR[1], KO_COLOR[2], KO_COLOR[3], nil, x, y, false, false)
    if t then self:Finisher(t) end
    return t
end

-- The world layer
ns.main = ns.NewLayer(UIParent)
ns.main.root:SetFrameStrata("HIGH")

local function WorldPositions()
    local L, pos = ns.main, ns.db.pos
    local tx, ty = L:Center(pos.target.x, pos.target.y)
    local ix, iy = L:Center(pos.incoming.x, pos.incoming.y)
    local hx, hy = L:Center(pos.heal.x, pos.heal.y)
    return { tx = tx, ty = ty, ix = ix, iy = iy, hx = hx, hy = hy }
end
ns.WorldPositions = WorldPositions

------------------------------------------------------------------------
-- Hidden amounts. WoW Forever often keeps the amounts on enemies secret:
-- an addon may show them but not read, compare or add them. The game's own
-- helpers can still: drop a 0, put "+" or "!" around the number, and turn a
-- number below a limit invisible through a step curve.
------------------------------------------------------------------------
local function HiddenText(amount, prefix, suffix)
    local su = C_StringUtil
    local s = amount
    -- A hidden 0 must become "": WoW Forever sends hits for 0 (e.g. the
    -- empty first part of Heroic Strike) that the Combat Log doesn't even
    -- list. So TruncateWhenZero comes first, even though it can't shorten
    -- big amounts. Blizzard's short format ("12.3K") only where it's missing.
    local done = false
    if su and su.TruncateWhenZero then
        local ok, v = pcall(su.TruncateWhenZero, amount)
        if ok and v ~= nil then s, done = v, true end
    end
    if not done then
        local ok, v = pcall(AbbreviateNumbers, amount)
        if ok and v ~= nil then s = v end
    end
    if su and su.WrapString and (prefix ~= "" or suffix ~= "") then
        local ok, v = pcall(su.WrapString, s, prefix, suffix)
        if ok and v ~= nil then s = v end
    end
    return s
end

-- A hidden amount below the limit: the number's gate (see Layer:NewText)
-- gets the range "limit-1 .. limit" and the amount itself. Amounts are whole
-- numbers, so the bar is empty (number cut away) or full (number shown).
-- (Up to 1.10.0 this went through the number's alpha, but WoW Forever
-- ignores hidden values there.) True if the game took the amount.
function ns.HideIfBelow(t, amount, minAmount)
    local gate = t.gate
    if not gate then return false end
    if not pcall(gate.SetMinMaxValues, gate, minAmount - 1, minAmount) then return false end
    local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
    local ok
    if interp ~= nil then ok = pcall(gate.SetValue, gate, amount, interp) end
    if not ok then ok = pcall(gate.SetValue, gate, amount) end
    if not ok then return false end -- the game refused it: the number stays visible
    t.holder:SetParent(t.clip)
    t.gated = true
    return true
end

------------------------------------------------------------------------
-- Emit: every number goes through here (world and settings preview),
-- so filters, colors, merging and sounds work the same everywhere.
--   side: "out" (on an enemy / your target), "in" (damage on you),
--         "self" (heals on you)
--   kind: "hit" | "heal" | "miss"
--   amount: number or secret value; for misses the text to show
------------------------------------------------------------------------
local C = ns.COLOR
function ns.Emit(L, side, kind, amount, crit, school, plate, pos, big, white)
    local db = ns.db
    local secret = issecret(amount)
    local logIt = L == ns.main and ns.logOn -- (not the settings preview)
    local shown = secret and "hidden amount" or tostring(amount)

    -- filters
    if kind == "miss" then
        if not db.misses then return end
    else
        if kind == "heal" and not db.heals then
            if logIt then Trace("NOT SHOWN: heal %s (heals on you are off)", shown) end
            return
        end
        if side == "in" and not db.incoming then
            if logIt then Trace("NOT SHOWN: damage on you %s (damage taken is off)", shown) end
            return
        end
        if not secret and db.minAmount > 0 and amount < db.minAmount then
            if side == "out" and not L.silent then
                ns.smartStats.belowMin = (ns.smartStats.belowMin or 0) + 1
            end
            if logIt then Trace("NOT SHOWN: %s is below 'Hide small numbers' (%d)", shown, db.minAmount) end
            return
        end
        if side == "out" and kind == "hit" and db.critsOnly and not crit and not big then
            if logIt then Trace("NOT SHOWN: %s is no crit ('Only crits' is on)", shown) end
            return
        end
    end

    -- where
    local x, y = pos.tx, pos.ty
    if side == "in" then x, y = pos.ix, pos.iy
    elseif side == "self" then x, y = pos.hx, pos.hy end

    -- color
    local r, g, b
    local ck -- which color it got (for the log)
    if kind == "miss" then
        r, g, b = C.miss[1], C.miss[2], C.miss[3]
        ck = "miss"
    elseif kind == "heal" then
        r, g, b = C.heal[1], C.heal[2], C.heal[3]
        ck = "heal"
    elseif side == "in" then
        r, g, b = C.incoming[1], C.incoming[2], C.incoming[3]
        ck = "incoming"
    elseif big then
        r, g, b = C.mega[1], C.mega[2], C.mega[3]
        ck = "mega hit"
    elseif side == "out" and kind == "hit" and not crit and db.splitWhite and white ~= nil then
        -- own colors for auto attacks and abilities (crits and mega hits keep theirs).
        -- With school colors on, spells and procs of a magic school keep that color.
        local sr, sg, sb, plain = SchoolColor(school)
        if white then
            r, g, b = C.white[1], C.white[2], C.white[3]
            ck = "auto attack"
        elseif plain or not db.schoolColors then
            r, g, b = C.ability[1], C.ability[2], C.ability[3]
            ck = "ability"
        else
            r, g, b = sr, sg, sb
            ck = "school " .. Show(school)
        end
    else
        local plain
        r, g, b, plain = SchoolColor(school)
        ck = plain and "normal" or ("school " .. Show(school))
        if crit then
            if plain then
                r, g, b = C.crit[1], C.crit[2], C.crit[3]
                ck = "crit"
            else -- spell crits keep their school, a bit brighter
                r, g, b = min(1, r + 0.15), min(1, g + 0.15), min(1, b + 0.15)
                ck = "crit, school " .. Show(school)
            end
        end
        if side == "out" and kind == "hit" and not crit and db.splitWhite and white == nil then
            ck = ck .. ", not known if auto attack"
        end
    end

    -- text
    local spawnKind = kind
    if side == "in" and kind == "hit" then spawnKind = "incoming" end
    if kind == "miss" then
        if logIt then Trace("SHOWN: %s text", Show(amount)) end
        L:Spawn("miss", amount, r, g, b, plate, x, y, false, false)
        return
    end
    local prefix = (kind == "heal") and "+" or (side == "in" and "-" or "")
    local text
    if secret then
        text = HiddenText(amount, prefix, crit and "!" or "")
        if side == "out" then ns.smartStats.hiddenAmounts = (ns.smartStats.hiddenAmounts or 0) + 1 end
    else
        text = prefix .. FormatAmount(amount) .. (crit and "!" or "")
    end

    -- merge rapid hits (never crits or mega hits)
    local mergeKey
    if db.merge and not secret and not crit and not big then
        mergeKey = tostring(plate or "fixed") .. side .. kind
        local merged = L:Merge(mergeKey, amount)
        if merged then
            if logIt then Trace("SHOWN: %s, added to the number before ('Add up rapid hits')", shown) end
            return merged
        end
    end
    if logIt then
        Trace("SHOWN: %s%s%s on %s (color: %s%s)", prefix, shown, crit and " crit" or "", side == "out" and
            (plate and "nameplate" or "fixed spot") or (side == "in" and "you (damage taken)" or "you (heal)"),
            ck or "?", big and ", mega hit" or "")
    end

    local t = L:Spawn(spawnKind, text, r, g, b, plate, x, y, (side == "out" or side == "self") and crit or false, big,
        mergeKey, (not secret) and amount or nil, prefix)
    -- a hidden amount below "Hide small numbers" (or a hidden 0): the game
    -- itself turns it invisible
    if secret and t then ns.HideIfBelow(t, amount, max(1, db.minAmount)) end

    -- sounds for hits in the world and "Test in world" (not the settings
    -- preview or the sample numbers while moving positions)
    if side == "out" and kind == "hit" and not L.silent then
        if big then ns.PlayHitSound(db.megaSound, false, true)
        elseif crit then ns.PlayHitSound(db.critSound) end
    end
    return t
end

------------------------------------------------------------------------
-- Demo sequence (used by the settings preview and "Test in world")
-- pos = { tx, ty = target, ix, iy = incoming, hx, hy = own heals }
------------------------------------------------------------------------
function ns.PlayDemo(L, plate, pos)
    local seq = {
        { 0.00, "out",  "hit",  847,  false, 1, nil, nil, true },  -- an auto attack
        { 0.15, "out",  "hit",  312,  false, 4 },
        { 0.30, "out",  "hit",  455,  false, 16, nil, nil, false },
        { 0.40, "out",  "hit",  1066, false, 1, nil, nil, false }, -- an ability
        { 0.55, "out",  "hit",  1694, true,  1 },
        { 0.80, "out",  "hit",  203,  false, 32 },
        { 0.95, "out",  "miss", MISS_TEXT.DODGE },
        { 1.10, "self", "heal", 520,  false },
        { 1.30, "out",  "hit",  2240, true,  4 },
        { 1.70, "out",  "hit",  5873, true,  1, true },
        { 2.00, "in",   "hit",  366,  false, 1 },
        { 2.20, "out",  "hit",  598,  false, 8 },
        { 2.60, "out",  "hit",  3127, true,  1, false, true }, -- the killing blow
    }
    for _, e in ipairs(seq) do
        C_Timer.After(e[1], function()
            local big = e[7] and ns.db.bigHits or false
            local t = ns.Emit(L, e[2], e[3], e[4], e[5], e[6], plate, pos, big, e[9])
            if e[8] and t and ns.db.finisher then L:Finisher(t) end
        end)
    end
end

-- just the killing blow (the preview's "Finisher" button)
function ns.PlayFinisher(L, pos)
    local t = ns.Emit(L, "out", "hit", math.random(2400, 3600), true, 1, nil, pos, false)
    if t then L:Finisher(t) end
    return t
end

function ns.PlayWorldDemo()
    ns.PlayDemo(ns.main, PlateFor("target"), WorldPositions())
end

------------------------------------------------------------------------
-- Smart filter: which hits on an enemy are yours?
--
-- UNIT_COMBAT says what a unit took, never who did it. But the Combat Log
-- tab, on its default "My actions" filter, makes one line for each damage
-- or heal YOU do (also dot/hot ticks; no misses, casts, auras or pet hits).
-- Addons can't read those lines (the text is hidden), but
-- COMBAT_LOG_MESSAGE still fires for each one, in the same frame as the
-- hit. So a hit on an enemy only counts as yours if one of your lines came
-- with it. Auto attacks are different: PLAYER_SWING vouches for one
-- physical hit or miss on your target.
-- Idea from BattleText Forever (MIT, severd8); this is a much smaller take.
------------------------------------------------------------------------
local LINE_BEFORE = 0.2  -- a line this long before a hit can be its own (spells, ticks)
local LINE_AFTER  = 0.12 -- ... or this long after it (the line came a frame late)
local FLUSH_DELAY = 0.15 -- hits whose line hasn't come yet wait this long for it
local LATE_WAIT   = 0.3  -- ... and, still without one, this much longer for a late line
local LATE_AFTER  = 0.5  -- (then a line may come this long after the hit)
local MELEE_TRAIL = 2.0  -- melee hits (white hits, Sinister Strike...) land with the
                         -- animation, up to this long after their line
local MELEE_RECENT = 4   -- you count as "in melee" this long after your last melee swing
local CAST_TRAVEL = 1.5  -- a bolt (Fireball, Frostbolt...) lands up to this long after its cast
local credits = {}         -- one per "My actions" line: { at, swing, act, heal }
local swings = {}          -- PLAYER_SWING: { at, ranged }
local swingFrameAt, swingFrameN = nil, 0 -- swings in the current frame
local lastMeleeSwingAt, lastRangedSwingAt = nil, nil
local lastHelpfulCastAt = nil -- your last heal / HoT cast
local lastActAt = nil      -- your last swing or cast (are you fighting?)
local swingSeen = false    -- has PLAYER_SWING ever fired this session?
local healMarkAt, healMarkN = nil, 0 -- heal lines still to come in this frame
local pending, flushQueued = {}, false
local lastAttackCastAt = nil -- your last cast in a fight (a miss in its frame is its miss)
local deathFrameAt = nil   -- the frame your target (or a mob with your number) last died in
ns.linesSeen = false
ns.linesDry = false        -- lines stopped while you fight: solo fallback is on
ns.smartStats = { lines = 0, lastLineAt = nil, shown = 0, dropped = 0, dryDrops = 0 }

-- The filter is always on, solo and in groups. (Kept as a function for the
-- options page.)
local function UsesLines()
    return ns.db ~= nil
end
ns.UsesLines = UsesLines

local function PruneCredits(now)
    while credits[1] and (now - credits[1].at > MELEE_TRAIL + 0.5 or #credits > 40) do table.remove(credits, 1) end
end

-- Keep the Combat Log lines coming even while its window is hidden
-- (Blizzard's combat log turns them off when its tab is hidden)
function ns.KeepLogFlowing()
    if not UsesLines() then return end
    if C_CombatLog and C_CombatLog.SetFilteredEventsEnabled then
        pcall(C_CombatLog.SetFilteredEventsEnabled, true)
    end
end

-- The game turns the lines off whenever the Combat Log tab gets hidden
-- (seen in game: on before the tab was shown, off right after switching
-- back). Up to 1.14.0 CritBurst only turned them on again every 3 s, so
-- every switch of chat tabs lost up to 3 s of your hits. Now: right after
-- the game turns them off, they go back on (next frame, outside the
-- game's own code, so nothing gets tainted).
local reenableQueued = false
local function ReenableSoon(why)
    if reenableQueued then return end
    reenableQueued = true
    C_Timer.After(0, function()
        reenableQueued = false
        if not ns.db or not UsesLines() then return end
        ns.KeepLogFlowing()
        local st = ns.smartStats
        if st then st.reenabled = (st.reenabled or 0) + 1 end
        Dbg("the game turned the Combat Log lines off (" .. why .. "): on again")
        Trace("the game turned the Combat Log lines off (%s): on again", why)
    end)
end
ns.ReenableSoon = ReenableSoon

if hooksecurefunc and C_CombatLog and C_CombatLog.SetFilteredEventsEnabled then
    pcall(hooksecurefunc, C_CombatLog, "SetFilteredEventsEnabled", function(on)
        if not on then ReenableSoon("turned off") end
    end)
end

-- (the Combat Log frame may only exist once Blizzard_CombatLog is loaded)
local hookedLogFrame = nil
function ns.HookLogFrame()
    local cl = rawget(_G, "COMBATLOG")
    if type(cl) ~= "table" or not cl.HookScript or hookedLogFrame == cl then return end
    if pcall(cl.HookScript, cl, "OnHide", function() ReenableSoon("Combat Log tab hidden") end) then
        hookedLogFrame = cl
    end
end

-- spell state checks: the C_Spell versions first, the old globals as fallback
local function SpellFlag(cfn, gfn, id)
    local f = (C_Spell and C_Spell[cfn]) or _G[gfn]
    if not f then return false end
    local ok, v = pcall(f, id)
    return ok and not issecret(v) and v and true or false
end

local function MeleeAutoOn()
    return SpellFlag("IsCurrentSpell", "IsCurrentSpell", 6603) -- Auto Attack
end

-- Is any auto attack (melee, auto shot or wand) running?
local function AutoAttacking()
    return MeleeAutoOn()
        or SpellFlag("IsAutoRepeatSpell", "IsAutoRepeatSpell", 75)   -- Auto Shot
        or SpellFlag("IsAutoRepeatSpell", "IsAutoRepeatSpell", 5019) -- Shoot (wand)
end

local playerClass
local function PlayerClass()
    if playerClass == nil then
        local ok, _, cls = pcall(UnitClass, "player")
        playerClass = ok and not issecret(cls) and cls or false
    end
    return playerClass
end

local function IsHunter() return PlayerClass() == "HUNTER" end

-- classes without melee specials: their lines never vouch for a late hit
local SPELL_ONLY = { MAGE = true, WARLOCK = true, PRIEST = true }

-- Are you fighting in melee (or as a hunter at range) right now? Only then
-- may an older line of yours vouch for a physical hit that lands late. A
-- caster's leftover line (an AoE spell, a hit on another mob) must not
-- vouch for a warrior's hit on your target.
local function InWeaponFight(now)
    -- no PLAYER_SWING yet this session (an opener from stealth may come
    -- before the first swing). Not for mages, warlocks and priests: up to
    -- 1.14.6 a stranger's white hit on your target took the leftover line
    -- of your Frost Nova or Arcane Explosion and showed as yours.
    if not swingSeen then return MeleeAutoOn() or not SPELL_ONLY[PlayerClass()] end
    if lastMeleeSwingAt and now - lastMeleeSwingAt < MELEE_RECENT then return true end
    if IsHunter() and lastRangedSwingAt and now - lastRangedSwingAt < MELEE_RECENT then return true end
    return MeleeAutoOn()
end

-- One swing makes one line. In a frame with S swings, S of its lines are
-- the swings' own, the others are free: a poison or weapon proc landing
-- with the swing makes a line of its own in the same frame. All lines of a
-- frame look the same, so only the count matters, not which one it is
-- (and the order of swing and line within a frame doesn't matter either).
-- Before 1.12.0 every line in a swing's frame counted as the swing's, so a
-- poison proc on a white hit found no line and was left out.
-- A swing used up together with its line is done: the frame's lines that
-- come after it are free again (Cleave: one swing, a line for each mob it
-- hits; before 1.14.6 the second mob's line was taken for the used-up
-- swing's, so your Cleave hit on that mob was left out).
local function SwingLineUsed(at)
    if swingFrameAt == at and swingFrameN > 0 then swingFrameN = swingFrameN - 1 end
end

-- One cast, one line of its own ("spell"): the ability's. Other lines of
-- that frame are its procs (a poison on Backstab). Before 1.14.7 nothing
-- told them apart, so a white hit could take the poison's line.
local castFrameAt, castFrameN = nil, 0
local function MarkSpellLines(now)
    local n = (castFrameAt == now) and castFrameN or 0
    for _, c in ipairs(credits) do
        if c.at == now and not c.heal then
            if c.spell then n = n - 1 end
        end
    end
    for _, c in ipairs(credits) do
        if n <= 0 then break end
        if c.at == now and not c.heal and not c.spell then c.spell, n = true, n - 1 end
    end
end

local function MarkSwingLines(now)
    local n = (swingFrameAt == now) and swingFrameN or 0
    for _, c in ipairs(credits) do
        if c.at == now and not c.heal then
            if n > 0 then
                c.swing, n = true, n - 1
            else
                c.swing = nil
            end
        end
    end
end

------------------------------------------------------------------------
-- Are the lines really coming? Every attack spell of yours that hits makes
-- a line in the same moment. If most of your recent attack casts got none,
-- the Combat Log isn't running for addons (WoW Forever starts it only once
-- its tab has been shown after login). A few lines may still come, so this
-- catches what the "no lines at all" check below can't.
------------------------------------------------------------------------
local castWatch = {}     -- recent attack casts: { at, lined }
local castHistory = {}   -- last results: true (had a line) / false
local CAST_LINE_WINDOW = 0.35
ns.linesThin = false

local function IsHarmful(spellID)
    if issecret(spellID) or not spellID then return nil end
    -- (C_Spell.IsSpellHarmful is in the Forever 1.60.1 API dump)
    if C_Spell and C_Spell.IsSpellHarmful then
        local ok, h = pcall(C_Spell.IsSpellHarmful, spellID)
        if ok and not issecret(h) and h ~= nil then return h and true or false end
    end
    return nil -- the game won't say: not counted
end

-- a line came: it belongs to the oldest attack cast of the last moment without one
local function CastLineSeen(now)
    for _, c in ipairs(castWatch) do
        if not c.lined and now - c.at <= CAST_LINE_WINDOW then c.lined = true return end
    end
end

local function SettleCasts(now)
    local st = ns.smartStats
    while castWatch[1] and now - castWatch[1].at > CAST_LINE_WINDOW do
        local c = table.remove(castWatch, 1)
        castHistory[#castHistory + 1] = c.lined
        if #castHistory > 12 then table.remove(castHistory, 1) end
        if c.lined then st.castsLined = (st.castsLined or 0) + 1 else st.castsUnlined = (st.castsUnlined or 0) + 1 end
    end
    if #castHistory < 10 then return end
    local n = 0
    for _, v in ipairs(castHistory) do if v then n = n + 1 end end
    -- (a dodged or missed attack makes no line either: so only "most of them")
    if not ns.linesThin and n <= 3 then
        ns.linesThin = true
        Dbg("most of your attack casts got no Combat Log line: lines aren't running")
        Trace("WARNING: most of your attack casts got no Combat Log line: lines aren't running")
        if not st.thinWarned then
            st.thinWarned = true
            ns.Print("Your attacks make (almost) no Combat Log lines, so CritBurst leaves many of your hits out "
                .. "(spells, poisons, procs). Click the |cffffd200Combat Log|r chat tab once (then back), "
                .. "or type |cffffd200/cb start|r.")
        end
    elseif n >= 7 then
        if ns.linesThin then Dbg("Combat Log lines come with your attacks again") end
        ns.linesThin = false
    end
end

local function WatchCast(spellID, now)
    if IsHarmful(spellID) ~= true then return end
    if not SafeCanAttack("target") then return end
    local c = { at = now, lined = false }
    -- its line may have come already in this frame
    for _, cr in ipairs(credits) do if cr.at == now then c.lined = true break end end
    castWatch[#castWatch + 1] = c
    C_Timer.After(CAST_LINE_WINDOW + 0.05, function() SettleCasts(GetTime()) end)
end

local function OnCombatLogLine(order)
    -- old lines replayed when the window refills aren't news
    local oldest = Enum and Enum.CombatLogMessageOrder and Enum.CombatLogMessageOrder.Oldest
    if oldest ~= nil and not issecret(order) and order ~= nil and order == oldest then return end
    local now = GetTime()
    local st = ns.smartStats
    st.lines, st.lastLineAt, st.dryDrops = st.lines + 1, now, 0
    if not ns.linesSeen or ns.linesDry then
        if ns.linesDry then
            Dbg("Combat Log lines are coming again: smart filter back on")
            Trace("Combat Log lines are coming again: smart filter back on")
        end
        if ns.linesDry and st.warned then
            ns.Print("Combat Log lines are back: only your own hits are shown again.")
            st.warned = false
        end
        ns.linesSeen, ns.linesDry = true, false
    end
    PruneCredits(now)
    -- act: you swung or cast in this very frame, or your auto attack is on
    -- (the line of an attack of yours, not of a dot ticking on some other mob)
    -- (auto attack running only counts when the game never sent PLAYER_SWING:
    -- with swings, those vouch for white hits more precisely)
    local act = (lastActAt == now) or (not swingSeen and AutoAttacking())
    -- a heal of yours landed in this frame before its line: this is its line
    local heal
    if healMarkAt == now and healMarkN > 0 then
        heal, healMarkN = true, healMarkN - 1
    end
    -- cast: a cast of yours shortly before (the line of a bolt that just
    -- landed). Only for the K.O. fallback, never to vouch for a hit.
    local cast = lastAttackCastAt and now - lastAttackCastAt <= CAST_TRAVEL or nil
    -- kill: this line came in the moment of a death (the killing blow's)
    local kill = deathFrameAt == now or nil
    credits[#credits + 1] = { at = now, act = act or nil, heal = heal, cast = cast, kill = kill }
    MarkSpellLines(now)
    MarkSwingLines(now)
    if not heal then
        CastLineSeen(now)
        -- a hit from this very frame that's waiting for its line gets it
        -- now, before an older waiting hit (a pet's, someone else's) can
        if ns.MatchPendingFrame then ns.MatchPendingFrame(now) end
    end
    Trace("line%s%s", act and " (act)" or "", heal and " (heal)" or "")
end

local function OnSwing(swingType)
    local now = GetTime()
    -- (kept as long as a hit that landed within MELEE_TRAIL may still be
    -- waiting for it: up to 1.14.6 a new swing threw out the swing of a
    -- hit that landed 1.9 s after it while that hit waited, and it was left out)
    while swings[1] and (now - swings[1].at > MELEE_TRAIL + FLUSH_DELAY + LATE_WAIT or #swings >= 8) do
        table.remove(swings, 1)
    end
    local ranged = not issecret(swingType) and swingType ~= nil and Enum and Enum.PlayerSwingType
        and swingType == Enum.PlayerSwingType.Ranged or false
    swings[#swings + 1] = { at = now, ranged = ranged }
    swingSeen = true
    lastActAt = now
    if ranged then lastRangedSwingAt = now else lastMeleeSwingAt = now end
    for _, c in ipairs(credits) do if c.at == now then c.act = true end end
    -- this swing's line may have come already in this frame, or comes right behind it
    if swingFrameAt == now then swingFrameN = swingFrameN + 1 else swingFrameAt, swingFrameN = now, 1 end
    MarkSwingLines(now)
    Trace("swing%s", ranged and " (ranged)" or "")
end

local function IsHelpful(spellID)
    if issecret(spellID) or not spellID then return false end
    if C_Spell and C_Spell.IsSpellHelpful then
        local ok, h = pcall(C_Spell.IsSpellHelpful, spellID)
        if ok and not issecret(h) and h then return true end
    end
    if IsHelpfulSpell then
        local name
        if C_Spell and C_Spell.GetSpellName then
            local ok, n = pcall(C_Spell.GetSpellName, spellID)
            if ok then name = n end
        elseif GetSpellInfo then
            local ok, n = pcall(GetSpellInfo, spellID)
            if ok then name = n end
        end
        if not issecret(name) and name then
            local ok2, h = pcall(IsHelpfulSpell, name)
            if ok2 and not issecret(h) and h then return true end
        end
    end
    return false
end

local function OnCast(spellID)
    local now = GetTime()
    if IsHelpful(spellID) then lastHelpfulCastAt = now end
    -- Mining, Skinning, mounting, a buff out of combat: no attack of yours,
    -- so it must not count as fighting (that caused false "no lines" warnings)
    if not PlayerInCombat() and not SafeCanAttack("target") then return end
    lastActAt = now
    lastAttackCastAt = now
    -- the cast can come after its line in the same frame
    for _, c in ipairs(credits) do if c.at == now then c.act = true end end
    if castFrameAt == now then castFrameN = castFrameN + 1 else castFrameAt, castFrameN = now, 1 end
    MarkSpellLines(now)
    if PlayerInCombat() then WatchCast(spellID, now) end
end

-- A heal of yours (on you, a group member or your target) makes a line too,
-- and a hit must not take that line. One heal uses up one line of this
-- frame (or the next one to come in it). Only if you've cast a heal lately:
-- a warrior healed by a potion or a healer has no such line, and his hit
-- landing in that moment keeps its own line.
local function MarkHealLine()
    local now = GetTime()
    if not lastHelpfulCastAt or now - lastHelpfulCastAt > 30 then return end
    for _, c in ipairs(credits) do
        if c.at == now and not c.heal then
            c.heal = true
            return
        end
    end
    if healMarkAt ~= now then healMarkAt, healMarkN = now, 0 end
    healMarkN = healMarkN + 1
end

-- a line close to the hit (a spell, a tick, an instant attack)
local matchAge = nil -- how old the line or swing a hit just took was (for the trace)
local matchWhite = false -- ... and whether it was a swing's (an auto attack)

local function TakeLine(at, physical, after, exactOnly, offTarget)
    after = after or LINE_AFTER
    -- a hit on a mob that isn't your target (mode "all enemies"): your
    -- swings only go at your target, and your AoE makes its line right with
    -- the hit. So no swing's line and no line from before: an older line of
    -- yours is far more likely to be taken by someone else's hit nearby.
    local before = LINE_BEFORE
    if offTarget then physical, before = false, 0 end
    -- Which line, if several fit:
    -- 1. one from the hit's own frame (a tick, an instant spell): free
    --    lines first, a swing's line only for a physical hit;
    -- 2. a physical hit: a swing's line (the white hit landing with its
    --    animation), so the free lines stay for the procs that came with it;
    -- 3. any free line (a proc, a spell).
    -- A swing's line taken goes with its swing: one swing, one number.
    local sameFree, sameSwing, swingLine, free
    for i, c in ipairs(credits) do
        -- (a line from after the hit that came with a death is the killing
        -- blow's, whose hit the game may not report: an earlier hit of
        -- someone else must not take it, 1.14.7)
        if c.at >= at - before and c.at <= at + after and not c.heal
                and (not exactOnly or c.at == at) and not (c.kill and c.at > at) then
            if c.at == at then
                if not c.swing then sameFree = sameFree or i
                elseif physical then sameSwing = sameSwing or i end
            elseif c.swing then
                if physical then swingLine = swingLine or i end
            else
                free = free or i
            end
        end
    end
    local pick = sameFree or sameSwing or swingLine or free
    if not pick then return false end
    local c = table.remove(credits, pick)
    matchAge, matchWhite = at - c.at, c.swing and true or false
    if c.swing then
        SwingLineUsed(c.at)
        for j, sw in ipairs(swings) do
            if sw.at == c.at then table.remove(swings, j) break end
        end
    end
    return true
end

-- an older line for a melee hit that lands with its animation
-- (only a line that came with a swing or cast of yours: a line of a dot of
-- yours ticking on another mob must not vouch for someone's hit on your target)
local function TakeMeleeLine(at, noSwing)
    if not InWeaponFight(at) then return false end
    for i, c in ipairs(credits) do
        if c.act and not c.heal and not (noSwing and c.swing) and c.at <= at and at - c.at <= MELEE_TRAIL then
            matchAge, matchWhite = at - c.at, c.swing and true or false
            table.remove(credits, i)
            return true
        end
    end
    return false
end

-- A hunter's shot that matched its own line (it comes when the shot lands)
-- uses up its Auto Shot swing too: before 1.14.7 that swing stayed and the
-- pet's next hit took it. (Unconfirmed in game: if the line came with the
-- swing instead, the shot never matches a line of its very moment.)
local function DropRangedSwing(at)
    for i, sw in ipairs(swings) do
        if sw.ranged and sw.at <= at and at - sw.at <= 1.0 then
            table.remove(swings, i)
            return
        end
    end
end

-- (a wand shot isn't physical: only melee swings, and a hunter's shots)
-- hidden: the hit's amount is secret (see below)
local function TakeSwing(at, window, hidden)
    window = window or MELEE_TRAIL
    for i, sw in ipairs(swings) do
        local t = sw.at
        if t <= at and at - t <= window and (not sw.ranged or IsHunter()) then
            matchAge, matchWhite = at - t, true
            table.remove(swings, i)
            if hidden and lastAttackCastAt == t then
                -- A "next swing" ability (Heroic Strike, Cleave, Maul, Raptor
                -- Strike) with hidden amounts: the game sends cast, swing, ONE
                -- line and TWO hits in one frame, an empty first part (0) and
                -- the real hit. A readable 0 is dropped before matching, a
                -- hidden one can't be: the swing vouches for one part, its
                -- line stays free for the other (the 0 shows as nothing).
                -- Up to 1.15.0 the 0 took both and the real hit was left out
                -- (seen in Can's /cb report).
                SwingLineUsed(t)
                for _, c in ipairs(credits) do
                    if c.swing and c.at == t then c.swing = nil break end
                end
                return true
            end
            for j, c in ipairs(credits) do -- its line is used up with it
                if c.swing and c.at == t then
                    table.remove(credits, j)
                    SwingLineUsed(t)
                    break
                end
            end
            return true
        end
    end
    return false
end

-- A weapon hit on your target that had no line of its very moment: it's
-- the hit of one of your swings or melee specials from up to 2 s before
-- (seen in game: white hits 1-2 s after their swing). Which one doesn't
-- matter for the number, only that every hit finds one: so the OLDEST one
-- left goes first (a swing or a special's line, whichever is older). Up to
-- 1.14.6 a hit took the newest one near it, the older one ran out of time
-- unused, and the hit that needed the newer one was left out (1.14.7).
-- (A proc's line, in a swing's frame without a cast, stays for the proc.)
local function TakeOldestWeapon(at)
    local si, st
    for _, sw in ipairs(swings) do
        if sw.at <= at and at - sw.at <= MELEE_TRAIL and (not sw.ranged or IsHunter()) then si, st = true, sw.at break end
    end
    local li, lt
    if InWeaponFight(at) then
        for i, c in ipairs(credits) do
            if c.spell and c.act and not c.heal and not c.swing and c.at <= at and at - c.at <= MELEE_TRAIL then
                li, lt = i, c.at
                break
            end
        end
    end
    if si and (not li or st <= lt) then return TakeSwing(at), "late swing" end
    if li then
        local c = table.remove(credits, li)
        matchAge, matchWhite = at - c.at, false
        return true, "late line"
    end
    return false
end

-- h.stage: nil when the hit lands, 1 after FLUSH_DELAY, 2 after LATE_WAIT more.
-- Only the exact matches are tried when it lands: a line or swing right with
-- it. The late ones (an older swing or line) wait for stage 1, so a hit
-- whose own line comes right behind it (seen in game, same frame) gets
-- that line and doesn't use up an older swing another hit still needs.
local function IsMineInner(h)
    local weapon = h.physical and h.kind ~= "heal"
    -- a dodge, parry or miss in the very frame of one of your casts is that
    -- ability's (Bloodthirst dodged): it has no line, and it must not use
    -- up a swing (seen in game: the white hit of that swing was left out)
    if h.kind == "miss" and lastAttackCastAt and math.abs(h.at - lastAttackCastAt) < 0.02 then
        return true, "miss of your cast"
    end
    -- any other miss is a swing's (a miss makes no line, so it must never
    -- take one: that line belongs to a hit)
    if h.kind == "miss" then
        if not weapon or not h.onTarget then return false end
        if TakeSwing(h.at, h.stage and MELEE_TRAIL or 0) then return true, "swing" end
        return false
    end
    -- a white hit in the very frame of one of your swings takes that swing
    -- first, so it doesn't use up the line of a special attack landing
    -- right after it (which then would have none left). Only the same
    -- frame: a bleed tick (Rend, Rake) a moment after a swing must keep to
    -- its own line and leave the swing to the white hit still to land.
    if weapon and h.onTarget and TakeSwing(h.at, 0, issecret(h.amount)) then return true, "swing" end
    -- a line right with the hit (spells, ticks, procs); at stage 2 also a
    -- line that came late
    -- (when it lands: only a line from its very frame; one from a moment
    -- before may be a swing's or another hit's, so that waits for stage 1,
    -- by when the hit's own line, often right behind it, is there too)
    if weapon and h.onTarget and h.stage then
        local ok, how = TakeOldestWeapon(h.at)
        if ok then return true, how end
    end
    if TakeLine(h.at, h.physical, h.stage == 2 and LATE_AFTER or nil, not h.stage, not h.onTarget) then
        if weapon and h.onTarget and not h.stage and IsHunter() then DropRangedSwing(h.at) end
        return true, "line"
    end
    if not h.stage then return false end
    -- the late matches below are only for your target: on other mobs
    -- (mode "all enemies") they'd mostly catch other players' hits
    if not h.onTarget then return false end
    if weapon then
        -- a swing: auto attacks only ever go at your target
        if h.onTarget and TakeSwing(h.at) then return true, "late swing" end
        -- a melee special (Sinister Strike, Heroic Strike...) lands with its
        -- animation, well after its line
        if TakeMeleeLine(h.at) then return true, "late line" end
    elseif h.kind ~= "heal" and h.onTarget then
        -- a poison or weapon proc (Instant Poison, Seal, Flametongue...) on
        -- a melee special lands with that special's animation, too. Only on
        -- your target, only while you fight in melee, and never with the
        -- line of a swing.
        if TakeMeleeLine(h.at, true) then return true, "late proc line" end
    end
    return false
end

local function IsMine(h)
    matchAge, matchWhite = nil, false
    local mine, how = IsMineInner(h)
    -- an auto attack (a swing or a swing's line) or an ability (for the colors)
    if mine and h.kind == "hit" then h.white = matchWhite end
    if ns.logOn then
        local amt = (not issecret(h.amount) and h.amount ~= nil) and tostring(h.amount) or "hidden"
        Trace("hit %s on %s, %s%s: %s", amt, Show(h.unit), h.physical and "physical" or "magic",
            h.silent and " (other mob, mode 'your target': only uses up the line)" or "",
            mine and string.format("YOURS (%s, %+.2fs)", how, matchAge or 0)
                or (h.stage and "still no line of yours" or "no line of yours yet, waiting"))
    end
    return mine
end

-- If the lines stop (Combat Log filter changed, or the game turned them
-- off) don't hide everything: after a run of your fighting with no line at
-- all, solo hits on your target are shown unfiltered until lines come again
-- (solo they can hardly be anyone else's). In a group nothing is shown on
-- enemies meanwhile, because there they would be everyone's.
local DRY_DROPS   = 12 -- dropped hits in a row ...
local DRY_SECONDS = 15 -- ... with no line at all for this long, while you fight
local function NoteDrop(h)
    local st, now = ns.smartStats, GetTime()
    st.dropped = st.dropped + 1
    st.dryDrops = st.dryDrops + 1
    if h and h.physical then
        st.droppedPhys = (st.droppedPhys or 0) + 1
    else
        st.droppedMagic = (st.droppedMagic or 0) + 1
    end
    Trace("NOT SHOWN (left out): hit %s on %s (%s): no Combat Log line or swing of yours fits, so it counts as someone else's",
        h and Show(h.amount) or "?", h and Show(h.unit) or "?", h and (h.physical and "physical" or "magic") or "?")
    if ns.traceOn and h and h.onTarget and (not st.lastTracePrint or now - st.lastTracePrint > 3) then
        st.lastTracePrint = now
        PrintKillTrace(h.at, "a left-out hit on your target", "left out")
    end
    -- only while YOU are fighting: watching someone else kill a mob makes no
    -- lines either. A recent swing/cast of yours AND being in combat.
    local fighting = lastActAt and now - lastActAt < 5 and PlayerInCombat() or false
    local lineAgo = st.lastLineAt and (now - st.lastLineAt) or nil
    if ns.debugOn then
        Dbg(string.format("dropped hit (%s, %s): no line of yours fits. %d in a row, last line %s, fighting=%s",
            h and Show(h.unit) or "?", h and Show(h.action) or "?", st.dryDrops,
            lineAgo and string.format("%.1fs ago", lineAgo) or "never", tostring(fighting)))
    end
    if fighting and st.dryDrops >= DRY_DROPS and (not lineAgo or lineAgo > DRY_SECONDS) then
        ns.linesSeen = false -- the status on the General tab turns orange
        ns.linesDry = true
        st.dryDrops = 0
        ns.KeepLogFlowing()
        Dbg("no Combat Log lines while fighting: solo fallback on")
        Trace("WARNING: no Combat Log lines while fighting: solo fallback on")
        -- warn once per session; the General tab keeps showing the state
        if not st.warned and not st.warnedOnce then
            st.warned, st.warnedOnce = true, true
            ns.Print("No Combat Log lines are coming, so CritBurst can't tell your hits apart. "
                .. "Solo it shows every hit on your target for now; in a group it shows none. "
                .. "Open the |cffffd200Combat Log|r chat tab once and make sure it's set to |cffffd200My actions|r.")
        end
    end
end

-- solo and the lines have stopped: show hits without matching them
local function Unfiltered()
    return ns.linesDry and not IsInGroup()
end

------------------------------------------------------------------------
-- UNIT_COMBAT handling
------------------------------------------------------------------------
local function Classify(action)
    if action == nil then return nil end
    if issecret(action) then return "hit" end -- unknown -> show as hit
    if action == "WOUND" then return "hit" end
    if action == "HEAL" then return "heal" end
    if MISS_TEXT[action] then return "miss" end
    return nil -- ignore ENERGIZE etc.
end

local function IsGroupUnit(unit)
    return unit == "pet" or unit:find("^party") ~= nil or unit:find("^raid") ~= nil
end

local function SafeFriend(unit)
    local ok, f = pcall(UnitIsFriend, "player", unit)
    return ok and not issecret(f) and f and true or false
end

local function PlateShown(plate)
    local ok, shown = pcall(plate.IsShown, plate)
    return ok and not issecret(shown) and shown and true or false
end

------------------------------------------------------------------------
-- Killing blow finisher: your number on a mob that dies right after it
-- (or right before it, for a hit that waited for its line) gets the big
-- finish. Keyed by the mob's nameplate ("target" without one).
------------------------------------------------------------------------
local FINISH_AFTER  = 0.6  -- the mob may die this long after your number
local FINISH_BEFORE = 0.35 -- ... or your number may come this long after its death
local recentHit, deaths = {}, {}
local lastTargetHit = nil  -- your last number on your target, whatever its key

local FALLBACK_DELAY = 0.45 -- the K.O. fallback waits this long for a late number ...
local FALLBACK_LINE  = MELEE_TRAIL -- ... and needs a line of yours no number took from this long before the death
                                   -- (was 1.6 s; a white hit may land 2 s after its swing, 1.14.7)
local deadGUIDs = {}        -- mob GUID -> its death record (one K.O. per mob)
local lastDeathCheckAt = 0

local function PruneFinisher(now)
    for k, v in pairs(recentHit) do if now - v.at > 2 then recentHit[k] = nil end end
    for k, v in pairs(deaths) do if now - v.at > 2 then deaths[k] = nil end end
    for k, v in pairs(deadGUIDs) do if now - v.at > 10 then deadGUIDs[k] = nil end end
end

-- IsDeadQuiet, with what the game said in debug output
local function SafeDead(unit)
    if ns.debugOn then
        local ok, dead = pcall(UnitIsDead, unit)
        local ok2, hp = pcall(UnitHealth, unit)
        local ok3, dg = pcall(UnitIsDeadOrGhost, unit)
        Dbg(unit, "UnitIsDead=" .. Show(ok and dead), "UnitIsDeadOrGhost=" .. Show(ok3 and dg), "UnitHealth=" .. Show(ok2 and hp))
    end
    return IsDeadQuiet(unit) -- the game won't say: no finisher
end

local function CountKO(field)
    local st = ns.smartStats
    st[field] = (st[field] or 0) + 1
end

local function TryFinish(r, now, why)
    if r and now - r.at <= FINISH_AFTER and r.t.born == r.born and not r.t.finished then
        Dbg("finisher!", why, string.format("(your number %.2fs before)", now - r.at))
        Trace("K.O. on your number from %.2fs before", now - r.at)
        ns.main:Finisher(r.t)
        CountKO("koShown")
        return true
    end
    Dbg("dead, but no number of yours in the last " .. FINISH_AFTER .. "s", why)
    return false
end

-- A death that's known already. One mob can be reported under two keys
-- (its nameplate, and "target" once the nameplate is gone) and in up to
-- three ways (health event of the nameplate, of the target, the check after
-- a hit). Up to 1.11.5 each key had its own record, so one mob could get two
-- K.O.s on two numbers. Now it's one record per mob: by GUID where the game
-- shows it, else your target's one record of the last second.
local function KnownDeath(key, isTarget, guid, now)
    if guid and deadGUIDs[guid] then return deadGUIDs[guid] end
    local d = deaths[key]
    if d and now - d.at < 1 and not (guid and d.guid and d.guid ~= guid) then return d end
    d = isTarget and deaths.target
    if d and now - d.at < 1 and not (guid and d.guid and d.guid ~= guid) then return d end
    return nil
end

-- Is there a line of yours from right before the death that no number
-- took? That's the killing blow whose hit the game never reported (it stops
-- reporting a unit the moment it dies). Takes the line.
-- (A bolt's line comes when it lands, long after its cast, so it has no
-- "act": up to 1.14.6 a caster's killing blow without a number got no K.O.)
local function TakeUnusedLine(deathAt)
    for i, c in ipairs(credits) do
        -- (any line of yours in the very moment of the death counts too: a
        -- DoT tick or a proc that killed, 1.14.7)
        local atDeath = c.at >= deathAt - LINE_AFTER and c.at <= deathAt + LINE_AFTER
        if (c.act or c.swing or c.cast or atDeath) and not c.heal and c.at >= deathAt - FALLBACK_LINE and c.at <= deathAt + FALLBACK_DELAY then
            table.remove(credits, i)
            return true
        end
    end
    return false
end

-- K.O. fallback: your target died, but no number of yours came for the
-- killing blow. If a line of yours from right before the death is still
-- unused, the hit was yours: show the K.O. on its own where the mob died.
local function ScheduleFallback(d)
    C_Timer.After(FALLBACK_DELAY, function()
        local db = ns.db
        if d.done or not db.enabled or not db.finisher then return end
        if ns.GroupFiltered() then return end
        if not TakeUnusedLine(d.at) then
            Dbg("no K.O.: no unused line of yours right before the death")
            Trace("no K.O. fallback: no unused line of yours")
            return
        end
        d.done = true
        local pos = WorldPositions()
        local x, y = d.px or pos.tx, d.py or pos.ty
        Dbg("finisher! (fallback: the killing blow had no number)")
        Trace("K.O. fallback (the killing blow had no number)")
        ns.main:LoneFinisher(x, y)
        CountKO("koFallback")
    end)
end

-- the mob behind key (its nameplate, or "target") died just now
local function OnDeath(key, isTarget, why, guid)
    local now = GetTime()
    local d = KnownDeath(key, isTarget, guid, now)
    if d then
        -- the same death, reported once more: all its keys share the record
        deaths[key] = d
        if isTarget then deaths.target = d end
        if guid and not d.guid then d.guid = guid; deadGUIDs[guid] = d end
        return
    end
    d = { at = now, guid = guid }
    deathFrameAt = now
    for _, c in ipairs(credits) do if c.at == now then c.kill = true end end
    deaths[key] = d
    if isTarget then deaths.target = d end
    if guid then deadGUIDs[guid] = d end
    -- where it died (for the fallback K.O.)
    if key ~= "target" then d.px, d.py = ns.main:PlatePoint(key) end
    if not d.px and lastTargetHit and isTarget then d.px, d.py = lastTargetHit.t.lastPX, lastTargetHit.t.lastPY end
    Trace("death of your %s (%s)", isTarget and "target" or "nameplate mob", why)
    -- your number under the same key; for your target also your last
    -- number on it under any key (its nameplate may be gone by now)
    local r = recentHit[key]
    if not r and isTarget then r = lastTargetHit end
    if TryFinish(r, now, why) then
        d.done = true
        recentHit[key] = nil
        if r == lastTargetHit then lastTargetHit = nil end
    elseif isTarget and ns.db.finisher then
        ScheduleFallback(d)
    end
    if isTarget and ns.traceOn then
        C_Timer.After(FALLBACK_DELAY + 0.1, function() PrintKillTrace(d.at, why) end)
    end
    PruneFinisher(now)
end

local function CheckTargetDead(why)
    if SafeDead("target") then
        OnDeath(PlateFor("target") or "target", true, why, SafeGUID("target"))
        return true
    end
    return false
end

-- after your number on your target: look whether it died (in case the
-- game sends no health event for it, or sends it before the death counts)
local function CheckTargetSoon()
    for _, delay in ipairs({ 0.05, 0.25, 0.5 }) do
        C_Timer.After(delay, function()
            if not lastTargetHit or not ns.db.finisher then return end
            CheckTargetDead("check after hit")
        end)
    end
end

local function NoteOutHit(key, t, onTarget)
    if not ns.db.finisher then return end
    local now = GetTime()
    local d = deaths[key] or (onTarget and deaths.target)
    if d and now - d.at <= FINISH_BEFORE then
        if not d.done then
            d.done = true
            Dbg("finisher! (your number came right after the death)")
            Trace("K.O. on your number right after the death")
            ns.main:Finisher(t)
            CountKO("koShown")
        else
            -- this mob has its K.O. already: the number shows, the K.O. doesn't
            CountKO("koDupesBlocked")
        end
        return
    end
    local r = { t = t, born = t.born, at = now }
    recentHit[key] = r
    if onTarget then
        lastTargetHit = r
        CheckTargetSoon()
    end
    PruneFinisher(now)
end

local function OnUnitHealth(unit)
    local db = ns.db
    if not db or not db.enabled or not db.finisher then return end
    if unit ~= "target" and not unit:find("^nameplate") then return end
    if SafeIsUnit(unit, "player") then return end
    local isTarget = unit == "target" or SafeIsUnit(unit, "target")
    if not isTarget and not recentHit[PlateFor(unit) or false] then return end -- not one of yours
    if not SafeDead(unit) then
        -- your target's health changed, but the game doesn't call it dead
        -- yet (or hides its health): look once more in a moment, in case no
        -- other event comes for the death (a killing blow with no number)
        if isTarget and PlayerInCombat() then
            local now = GetTime()
            if now - lastDeathCheckAt > 0.2 then
                lastDeathCheckAt = now
                C_Timer.After(0.2, function() CheckTargetDead("check after health event") end)
            end
        end
        return
    end
    local key = PlateFor(unit) or (isTarget and "target")
    if not key then return end
    OnDeath(key, isTarget, "health event", SafeGUID(unit))
end

local OnUnitCombat

-- Hits whose line hasn't come yet wait FLUSH_DELAY for it
local FlushPending
local function SchedulePending()
    if flushQueued then return end
    local first
    for _, h in ipairs(pending) do if not first or h.due < first then first = h.due end end
    if not first then return end
    flushQueued = true
    C_Timer.After(max(0, first - GetTime()), FlushPending)
end

-- A line just came: the newest waiting hit from the same frame takes it
-- (seen in game: the hit comes a moment before its own line). Before 1.14.3
-- an older waiting hit got it first, so yours was left out and the other
-- one (a pet's, a group member's) shown.
function ns.MatchPendingFrame(now)
    for i = #pending, 1, -1 do
        local h = pending[i]
        if h.at == now and not h.stage then
            if IsMine(h) then
                table.remove(pending, i)
                if not h.silent then ns.smartStats.shown = ns.smartStats.shown + 1 end
                OnUnitCombat(h.unit, h.action, h.flag, h.amount, h.school, h)
                return
            end
        end
    end
end

-- Hits whose line hasn't come yet wait FLUSH_DELAY for it (stage 1: now
-- also older swings and lines count), then LATE_WAIT more for a late line
-- (stage 2), then they're left out.
FlushPending = function()
    flushQueued = false
    local now = GetTime()
    local list = pending
    pending = {}
    for _, h in ipairs(list) do
        if h.due > now + 0.001 then
            pending[#pending + 1] = h
        else
            h.stage = (h.stage or 0) + 1
            if h.silent then
                -- a hit on another mob in mode "your target": only a line
                -- of its very frame (your AoE) is used up, nothing later
                -- (a stranger's hit there must not take a line of yours)
            elseif Unfiltered() or IsMine(h) then
                if Unfiltered() then
                    Trace("hit %s on %s: shown without matching (no Combat Log lines: solo fallback)", Show(h.amount), Show(h.unit))
                end
                if not h.silent then ns.smartStats.shown = ns.smartStats.shown + 1 end
                OnUnitCombat(h.unit, h.action, h.flag, h.amount, h.school, h)
            elseif h.stage < 2 then
                h.due = now + LATE_WAIT
                pending[#pending + 1] = h
            elseif not h.silent then
                NoteDrop(h)
            end
        end
    end
    SchedulePending()
end

-- held: a hit that waited for its line. It keeps the nameplate (and its
-- spot) from when it landed: by now the target may have changed, or the
-- mob died and its nameplate is gone (a killing blow).
function OnUnitCombat(unit, action, flag, amount, school, held)
    local db = ns.db
    if not db.enabled then
        if unit == "target" then Trace("NOT SHOWN: CritBurst is turned off") end
        return
    end

    local isPlayer = (unit == "player")
    local plate
    local silent = held and held.silent -- only uses up its line, shows nothing
    local white -- true: auto attack, false: ability, nil: unknown (the colors)

    if held then
        plate = held.plate
    elseif isPlayer then
        -- incoming
    elseif unit == "target" then
        if SafeIsUnit("target", "player") then return end
        plate = PlateFor("target")
        if db.mode == "all" and plate then return end -- already handled via nameplateX
    elseif unit:find("^nameplate") then
        if SafeIsUnit(unit, "player") then return end
        plate = PlateFor(unit)
        -- mode "your target": a hit on another mob isn't shown, but your AoE
        -- hit there made a line, and that line must not vouch for someone
        -- else's hit on your target (1.14.7). Your target itself comes as "target".
        if db.mode ~= "all" then
            if SafeIsUnit(unit, "target") then return end
            silent = true
            ns.smartStats.otherMobHits = (ns.smartStats.otherMobHits or 0) + 1
        end
    else
        -- a group member: nothing to show, but a heal of yours on them made a
        -- line that must not vouch for someone else's hit
        if Classify(action) == "heal" and IsGroupUnit(unit) then MarkHealLine() end
        return
    end

    -- what kind of event, and is there anything to show at all? (Checked
    -- BEFORE matching: a hit for 0, like the empty first part of Heroic
    -- Strike or a fully blocked blow, must not use up the line of the real one.)
    local kind = Classify(action)
    if not kind then
        if not held then Trace("ignored: %s %s (not a hit, heal or miss)", Show(unit), Show(action)) end
        return
    end
    local secretAmount = issecret(amount)
    if kind ~= "miss" then
        if not secretAmount and (amount == nil or amount <= 0) then
            if not held then Trace("ignored: %s %s for %s (nothing to show)", Show(unit), Show(action), Show(amount)) end
            return
        end
    end

    -- heals on others: Blizzard's own numbers show your outgoing heals
    -- (CritBurst leaves that setting alone). Only use up the line.
    if kind == "heal" and not isPlayer then
        if SafeFriend(unit) then MarkHealLine() end
        return
    end

    -- a unit you can't attack (a friendly NPC or player you target, being hit
    -- by mobs): its damage is never yours. Don't show it, don't let it use up
    -- a line of yours, and don't count it for the "no lines" warning.
    -- (A mob that just died from this very hit can't be attacked anymore
    -- either: that's the killing blow, so a dead unit always passes.)
    if not isPlayer and not held and not SafeCanAttack(unit) and not IsDeadQuiet(unit) then
        if ns.debugOn then Dbg("ignored: " .. Show(unit) .. " can't be attacked by you") end
        ns.smartStats.notAttackable = (ns.smartStats.notAttackable or 0) + 1
        Trace("NOT SHOWN: hit on %s, a unit you can't attack (never your damage)", Show(unit))
        return
    end

    if isPlayer then
        if kind == "heal" then MarkHealLine() end
    else
        -- UNIT_COMBAT has no source, so in a group the numbers on an enemy
        -- would include everyone's damage. Only show them when it's allowed.
        if ns.GroupFiltered() then
            if not held then Trace("NOT SHOWN: you're in a group and 'In a group' is set to %s", tostring(db.groupMode)) end
            return
        end
        if kind == "miss" and not db.misses then
            if not held then Trace("NOT SHOWN: %s (dodge/miss texts are off)", Show(action)) end
            return
        end
        if not held then
            local h = {
                at = GetTime(), unit = unit, action = action, flag = flag, amount = amount, school = school,
                kind = kind, plate = plate, silent = silent,
                physical = not issecret(school) and school ~= nil and school == 1,
                onTarget = unit == "target" or SafeIsUnit(unit, "target"),
            }
            if plate then h.px, h.py = ns.main:PlatePoint(plate) end
            -- Already matched (its line or swing came first, which is the usual
            -- case)? Then show it right now, in sync with the hit. Only a hit whose
            -- line hasn't arrived yet waits a moment for it.
            local unf = Unfiltered() and not silent
            if unf then Trace("hit %s on %s: shown without matching (no Combat Log lines: solo fallback)", Show(amount), Show(unit)) end
            if unf or IsMine(h) then
                if not silent then ns.smartStats.shown = ns.smartStats.shown + 1 end
                white = h.white
                -- fall through: shown below
            else
                h.due = h.at + FLUSH_DELAY
                pending[#pending + 1] = h
                SchedulePending()
                return
            end
        end
    end

    if silent then return end -- (its line is used up now)

    local crit = false
    if not issecret(flag) and flag ~= nil and flag == "CRITICAL" then
        crit = true
    end

    local pos = WorldPositions()
    if kind == "miss" then amount = MISS_TEXT[action] end

    if isPlayer then
        local side = (kind == "heal") and "self" or "in"
        ns.Emit(ns.main, side, kind, amount, crit, school, nil, pos, false)
        return
    end

    local finishKey = plate or "target"
    -- a held hit whose nameplate is gone: show it where the nameplate was
    if held and plate and not PlateShown(plate) then
        plate = nil
        if held.px then pos.tx, pos.ty = held.px, held.py end
    end

    -- outgoing (on target / nameplate)
    local big = false
    if kind == "hit" and db.bigHits and not secretAmount then big = IsBigHit(amount) end
    if held then white = held.white end
    local t = ns.Emit(ns.main, "out", kind, amount, crit, school, plate, pos, big, white)
    if t and kind == "hit" then
        NoteOutHit(finishKey, t, unit == "target" or (held and held.onTarget) or SafeIsUnit(unit, "target"))
    end
end

------------------------------------------------------------------------
-- Blizzard combat text on/off
------------------------------------------------------------------------
-- Only the damage numbers. Your outgoing heals stay Blizzard's: CritBurst
-- only shows heals on you, so turning those off would leave healers with
-- no numbers for their heals on others.
local BLIZZ_CVARS = {
    "floatingCombatTextCombatDamage", "floatingCombatTextCombatDamage_v2",
}
-- turned off by CritBurst up to 1.9.2: put back once (see ADDON_LOADED)
local OLD_HEAL_CVARS = { "floatingCombatTextCombatHealing", "floatingCombatTextCombatHealing_v2" }

function ns.SetBlizzardText(on)
    local v = on and "1" or "0"
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    for _, name in ipairs(BLIZZ_CVARS) do
        pcall(setter, name, v)
    end
end

-- Blizzard's numbers are a game setting, not an addon one: once off, they'd
-- stay off even with CritBurst disabled or deleted. So CritBurst remembers
-- how they were before it, turns them off while it runs, and puts them back
-- every time you log out. Disable CritBurst and the next login has them.
local function ReadBlizzardCVars()
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    local t = {}
    for _, name in ipairs(BLIZZ_CVARS) do
        local ok, v = pcall(getter, name)
        if ok and not issecret(v) and v ~= nil then t[name] = v end
    end
    return t
end

function ns.RestoreBlizzardText()
    local db = ns.db
    if not db or not db.blizzOriginal then return end
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    for name, v in pairs(db.blizzOriginal) do
        pcall(setter, name, v)
    end
end

-- true: in a group the player chose Blizzard numbers or Hide, so no
-- CritBurst numbers on enemies. (Whether a hit is yours is decided by the
-- smart filter; see IsMine and NoteDrop.)
function ns.GroupFiltered()
    local db = ns.db
    return IsInGroup() and db.groupMode ~= "smart" and true or false
end

local applyAfterCombat = CreateFrame("Frame")
applyAfterCombat:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_REGEN_ENABLED")
    ns.ApplyBlizzardText()
end)

function ns.ApplyBlizzardText()
    local db = ns.db
    if not db then return end
    local grouped = IsInGroup()
    local want = (grouped and db.groupMode == "blizzard") or false
    if InCombatLockdown() then
        applyAfterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
        -- CVars are not protected, so try right away as well
    end
    ns.SetBlizzardText(want and true or false)
end

function ns.ResetDefaults()
    local db = ns.db
    local keep = { profiles = db.profiles, blizzSet = db.blizzSet, welcomed = db.welcomed,
        blizzOriginal = db.blizzOriginal, advancedUI = db.advancedUI, diag = db.diag }
    for k in pairs(db) do db[k] = nil end
    for k, v in pairs(ns.defaults) do db[k] = Copy(v) end
    for k, v in pairs(keep) do db[k] = v end
    ns.AfterChange()
end

-- settings that may be stale (older version, old profile, hand-edited)
local GROUP_MODES = { smart = true, blizzard = true, hide = true }
local MODES = { target = true, all = true }
function ns.Validate()
    local db = ns.db
    if type(db.font) == "number" then -- 1.9.0: fonts are saved by name now
        db.font = ({ [1] = "cinzel", [2] = "skurri", [3] = "morpheus", [4] = "arialn" })[db.font] or "cinzel"
    end
    if not ns.ValidFont(db.font) then db.font = "cinzel" end
    if not STYLE_OK[db.style] then db.style = "fountain" end
    if not GROUP_MODES[db.groupMode] then db.groupMode = "smart" end -- (old "all" / "smartgroup" are gone)
    if not MODES[db.mode] then db.mode = "target" end
    for _, k in ipairs({ "scale", "sizeNormal", "sizeCrit", "sizeHeal", "sizeIncoming", "minAmount" }) do
        if type(db[k]) ~= "number" then db[k] = ns.defaults[k] end
    end
end

-- after settings were changed in bulk (reset, preset, profile)
function ns.AfterChange()
    ns.Validate()
    ns.ApplyColors()
    ns.KeepLogFlowing()
    ns.ApplyBlizzardText()
end

------------------------------------------------------------------------
-- Presets and profiles
------------------------------------------------------------------------
-- the look-and-feel settings a preset sets (positions, colors and the
-- group setting stay as the player has them)
-- (sounds are their own switch on the quick page, so presets leave them alone)
local PRESET_KEYS = { "style", "scale", "font", "critBurst", "critShake", "bigHits", "incoming",
    "heals", "misses", "merge", "minAmount", "critsOnly", "finisher" }

ns.PRESETS = {
    { key = "subtle", name = "Subtle",
      desc = "Small, calm numbers. No bursts or shaking, rapid hits added up, no dodge texts.",
      values = { style = "rise", scale = 0.85, critBurst = false, critShake = false, bigHits = false,
                 merge = true, misses = false } },
    { key = "standard", name = "Standard",
      desc = "The CritBurst default: fountain hits, crit bursts and shake, mega hits.",
      values = {} },
    { key = "chaos", name = "Maximum chaos",
      desc = "Big numbers, everything on, the comic font.",
      values = { style = "fountain", scale = 1.35, font = "lucky" } },
}

function ns.ApplyPreset(key)
    local db = ns.db
    for _, p in ipairs(ns.PRESETS) do
        if p.key == key then
            for _, k in ipairs(PRESET_KEYS) do db[k] = Copy(ns.defaults[k]) end
            for k, v in pairs(p.values) do db[k] = Copy(v) end
            ns.AfterChange()
            return
        end
    end
end

-- the preset the current settings match exactly (nil: customized)
function ns.ActivePreset()
    local db = ns.db
    for _, p in ipairs(ns.PRESETS) do
        local same = true
        for _, k in ipairs(PRESET_KEYS) do
            local want = p.values[k]
            if want == nil then want = ns.defaults[k] end
            local have = db[k]
            local equal
            if type(have) == "number" and type(want) == "number" then
                equal = abs(have - want) < 0.001 -- (slider values aren't exact)
            else
                equal = have == want
            end
            if not equal then same = false break end
        end
        if same then return p.key end
    end
    return nil
end

-- the quick page's sound switch: all three sounds on or off. Off remembers
-- what was picked, on brings that back (or CritBurst's own set)
local SOUND_KEYS = { critSound = "cb_punch", megaSound = "cb_bassdrop", finisherSound = "cb_ko" }
function ns.SoundsOn()
    local db = ns.db
    for k in pairs(SOUND_KEYS) do
        if db[k] and db[k] ~= "none" then return true end
    end
    return false
end
function ns.SetSounds(on)
    local db = ns.db
    if on then
        local mem = db.soundMemory or {}
        for k, def in pairs(SOUND_KEYS) do db[k] = mem[k] or def end
        db.soundMemory = nil
    else
        local mem = {}
        for k in pairs(SOUND_KEYS) do
            if db[k] and db[k] ~= "none" then mem[k] = db[k] end
            db[k] = "none"
        end
        if next(mem) then db.soundMemory = mem end
    end
end

function ns.SaveProfile(name)
    local p = {}
    for k, v in pairs(ns.db) do
        if not NOT_IN_PROFILE[k] then p[k] = Copy(v) end
    end
    ns.db.profiles[name] = p
end

function ns.LoadProfile(name)
    local p = ns.db.profiles[name]
    if not p then return false end
    for k, v in pairs(p) do
        if not NOT_IN_PROFILE[k] then ns.db[k] = Copy(v) end
    end
    FillDefaults(ns.db, ns.defaults)
    ns.AfterChange()
    return true
end

function ns.DeleteProfile(name)
    ns.db.profiles[name] = nil
end

function ns.ProfileNames()
    local list = {}
    for name in pairs(ns.db.profiles) do list[#list + 1] = name end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    return list
end

------------------------------------------------------------------------
-- The one chat command: opens the settings page
------------------------------------------------------------------------
SLASH_CRITBURST1 = "/cb"
SLASH_CRITBURST2 = "/critburst"
SlashCmdList.CRITBURST = ns.Guard(function(msg)
    -- only the first word counts, any case ("/cb Status", "/cb status now")
    local raw = tostring(msg or "")
    msg = tostring(msg or ""):lower():match("^[%s\194\160]*([^%s\194\160]*)") or ""
    if msg == "debug" then
        ns.debugOn = not ns.debugOn
        ns.Print(ns.debugOn
            and "Debug on: left-out hits, the Combat Log lines and your target's death are printed in chat. |cffffd200/cb debug|r again to turn it off."
            or "Debug off.")
        return
    end
    if msg == "status" then
        ns.PrintStatus()
        return
    end
    if msg == "start" then
        ns.StartLines(true)
        return
    end
    if msg == "last" then
        if not ns.traceOn then
            ns.Print("Turn on |cffffd200/cb trace|r first, then |cffffd200/cb last|r prints the last 5 seconds.")
        else
            PrintKillTrace(GetTime(), "your /cb last", "last 5 s", 5)
        end
        return
    end
    if msg == "help" or msg == "?" then
        local second = raw:lower():match("^[%s\194\160]*[^%s\194\160]+[%s\194\160]+([^%s\194\160]+)")
        ns.PrintHelp(second == "dev")
        return
    end
    if msg == "trace" or msg == "killtrace" then
        ns.traceOn = not ns.traceOn
        ns.Print(ns.traceOn
            and "Trace on: when your target dies, or a hit on it is left out, what happened in the 2 seconds before is printed in chat. |cffffd200/cb trace|r again to turn it off."
            or "Trace off.")
        return
    end
    if msg == "report" or msg == "bug" then
        ns.OpenReport()
        return
    end
    if msg == "mark" then
        local note = raw:match("^[%s\194\160]*[^%s\194\160]+[%s\194\160]*(.-)%s*$") or ""
        ns.Mark(note)
        return
    end
    ns.OpenSettings()
end)

-- /cb help: the three commands a player needs; /cb help dev: the
-- technical ones (they all keep working)
local HELP = {
    { "/cb", "open the settings" },
    { "/cb report", "something wrong with the numbers? Shows the last minute (always recorded, open it any time after) to copy and send" },
    { "/cb mark", "right after a missing or wrong number: marks the moment, then open /cb report (now or after the fight)" },
}
local HELP_DEV = {
    { "/cb status", "is the smart filter working? Lines, shown and left-out hits, K.O.s" },
    { "/cb start", "start the Combat Log lines by hand (if your attacks come without lines)" },
    { "/cb debug", "on/off: why hits are left out, printed in chat" },
    { "/cb trace", "on/off: the 2 seconds before a death or a left-out hit, printed in chat" },
    { "/cb last", "with trace on: print the last 5 seconds now (e.g. right after a wrong number)" },
}
function ns.PrintHelp(dev)
    local L = ns.L
    ns.Print(dev and L["Technical commands (everything is also in /cb report):"] or L["Commands (also /critburst):"])
    for _, h in ipairs(dev and HELP_DEV or HELP) do
        print(string.format("  |cffffd200%s|r - %s", h[1], L[h[2]]))
    end
    if not dev then print("  " .. L["More (technical): |cffffd200/cb help dev|r"]) end
end

-- /cb status: is the smart filter getting its Combat Log lines?
function ns.PrintStatus()
    local st, now = ns.smartStats, GetTime()
    local state = ns.linesDry and "|cffff9900no lines (solo fallback on)|r"
        or ns.linesSeen and "|cff33ff33working|r" or "|cffff9900waiting for the first line|r"
    ns.Print("Smart filter: " .. state .. "  (CritBurst " .. ns.VERSION .. ")")
    print(string.format("  Combat Log lines: %d, last one %s", st.lines,
        st.lastLineAt and string.format("%.1fs ago", now - st.lastLineAt) or "never"))
    print(string.format("  Your attack casts in combat: %d with a line, %d without%s",
        st.castsLined or 0, st.castsUnlined or 0,
        ns.linesThin and "  |cffff5555-> lines aren't running: /cb start|r" or ""))
    print(string.format("  Hits shown: %d, left out: %d (in a row now: %d)", st.shown, st.dropped, st.dryDrops))
    print(string.format("    left out, no line of yours fit: %d physical, %d magic (poisons, procs, spells)",
        st.droppedPhys or 0, st.droppedMagic or 0))
    print(string.format("    ignored, unit you can't attack: %d", st.notAttackable or 0))
    print(string.format("    hidden by \"Hide small numbers\" (below %d): %d", ns.db.minAmount, st.belowMin or 0))
    print(string.format("  K.O.: %d on a number, %d on their own (killing blow had no number), %d doubles blocked",
        st.koShown or 0, st.koFallback or 0, st.koDupesBlocked or 0))
    print("  Numbers on: " .. (ns.db.mode == "all" and "all enemies" or "your target only")
        .. (IsInGroup() and (", in a group: " .. tostring(ns.db.groupMode)) or ""))
    print("  In combat: " .. tostring(PlayerInCombat()) .. ", in a group: " .. tostring(IsInGroup() and true or false))
    print("  C_CombatLog.SetFilteredEventsEnabled: "
        .. ((C_CombatLog and C_CombatLog.SetFilteredEventsEnabled) and "exists" or "|cffff5555missing|r"))
    if C_CombatLog and C_CombatLog.AreFilteredEventsEnabled then
        local ok, on = pcall(C_CombatLog.AreFilteredEventsEnabled)
        print("  C_CombatLog.AreFilteredEventsEnabled: " .. (ok and Show(on) or "error"))
    end
    print(string.format("  Turned off by the game and back on by CritBurst: %d times", st.reenabled or 0))
end

-- Addon compartment (the addon button next to the minimap)
function CritBurst_OpenSettings()
    ns.OpenSettings()
end

------------------------------------------------------------------------
-- Starting the Combat Log lines. WoW Forever seems to send them to addons
-- only once the Combat Log tab has been shown after login (BattleText
-- Forever asks for a click for this). CritBurst tries it on its own after
-- login; /cb start does the same by hand and says what happened.
-- (ChatFrame2Tab, FCF_SelectDockFrame, COMBATLOG: API-Existenz prüfen,
-- all calls guarded)
------------------------------------------------------------------------
local function CombatLogFrame()
    local cl = rawget(_G, "COMBATLOG")
    if type(cl) == "table" and cl.GetObjectType then return cl, "COMBATLOG" end
    if GetChatWindowInfo and COMBAT_LOG then
        for i = 1, (NUM_CHAT_WINDOWS or 10) do
            local ok, name = pcall(GetChatWindowInfo, i)
            if ok and not issecret(name) and name and name == COMBAT_LOG then
                return rawget(_G, "ChatFrame" .. i), "ChatFrame" .. i
            end
        end
    end
    return rawget(_G, "ChatFrame2"), "ChatFrame2"
end

local function TabOf(frame)
    local name = frame and frame.GetName and frame:GetName()
    return name and rawget(_G, name .. "Tab") or nil
end

local function FilteredOn()
    if C_CombatLog and C_CombatLog.AreFilteredEventsEnabled then
        local ok, on = pcall(C_CombatLog.AreFilteredEventsEnabled)
        if ok then return Show(on) end
        return "error"
    end
    return "n/a"
end

-- Shows the Combat Log tab for a moment and switches back. Returns what it
-- did (for /cb start and /cb debug).
function ns.StartLines(verbose)
    local report = {}
    local cl, clName = CombatLogFrame()
    report[#report + 1] = "Combat Log frame: " .. (cl and clName or "|cffff5555not found|r")
    report[#report + 1] = "filtered events on before: " .. FilteredOn()
    ns.HookLogFrame()
    local prev = rawget(_G, "SELECTED_CHAT_FRAME") or rawget(_G, "DEFAULT_CHAT_FRAME")
    local how = "nothing"
    if FilteredOn() == "true" then
        -- already on: showing the tab would only turn them off on the way back
        how = "nothing, already on"
        cl = nil
        prev = nil
    end
    if cl then
        -- the way a player does it: a click on its tab (runs everything
        -- the tab's own click does); else select it in the dock
        local tab = TabOf(cl)
        if tab and tab.Click then
            local ok, err = pcall(tab.Click, tab, "LeftButton")
            how = ok and "tab clicked" or ("tab click failed: " .. tostring(err))
        end
        if how ~= "tab clicked" and FCF_SelectDockFrame then
            local ok, err = pcall(FCF_SelectDockFrame, cl)
            how = ok and "selected in the dock" or ("select failed: " .. tostring(err))
        end
        if pcall(cl.IsShown, cl) and not cl:IsShown() then pcall(cl.Show, cl) end
    end
    ns.KeepLogFlowing()
    report[#report + 1] = "tried: " .. how
    -- switch back to the tab you had
    if prev and prev ~= cl then
        C_Timer.After(0.5, function()
            local tab = TabOf(prev)
            if not (tab and tab.Click and pcall(tab.Click, tab, "LeftButton")) and FCF_SelectDockFrame then
                pcall(FCF_SelectDockFrame, prev)
            end
            ns.KeepLogFlowing() -- hiding the tab turned them off again
            if verbose then
                ns.Print("Combat Log start: " .. table.concat(report, ", ")
                    .. ", filtered events on after: " .. FilteredOn()
                    .. ". Attack something, then |cffffd200/cb status|r shows whether your attacks come with lines.")
            end
        end)
    elseif verbose then
        ns.Print("Combat Log start: " .. table.concat(report, ", ") .. ", filtered events on now: " .. FilteredOn()
            .. ". Attack something, then |cffffd200/cb status|r shows whether your attacks come with lines.")
    end
    Dbg("Combat Log start:", table.concat(report, ", "))
    ns.lastStart = (verbose and "by /cb start: " or "after login: ") .. table.concat(report, ", ")
    Trace("Combat Log start %s", ns.lastStart)
    return how
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ns.eventFrame = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("UNIT_COMBAT")
ev:RegisterEvent("UNIT_HEALTH")
ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_LOGOUT")
pcall(ev.RegisterEvent, ev, "COMBAT_LOG_MESSAGE")
pcall(ev.RegisterEvent, ev, "PLAYER_SWING")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")

ev:SetScript("OnEvent", ns.Guard(function(_, event, ...)
    if event == "UNIT_COMBAT" then
        if ns.logOn then
            local u, a, f, amt, sch = ...
            if u == "target" or u == "player" or (u and u:find("^nameplate")) then
                Trace("UNIT_COMBAT %s %s %s amount=%s school=%s", Show(u), Show(a), Show(f), Show(amt), Show(sch))
            end
        end
        if ns.db then OnUnitCombat(...) end
    elseif event == "UNIT_HEALTH" then
        OnUnitHealth(...)
    elseif event == "COMBAT_LOG_MESSAGE" then
        if ns.db and UsesLines() then
            local _, _, _, _, order = ...
            OnCombatLogLine(order)
        end
    elseif event == "PLAYER_SWING" then
        if ns.db and UsesLines() then
            local _, swingType = ...
            OnSwing(swingType)
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, _, spellID = ...
        if ns.logOn then
            local name
            if not issecret(spellID) and spellID and C_Spell and C_Spell.GetSpellName then
                local ok, n = pcall(C_Spell.GetSpellName, spellID)
                if ok and not issecret(n) and n then name = n end
            end
            Trace("cast %s%s", Show(spellID), name and (" " .. name) or "")
        end
        OnCast(spellID)
    elseif event == "PLAYER_LOGOUT" then
        ns.RestoreBlizzardText() -- (also on /reload: turned off again right after)
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.KeepLogFlowing()
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if ns.logOn and SafeIsUnit((...), "target") then Trace("your target's nameplate went away") end
        local plate = PlateFor((...))
        if plate then ns.main:DetachPlate(plate) end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
        if ns.db then
            ns.KeepLogFlowing()
            ns.ApplyBlizzardText()
            if event == "PLAYER_ENTERING_WORLD" and not ns.autoStartTried then
                -- try once per session on its own (out of combat; the chat
                -- frames may not be set up at the very first moment)
                C_Timer.After(3, function()
                    if ns.autoStartTried or InCombatLockdown() then return end
                    ns.autoStartTried = true
                    ns.StartLines(false)
                end)
            end
            if event == "PLAYER_ENTERING_WORLD" and not ns.db.welcomed then
                -- first time ever: show the settings page with its preview once
                ns.db.welcomed = true
                C_Timer.After(3, function()
                    ns.Print("Welcome! Here's a preview of every effect. Pick a look and flip the switches you like, "
                        .. "or open this page any time with |cffffd200/cb|r.")
                    ns.OpenSettings("Quick")
                end)
            end
        end
    elseif event == "ADDON_LOADED" and ... == ADDON then
        CritBurstDB = CritBurstDB or {}
        local db = CritBurstDB
        ns.db = db
        -- 1.5.0: the smart filter is the new default, also for those who had 1.4
        if db.groupMode == "blizzard" and not db.smartOffered then db.groupMode = "smart" end
        db.smartOffered = true
        FillDefaults(db, ns.defaults)
        db.blizzText = nil -- (setting gone since 1.9.1)
        ns.Validate()
        ns.ApplyColors()
        -- the Combat Log tab can stop the lines when it closes: keep them on
        C_Timer.NewTicker(1, function()
            ns.HookLogFrame()
            ns.KeepLogFlowing()
        end)
        -- remember Blizzard's number settings before CritBurst touches them.
        -- (Someone updating from an older CritBurst has them off already:
        -- the game's default, on, is what they had before.)
        local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
        if not db.blizzOriginal then
            if db.blizzSet then
                db.blizzOriginal = {}
                for name in pairs(ReadBlizzardCVars()) do db.blizzOriginal[name] = "1" end
                for _, name in ipairs(OLD_HEAL_CVARS) do pcall(setter, name, "1") end
            else
                db.blizzOriginal = ReadBlizzardCVars()
            end
        end
        -- 1.9.3: Blizzard's heal numbers are no longer turned off. Give them
        -- back right away to whoever had them turned off by an older version.
        for _, name in ipairs(OLD_HEAL_CVARS) do
            if db.blizzOriginal[name] ~= nil then
                pcall(setter, name, db.blizzOriginal[name])
                db.blizzOriginal[name] = nil
            end
        end
        db.blizzSet = true
        ns.ApplyBlizzardText()
        ns.BuildOptions()
        ev:UnregisterEvent("ADDON_LOADED")
    end
end))
