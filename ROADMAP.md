# Levelzone roadmap

## Phase 1: data and chat commands (current)
- [x] Read QuestieDB through its public API (contract check, zone tables, quest XP)
- [x] Index after login, spread over frames: quests per zone, enemy levels per zone, quest followers
- [x] XP rules: mob XP, gray levels, quest XP drop-off, XP per level (classic values, learned live)
- [x] Zone ranking: game/quest/mob level range, quests left, quest + kill XP, time, levels, fit
- [x] Filter by race/class; mark other-faction zones; dungeons listed separately
- [x] Tracker: XP and active time per zone, kill vs quest XP, minutes per quest
- [x] `/lz zones [level]`, `/lz here`, `/lz stats`, `/lz resetstats`
- [ ] **Tested in game** (Oliver): loads without errors, numbers look sane, tracker records

## Phase 2: the window
- Blizzard-style frame (ButtonFrameTemplate), tabs, ScrollBox lists
- Zones tab: the ranking with columns and tooltips (elite share, your measured XP/h)
- Zone quests tab: quests by level, difficulty colour, status, XP
- Level picker to plan ahead

## Phase 3: quest chains
- Full chain for a quest: before/after, what's done, what's next, total XP left
- Which zones a chain passes through
- "Chain of the quest selected in my quest log"

## Backlog
- **Wowhead link per quest** (copyable URL; addons can't open a browser). Wowhead has a
  `/forever/` section; check the exact quest URL format in a browser first.
- Minimap / Titan Panel button
- Quest log integration (chain info next to Blizzard's quest log, read-only hooks only)
- Localised zone/quest text check on non-English clients
