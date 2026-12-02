# Levelzone roadmap

## Phase 1: data and chat commands (done)
- [x] Read QuestieDB through its public API (contract check, zone tables, quest XP)
- [x] Index after login, spread over frames: quests per zone, enemy levels per zone, quest followers
- [x] XP rules: mob XP, gray levels, quest XP drop-off, XP per level (classic values, learned live)
- [x] Zone ranking: game/quest/mob level range, quests left, quest + kill XP, time, levels, fit
- [x] Filter by race/class; mark other-faction zones; dungeons listed separately
- [x] Tracker: XP and active time per zone, kill vs quest XP, minutes per quest
- [x] `/lz zones [level]`, `/lz here`, `/lz stats`, `/lz resetstats`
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

## Backlog
- **Wowhead link per quest** (copyable URL; addons can't open a browser). Wowhead has a
  `/forever/` section; check the exact quest URL format in a browser first.
- Minimap / Titan Panel button
- Localised zone/quest text check on non-English clients
