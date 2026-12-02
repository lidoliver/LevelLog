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

## Phase 2: the window (current)
- [x] Blizzard-style frame (ButtonFrameTemplate + portrait), tabs, ScrollBox lists; Escape closes, draggable
- [x] Zones tab: ranking with columns, level colours, tooltips (range source, elite share, XP split, your stats)
- [x] Quests tab: quests by level, difficulty, length, XP, quest giver, status; tooltips
- [x] Difficulty (level gap + elite) and length (estimated kills) rated separately
- [x] Drop chances from QuestieDB turn item objectives into expected kills (tooltip lists each objective)
- [x] Objective counts read per objective from the text, incl. number words and "bring X's Head" = 1
- [x] Level picker to plan ahead ("Mine" goes back to your level); Dungeons / Done-and-gray filters
- [x] Refreshes on quest accept/turn-in, level up and zone change while open
- [ ] **Tested in game** (Oliver): layout looks right, tabs, scrolling, tooltips, filters

## Phase 3: quest chains
- Full chain for a quest: before/after, what's done, what's next, total XP left
- Which zones a chain passes through
- "Chain of the quest selected in my quest log"

## Backlog
- Time per quest from its kills (now a flat minutes-per-quest), e.g. base time + kills x seconds per kill
- **Wowhead link per quest** (copyable URL; addons can't open a browser). Wowhead has a
  `/forever/` section; check the exact quest URL format in a browser first.
- Minimap / Titan Panel button
- Quest log integration (chain info next to Blizzard's quest log, read-only hooks only)
- Localised zone/quest text check on non-English clients
