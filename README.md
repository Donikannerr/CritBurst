CritBurst - Damage Numbers & Combat Text for WoW Forever
=========================================================

INSTALL
1. Close WoW. (Also when updating: the game only finds new files, like
   CritBurst's sounds, after a restart, not after /reload.)
2. Copy the "CritBurst" folder into your Forever client's AddOns folder, e.g.
   World of Warcraft\_forever_\Interface\AddOns\CritBurst\CritBurst_Forever.toc
   (beta: _classic_beta_ instead of _forever_)
3. Start the game and enable it under "AddOns" on the character screen.
4. In game type  /cb

SETTINGS
Everything is in one place: Options > AddOns > CritBurst.
Open it with  /cb  (or /critburst, or the addon button next to the minimap).
/cb help lists the commands you need: /cb (settings), /cb report
(report a bug) and /cb mark (mark a wrong number). /cb help dev lists
the technical ones (status, start, debug, trace, last).
The first time you log in with CritBurst, the page opens by itself once.

At the top is a live preview that shows your changes instantly, plus
buttons for a crit, a mega hit, a full demo and a test in the world.
Below it, six tabs:

- General: enable, animation style (fountain, rise, zoom pop),
  current target or all nameplates, what to do in a group, and
  "Move numbers": drag boxes to place damage you take, heals on you and
  target numbers without a nameplate.
- Text: font, font sizes for normal hits, crits, healing and damage you
  take, and an overall size for everything.
- Effects: crit burst, crit shake, mega hits, incoming damage, heals on you,
  dodge/parry/miss, and a sound for crits and for mega hits (or none).
  The orange sounds are CritBurst's own (punch, blade slash, whip crack,
  laser, 8-bit coin for crits; boom, bass drop, thunder, glass shatter,
  gong, 8-bit fanfare for mega hits), the others are the game's.
- Filters (each one on/off): add up rapid hits ("1,240 (x5)"), only show
  crits, hide numbers below a value.
- Colors: color by magic school on/off, and your own colors for crits,
  mega hits, heals on you, incoming damage, misses and normal hits.
  "Auto attacks and abilities in their own colors": white hits in one
  color, abilities (Sinister Strike, Eviscerate, spells) in another.
- Profiles: presets (Subtle, Standard, Maximum chaos) and your own saved
  profiles (save, load, delete; shared by all your characters).

EFFECTS
- Normal hits: fountain (arc with gravity), rise, or zoom pop
- Crits: impact animation (big -> normal), pulse, shake, star burst
- Mega hits (way above your average): even bigger, orange, starburst
  explosion, stronger shake
- Colors per magic school (fire orange, frost light blue, nature green,
  shadow purple ...)
- Heals on you rise in green, incoming damage falls in red
- Dodge/parry/miss in grey, shrinking (in your client's language)
- Numbers stick to the enemy nameplate (if nameplates are on)

BLIZZARD'S NUMBERS
CritBurst turns the game's own damage numbers off while it runs, so nothing
shows twice, and puts them back the way they were every time you log out.
The game's heal numbers stay on: your heals on others (party members, your
target) show as Blizzard's numbers, CritBurst only shows heals on you.
Disable or delete CritBurst and your normal numbers are back at the next
login.

FONTS
CritBurst comes with three fonts of its own: Cinzel Black (default),
Bangers and Luckiest Guy (licenses in Fonts\LICENSES.txt). The game's
own fonts are in the list too.

LANGUAGES
Works on every client language. Dodge/parry/miss texts come from the game
itself, so they show up in your client's language. Dodge/parry/miss texts always
use the game font, which supports Cyrillic, Korean and Chinese. The other
fonts only need digits, so they work on every client.

GOOD TO KNOW
WoW Forever uses the Midnight addon rules: addons can no longer read the
combat log. CritBurst uses the UNIT_COMBAT event instead. This means:
- CritBurst only shows YOUR damage on enemies, solo and in groups.
  The game doesn't tell addons who dealt a hit, so CritBurst matches every
  hit against your own actions: the Combat Log tab, on its default
  "My actions" filter, makes one (hidden) line for each hit you do, and
  PLAYER_SWING fires for your auto attacks. A hit with none of those is
  never shown. Keep the Combat Log tab on "My actions".
  In a group this matching is good, not perfect: now and then someone
  else's hit landing in the same moment as yours can show up.
  The General tab shows whether it's working (green / orange), and
  /cb status prints the details in chat. If the lines ever stop while you
  fight, CritBurst says so in chat (once per session) and, until
  they're back, shows every hit on your target while you're solo (and
  none on enemies in a group).
  Blizzard's own numbers are only turned on if you ask for them.
  Your pet's hits have no line of yours, so they don't show as CritBurst
  numbers.
  "In a group": CritBurst numbers (default), Blizzard numbers, or Hide.
  Damage you take and heals on you always stay CritBurst.
  The idea of matching Combat Log lines comes from BattleText Forever
  (MIT, severd8).
  Hits on units you can't attack (a friendly NPC you target, for example)
  are never shown as yours.
  /cb debug prints why a hit was left out, for finding problems.
  After login CritBurst opens the Combat Log tab for a moment on its own
  (WoW Forever seems to start the lines only after that). If CritBurst
  says your attacks come without lines, click the Combat Log chat tab once
  and back, or type /cb start (it also says what it found and did).
  /cb trace prints what happened right before your target died, or
  right before a hit on it was left out (handy for bug reports).

REPORTING A BUG
Numbers missing, too many, wrong color or no K.O.? Type  /cb report
(or click "Report a bug" on the General tab). A window opens with
everything needed to find the cause: your settings, Lua errors, and what
CritBurst decided for every hit of the last minute ("SHOWN", "NOT SHOWN"
and why). At the top it lists what may explain it, often you can spot the
cause right there. Click "Select all", press Ctrl+C (Cmd+C on a Mac) and
paste it e.g. into Discord. WoW doesn't let addons copy into the clipboard
by themselves, so the Ctrl+C is up to you.
Tip: right after a missing or wrong number type  /cb mark  (optionally
with a note, e.g. "/cb mark 2nd hit missing"), then open the report.
Nothing is printed in chat, and the report holds no character or realm
names. At logout the full report is also saved in
WTF\Account\<account>\SavedVariables\CritBurst.lua, so that file can be
sent instead.

- No spell icons or names.
- WoW Forever often hides the amounts on enemies from addons (secret
  values). CritBurst still shows them (with "!" on crits as long as the
  game doesn't hide the crit too), and the game itself hides small ones
  for "Hide small numbers". Adding up rapid hits
  and mega hits need the amount, so they can't work on hidden amounts.
- In restricted content (raids/dungeon bosses) values may be "secret". The
  number is still shown, but without crit detection, school color and the
  mega hit effect.

CREDITS
The sounds in Sounds\ were made for CritBurst (synthesized, no samples)
and are free to use with it.
