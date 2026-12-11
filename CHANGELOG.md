# Changelog

## 1.15.0 (not released yet)

### Added
- **Bug report** (`/cb report`, or "Report a bug" on the General tab): a
  window with everything needed to find out why a number was missing,
  wrong or too many, to copy (select all, Ctrl+C) e.g. into Discord.
  Nothing goes to chat. It holds:
  - version, client build, class, group, instance, other addons loaded
  - "What may explain it": settings and states that hide or add numbers
    (no Combat Log lines, group mode, Hide small numbers, Only crits,
    Blizzard's own numbers still on, other number addons, Lua errors ...)
  - the settings that differ from the defaults
  - Lua errors of CritBurst, this and the last session (each counted
    once; they still show in BugSack / the error frame as before)
  - the log of the last minute: every hit with "SHOWN" (which line or
    swing made it yours, which color) or "NOT SHOWN" and why, swings,
    lines, casts, deaths and K.O. decisions. It's always on now (a small
    ring), so `/cb trace` doesn't have to be on before the bug happens.
  - replay data: the raw events of the last minute in a compact form,
    which the offline tests play back as a fight.
  No character or realm names, no GUIDs, and secret values are never read.
- `/cb mark [note]`: marks the moment in the report (e.g. right after a
  missing number). Open `/cb report` right away or after the fight: for
  up to 3 minutes the report reaches back to 15 s before the mark.
- At logout the full report is also saved in the SavedVariables
  (`CritBurstDB.diag`), with a note when the session before ended without
  a logout (crash).

### Changed
- `/cb help` only lists the three commands a player needs: `/cb`,
  `/cb report` and `/cb mark`. The technical ones (`status`, `start`,
  `debug`, `trace`, `last`) still work and are listed by `/cb help dev`.
  The help is in German on German clients.
  `/cb report` says in the help and in its window that the last minute
  is always recorded, so it can be opened after the fact.

### Fixed
- Heroic Strike (and Cleave, Maul, Raptor Strike) showed no number when
  the game hides the amounts: it sends such a hit in two parts, an empty
  one (0) and the real one, with one swing and one line. The empty part
  took both and the real hit was left out. Found with the first
  `/cb report` (Protection warrior).
- Casters (bolts with travel time): when the game sent no number for the
  killing blow, the K.O. on its own never came. The bolt's Combat Log line
  comes when it lands, not with the cast, so it didn't count as yours.
  Now a line up to 1.5 s after a cast of yours does (only for this K.O.).
- Mages, warlocks and priests: a stranger's white hit on your target could
  take the leftover line of your Frost Nova or Arcane Explosion and show
  up as your number.
- Values the game hides (secret values) are now checked before they are
  tested at all. On Forever even "is there a value?" on a secret value is
  an error.
- Mode "your target": your AoE hits on other mobs (Frost Nova, Hellfire,
  Consecration, Multi-Shot...) left their Combat Log lines unused, and a
  stranger's or pet's hit on your target took them and showed as yours.
  Those lines are now used up by your hit on the other mob (not shown).
- Killing blow without a number: the K.O. now also comes when a DoT tick
  or a proc killed (a line of yours in the moment of the death), and for a
  white hit landing up to 2 s after its swing (was 1.6 s). A stranger's
  hit from a moment before can no longer take the killing blow's line.
- Slow white hits (up to 2 s after the swing, seen in game): a hit now
  takes the oldest swing or ability line still open, not the newest. Before,
  the older one ran out of time and the next hit was left out. Swings are
  kept until every hit that may need them has been matched.
- Hunters: your Auto Shot's swing goes with its hit, so the pet's next bite
  no longer takes it (about 4 of 5 such pet numbers are gone).

## 1.14.6

### Fixed
- Cleave (one swing hitting two mobs): the hit on the second mob was left
  out. Once a swing was used up together with its Combat Log line, the
  next line in the same moment was still counted as that swing's.
- Same cause: a poison or weapon proc landing in the same moment as a
  white hit could be left out.

## 1.14.5

### Added
- `/cb last` (with `/cb trace` on): prints the last 5 seconds right away,
  e.g. right after a number that wasn't yours.

### Fixed
- Mode "all enemies" with other players nearby (not grouped): their hits
  on other mobs could take an older Combat Log line or swing of yours and
  show up as your numbers (and yours was left out). Hits on mobs that
  aren't your target now only count with a line of yours from that very
  moment (your AoE makes its line right with the hit); the late matches
  (older swings and lines) are only for your target.
- `/cb` commands only look at the first word, in any case, so
  "/cb Status" or "/cb status now" no longer open the settings.

## 1.14.4

### Fixed
- Bleeds and physical ticks (Rend, Rake) whose hit comes a moment before
  their own line took the line (and swing) of a white hit from just before,
  so that white hit was left out. When a hit lands it now only takes a
  line from its very moment; anything older waits 0.15 s, when its own
  line is there too.

## 1.14.3

### Fixed
- When your hit comes a moment before its own Combat Log line (same
  moment, seen in game), an older hit still waiting for a line (your pet's,
  a group member's) could take that line: yours was left out and theirs
  shown. The line now goes to the waiting hit from its own moment first.
  Helps casters with DoTs and pets most (Warlock, Mage, Priest, Druid,
  Shaman in groups).

## 1.14.2

### Fixed (from a real /cb trace of a Fury warrior, solo)
- A hit whose own Combat Log line comes right behind it (same moment) took
  an older swing instead, and the white hit of that swing was left out
  later. A hit now only takes an exact match the moment it lands; older
  swings and lines are only tried 0.15 s later.
- A dodge, parry or miss of an ability (Bloodthirst dodged) used up a
  swing, so that swing's white hit was left out. A miss in the very moment
  of your cast is now that ability's, and a miss never takes a line.
- Hits landing up to 2 s after their swing (was 1.6 s) still count: a miss
  1.65 s after its swing was left out.
- A hit whose line comes up to 0.5 s late waits for it (was 0.12 s).

## 1.14.1

### Fixed
- The game turns its Combat Log lines off whenever the Combat Log tab gets
  hidden (also when CritBurst's own start switched back to your chat tab).
  CritBurst turned them back on only every 3 s, so hits in that gap were
  left out. Now they go back on right in the next frame, and the regular
  check runs every second.
- The start after login and `/cb start` no longer touch the chat tabs when
  the lines are already on (that only turned them off on the way back).

### Added
- `/cb status`: how often the game turned the lines off and CritBurst
  turned them back on.

## 1.14.0

### Added
- `/cb help` (or `/cb ?`): lists every command with a short description.

### Removed
- The "Start CritBurst" button (and `/cb startbutton`). If your attacks come
  without Combat Log lines, CritBurst says so once in chat instead.

### Changed
- The automatic start after login now clicks the Combat Log tab the way a
  player does (falls back to selecting it in the chat dock), 3 s after
  login, and switches back after 0.5 s.
- `/cb start` says what it found and did: which chat frame is the Combat
  Log, how it was opened, and whether the game's filtered Combat Log
  events were on before and after.

## 1.13.2

### Changed
- Colors tab: a short note under "Auto attacks and abilities in their own
  colors" says what it does together with "Color hits by magic school"
  (and follows both switches).

## 1.13.1

### Fixed
- The live preview on the settings page (and the sample numbers while
  moving positions) didn't use the auto attack / ability colors: its
  normal hits weren't marked as either. Now they're a mix of both, so the
  two colors show right away. (Real fights weren't affected.)

## 1.13.0

### Added
- Colors tab: **Auto attacks and abilities in their own colors** (off by
  default, so nothing changes unless you turn it on). Auto attacks (white
  hits) get one color (default white), abilities another (default
  yellow); both can be picked freely. Crits and mega hits keep their
  colors. With "Color hits by magic school" on, spells and procs of a
  magic school keep their school color; turn that off for one color for
  every ability. The preview shows both.

## 1.12.4

### Added
- After login CritBurst tries to start the Combat Log lines on its own
  (opens the Combat Log tab for a moment, out of combat only). If the game
  wants a real click for it, the start button stays until the lines come
  with your attacks.

## 1.12.3

### Fixed
- In a group many of your hits (spells, poisons, procs, finishers like
  Eviscerate) were left out when the game wasn't sending its Combat Log
  lines (as far as we know, WoW Forever starts them only after the Combat Log tab has been
  shown once after login). A few lines could still come, so the "no lines"
  warning never fired. CritBurst now notices when most of your attack
  casts come without a line, warns once and shows the start button.

### Added
- **Start CritBurst** button (top of the screen) after login, until the
  lines are seen with your attacks: opens the Combat Log tab for a moment
  and switches back. Right-click hides it until the next login,
  `/cb start` does the same as a click, `/cb startbutton` turns it off.
  (Idea from BattleText Forever's start button.)
- `/cb status`: how many of your attack casts came with a line, and
  whether the game says its filtered Combat Log events are on.

## 1.12.2

### Added
- `/cb trace` (was `/cb killtrace`, which still works): also prints the
  2 seconds before a hit on your target that was left out, at most once
  every 3 s. Each hit shows its amount (if the game shows it), which line
  or swing it took and how old that was; casts show the spell name.
- `/cb status` shows the CritBurst version.

## 1.12.1

### Fixed
- Warriors (Rend) and bleeds (Rake, Garrote): a physical tick landing a
  moment after a swing could take that swing, and the white hit landing
  after it was left out (came with 1.12.0).
- A white hit landing with its animation takes its swing's line first, so
  the poison or weapon proc that came with it keeps its own.

## 1.12.0

### Fixed
- The last melee hit on a mob often showed no number and no K.O.: a mob that
  just died can't be attacked anymore, so its killing blow was thrown away
  as "a unit you can't attack". Dead units always pass now.
- K.O. when the game doesn't report the killing blow at all (it stops
  reporting a unit the moment it dies): if a Combat Log line of yours from
  right before the death is still unused, the K.O. shows on its own where
  the mob died.
- Two K.O.s for one kill: a mob could be known under its nameplate and as
  "target" (once its nameplate was gone), and each got its own K.O. Now
  there's one K.O. per mob; both numbers still show.
- Rogues (and every proc): a poison or weapon proc in the same moment as a
  white hit found no line and was left out. Only one line per swing counts
  as the swing's now, the others stay free for procs.
- Poison procs on Sinister Strike and other specials that land with the
  animation are shown (they got only 0.2 s to match before).
- A white hit no longer takes the line of a special attack landing right
  after it, so the special isn't left without one.
- Death checks also run a moment after your target's health changes, in
  case the game sends no other event for the death.

### Added
- `/cb killtrace`: when your target dies, prints what happened in the
  2 seconds before (hits, lines, swings, casts, death, K.O. decision).
- `/cb status` shows why hits were left out (physical / magic, unit you
  can't attack, "Hide small numbers") and how many K.O.s were shown,
  shown on their own, or blocked as doubles.

## 1.11.5

### Fixed
- False "No Combat Log lines are coming" warning: casts out of combat (Mining,
  Skinning, mounting, buffs) no longer count as fighting, and the warning needs
  12 left-out hits in a row with no line for 15 s while you are in combat.
- The warning shows at most once per session ("lines are back" only after it).
- Hits on units you can't attack (e.g. a friendly NPC you target being hit by
  mobs) could use up a Combat Log line of yours and show up as your damage, and
  were always shown in the solo fallback. They are ignored now.
- Size slider snaps in 5% steps, so the presets (85%, 135%) show their real
  value; preset detection no longer trips over float rounding.
- Number format: 999,950 shows as "1.0M" (was "1000k"), 99,960 as "100k".

### Added
- `/cb status`: smart filter state, Combat Log line count, shown/left-out hits.
- `/cb debug` now also prints why a hit was left out and when lines stop or return.

### Changed
- TOC renamed to `CritBurst_Forever.toc` (loads only in WoW Forever), `## Author` added.
