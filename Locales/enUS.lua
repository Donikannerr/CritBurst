-- CritBurst localization: English base. Keys are the English texts; a
-- missing translation falls back to the key itself.
local _, ns = ...

local L = setmetatable({}, { __index = function(_, k) return k end })
ns.L = L

-- (texts that are long or have format fields get a short key)
L.REPORT_INTRO = "The last minute is always recorded. Something wrong with the numbers? Copy this text and send it to the CritBurst developer, e.g. on Discord. "
    .. "It holds no character or realm names. Tip: right after a missing or wrong number, type |cffffd200/cb mark|r, then open this window."
L.COPY_HINT = "Text selected: now press |cffffd200Ctrl+C|r (Mac: |cffffd200Cmd+C|r) and paste it with Ctrl+V. "
    .. "WoW doesn't let addons put text into the clipboard themselves."
L.MARKED = "Marked. Open |cffffd200/cb report|r now or after the fight: it shows what happened right before this moment (up to 3 minutes later)."
L.LOG_CLEARED = "Bug report log cleared."
L.REPORT_TIP = "Opens a window with everything needed to find out why a number was missing, wrong or too many: "
    .. "your settings, Lua errors and what CritBurst decided for every hit. Same as |cffffd200/cb report|r."

-- hints at the top of the report ("what may explain it")
L.H_ERRORS = "CritBurst had %d Lua error(s). They are listed below."
L.H_OFF = "CritBurst is turned off (General tab)."
L.H_DRY = "No Combat Log lines while you fight: CritBurst can't tell your hits from others'. Solo it shows every hit on your target, in a group none. Open the Combat Log chat tab once and set it to 'My actions', or type /cb start."
L.H_NOLINES = "No Combat Log line yet this session. If numbers are missing: open the Combat Log chat tab once, or type /cb start."
L.H_CASTS = "%d of your attack casts came without a Combat Log line: the lines may not be running (/cb start)."
L.H_FILTERED_OFF = "The game's Combat Log lines for addons are off right now."
L.H_GROUP_HIDE = "You're in a group and 'In a group' is set to '%s': no CritBurst numbers on enemies."
L.H_GROUP_SMART = "You're in a group: now and then someone else's hit landing in the same moment as yours can show up as yours (WoW doesn't tell addons who hit)."
L.H_LEFTOUT = "%d hits were left out because no Combat Log line or swing of yours fit (%d physical, %d magic). See 'NOT SHOWN (left out)' in the log."
L.H_BELOWMIN = "%d numbers were hidden by 'Hide small numbers' (below %d)."
L.H_CRITSONLY = "'Only crits' is on: normal hits are not shown."
L.H_MODE_TARGET = "%d hits on other mobs weren't shown: numbers only show on your current target ('Show numbers on')."
L.H_MERGE = "'Add up rapid hits' is on: quick hits are added into one number."
L.H_BLIZZ = "Blizzard's own damage numbers are on as well: some numbers you see may be Blizzard's."
L.H_OTHER = "Other addons that may show numbers are loaded: %s. Some numbers you see may come from them."
L.H_NOTATTACK = "%d hits on units you can't attack were ignored (e.g. a friendly NPC being hit)."
L.H_NONE = "Nothing unusual found. The log below shows, hit by hit, why each number was shown or not."
