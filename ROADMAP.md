# LevelLog roadmap

## Phase 1: data and chat commands (done)
- [x] Read QuestieDB through its public API (contract check, zone tables, quest XP)
- [x] Index after login, spread over frames: quests per zone, enemy levels per zone, quest followers
- [x] XP rules: mob XP, gray levels, quest XP drop-off, XP per level (classic values, learned live)
- [x] Zone ranking: game/quest/mob level range, quests left, quest + kill XP, time, levels, fit
- [x] Filter by race/class; mark other-faction zones; dungeons listed separately
- [x] Tracker: XP and active time per zone, kill vs quest XP, minutes per quest
- [x] `/ll zones [level]`, `/ll here`, `/ll stats`, `/ll resetstats`
- [x] Tested in game (Oliver, 2026-12-02)

## Phase 2: the window (built, testing)
- [x] Blizzard-style frame (ButtonFrameTemplate + portrait), tabs, ScrollBox lists; Escape closes, draggable
- [x] Zones tab: ranking with columns, level colours, tooltips (range source, elite share, XP split, your stats)
- [x] Quests tab: quests by level, difficulty, length, XP, quest giver, status; tooltips
- [x] Difficulty (level gap + elite) and length (estimated kills) rated separately
- [x] Drop chances from QuestieDB turn item objectives into expected kills (tooltip lists each objective)
- [x] Objective counts read per objective from the text, incl. number words and "bring X's Head" = 1
- [x] Level picker to plan ahead ("Mine" goes back to your level); Outleveled / Done-and-gray filters
- [x] Refreshes on quest accept/turn-in, level up and zone change while open
- [x] Zones list hides the other faction's zones, cities (few enemies: Stormwind, Moonglade...), zones too high
- [x] "Outleveled" checkbox shows outlevelled zones (hidden by default)
- [x] Default order by zone level; click any column title to sort by it (remembered per list)
- [x] Map pins on quest giver / object / turn-in (tracked, world map opens on that zone), from the Details tab
- [x] Rare drops (<5%) shown but not counted as kills; numbered items (book pages) count 1 each
- [x] Keybinds (Bindings.xml): open/close, quests in this zone
- [x] Dungeons tab: hidden when no quests are left; right-click to mark done/not done (per character)
- [x] Quest time = fixed time per quest + kills x seconds per kill; both learned (kill gaps from the
      XP bar; active time minus killing time per quest), blended with defaults from the first kill
- [x] Zone progress bar (top of the Quests tab): quests done, realistic XP/time left, finish level, next zone
      (`Zones.Progress` plays the remaining quests in level order and skips ones that turn gray)
- [x] Confirmed on Forever (Oliver, 2026-12-02): C_Map.GetMapLevels gives zone level ranges
- [x] Kill XP from the XP bar, not chat text: every gain that isn't a quest reward = one kill (sorted 1 s later, works in either event order)
- [ ] **Tested in game** (Oliver): layout, sorting, filters, map pin lands on the quest giver

## Phase 3: quest chains
- [x] Details tab: click a quest for start/turn-in (place names + "Pin on map" each), objectives,
      and the full chain: before/after, what's done, next step(s) incl. branches, XP left
- [x] Place names instead of NPC names ("Starts at"): learned subzone > explored map area >
      nearest flight point > zone with coordinates
- [x] Which zones a chain passes through (Zone column in the chain list)
- [x] Confirmed on Forever (Oliver, 2026-12-02): flight point and map area names work
- [ ] **Tested in game** (Oliver): Details layout, both pin buttons
- ~~"Chain of the quest selected in my quest log"~~ dropped: not needed (Oliver)
- [x] Quest log tab (Oliver, instead of hooking Blizzard's quest log): your quests with level,
      zone, progress from the game, where to go (objective camp or hand-in), XP, chain step;
      click = Details. Details: rewards row (money, items, choose-one items with tooltips from the
      game; reputation from QuestieDB), objective camp names in the map legend, "< Back" returns
      to the tab you came from.
- [ ] **Tested in game** (Oliver): Quest log tab and rewards
- [x] Quest log tab looks like the game's quest log (Oliver, 2026-12-13): your own log headers (fold
      with +/-, remembered), difficulty-coloured titles with a check when done, objective lines with
      a dash, then "Go to:" or "Ready for turn-in:"; chain step and XP on the right; quest log
      background. Column sorting dropped on this tab (the game's order instead).
- [ ] **Tested in game** (Oliver): new quest log look

## Phase 5: the whole window themed (2026-12-13, look inspired by OneMoreQuest)
- [x] `Theme.lua`: dark wood behind the lists, wood bands (list column headers, quest log zone
      headers with the campaign fold icons), gold frames (cards: bronze / gold when recommended /
      green where you are; zone banner; Details map and chain panel), soft gold hover with a gold edge.
- [x] Picture tabs from the Group Finder across the top (open tab in colour with a gold line, others
      dimmed; Quest log shows "12/25"); Blizzard's bottom tabs removed. Window 64 px taller.
- [x] Details is a quest page: wood strip with title and facts, filigree, parchment below with ink
      text (names in blue ink), engraved rule, map and chain in gold frames.
- [ ] **Tested in game** (Oliver): restart the game (new file `Theme.lua`), check every tab
- [x] Opening the window (keybind or `/ll`) shows the Quests tab of the zone or dungeon you're in
      (Oliver, 2026-12-13); unknown places keep the last tab. `Source.CurrentZone` now finds a dungeon on
      any floor: QuestieDB maps only the first floor, so it tries the floor's map group, then the
      instance's name. Offline: all 43 mapped dungeon maps resolve; floor and name fallbacks simulated.
- [ ] **Tested in game** (Oliver): open in a zone, in a dungeon (also a lower floor, e.g. SM Library)
- [x] No stutter on first open: quests are worked out in the background after login (4 ms per
      frame, Quests.WarmUp → LL_QUESTS_WARM), then the hidden window is built; dungeon XP
      lookups wait for the warm-up. Offline: one 200 ms freeze → ~53 frames of at most ~9 ms.
- [ ] **Tested in game** (Oliver): first open is smooth
- [x] Chains folded on the Quests tab (Oliver, 2026-12-03): one row per chain, the first or current
      step; later locked steps hide behind it (`Chains.Fold`), "Chain" column shows "step of length",
      click = Details with the whole chain. Locked steps whose
      chain started in another zone stay listed; quests you can take in parallel all stay.
      Offline: Westfall at 12 goes from 47 rows to 21.
- [ ] **Tested in game** (Oliver): folded chains on the Quests tab

## Phase 4: looks (incremental, inspired by Dungeon Journal; Blizzard art only)
- [x] Step 1: zone banner on the Quests tab (zone map art + name, range, progress), mini map on
      the Details tab with ! start / ? hand-in markers (click = pin), profession-style progress
      bar, icons in lists (quest status, elite skull, recommended star)
- [ ] **Tested in game** (Oliver): step 1
- [x] Step 2: objective locations on the Details map (dot per spawn of what you kill, loot or use,
      colour per objective, legend); fully explored maps (Data/MapData.lua from Blizzard's
      overlay tables via wago.tools, tools/gen-mapdata.py); dungeon loading screens in the data
- [ ] **Tested in game** (Oliver): step 2
- [x] Step 3: Zones and Dungeons tabs as picture cards, 2 per row (zone map / dungeon loading
      screen cropped to its picture, name, levels, enemies, quests, XP, time, fit); "List view" /
      "Card view" button bottom right (list keeps column sorting); Forever has no Adventure Guide
      data, so loading screens from Data/MapData.lua
- [ ] **Tested in game** (Oliver): step 3

## Fixes
- [x] Quest XP read from the game (QuestXP.lua): QuestieDB's XP is classic's, Forever pays dungeon
      quests a bonus. Real rewards from the quest log, quest giver and hand-in windows; unseen
      quests scaled by the median ratio for their kind (done in a dungeon or not). `/ll xp`.
      Also asks the game in the background (RequestLoadQuestByID + GetQuestLogRewardXP, 12/s):
      dungeon quests near your level after login and on level-up, the zone and quest you open.
- [ ] **Tested in game** (Oliver): quest XP
- [x] Zone visits: a zone's quests split into now (solo, at most +2 levels), later (orange/red or
      not yet; "Back at N") and group (elite, and chains waiting on them). Zones tab Fit "Back at
      31", banner "Done for now", tooltip counts. Dungeons unchanged (all group content).
- [ ] **Tested in game** (Oliver): zone visits (Hillsbrad after Battle of Hillsbrad step 5)
- [ ] Maybe: list quests done inside a dungeon but filed under an outdoor zone (65, e.g. The
      Defias Brotherhood) on the dungeon's card too
- [ ] Maybe: quest-page parchment on the Details tab

## Backlog
- **Wowhead link per quest** (copyable URL; addons can't open a browser). Wowhead has a
  `/forever/` section; check the exact quest URL format in a browser first.
- Minimap / Titan Panel button
- Localised zone/quest text check on non-English clients

## Rename (2026-12-02)
- [x] Levelzone -> **Leveling Journal** (folder/TOC `LevelingJournal`, saved data
      `LevelingJournalDB`/`LevelingJournalCharDB`, `/lj` with `/lz` kept, book icon
      `INV_Misc_Book_07`). Keybind ids stay `LEVELZONE_*` so bound keys survive.
      `tools/rename-saved-data.sh` moves the saved data and the AddOns link (WoW closed).
- [x] Project folder `~/Projects/LevelingJournal` and GitHub repo `lidoliver/LevelingJournal` renamed (Oliver)

## Rename and dungeon fix (2026-12-13)
- [x] Leveling Journal -> **LevelLog** (folder/TOC `LevelLog`, saved data `LevelLogDB`/`LevelLogCharDB`,
      `/ll` with `/lj` and `/lz` kept, internal messages `LL_*`). Keybind ids still `LEVELZONE_*`.
      `tools/rename-saved-data.sh` copies the saved data and moves the AddOns link (WoW closed).
- [x] Project folder `~/Projects/LevelLog` and GitHub repo `lidoliver/LevelLog` renamed (Claude, at Oliver's request)
- [x] Fix: `Tracker.lua:110` error in dungeons ("boolean test on a secret boolean value"). During
      chat lockdown (boss fights, M+, battlegrounds) `UnitIsAFK` returns a secret value; the active-time
      ticker now treats a flag it can't read as false.
- [ ] **Tested in game** (Oliver): no LevelLog errors in BugSack after a dungeon run
