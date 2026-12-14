# Credits

## Borrowed code
*None yet.*

## Data used at runtime (not copied)
- **QuestieDB** by the Questie team (code: Logonz; data: Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler,
  Cheeq, TechnoHunter, Yttrium and many others). LevelLog requires the player to install QuestieDB
  and calls its public API (`LibQuestieDB`, `src/api.lua`) while the game runs: quests, NPCs, items,
  zone tables, quest XP. None of its code or data is copied into this addon.
  Its LICENSE.md: GPL-3.0 for new contributions; older data partly "all rights reserved", which is
  why we read it in place instead of copying it (checked 2026-12-02, QuestieDB 1.1.9).
  https://github.com/Questie/Questie
- **Drop chances** (read from QuestieDB's support tables, not copied): `QuestieItemDropCorrections`
  (Questie's hand corrections), cmangos data, and Wowhead data that Questie's own scripts collected.
  LevelLog looks them up in the same order Questie does (corrections, then cmangos, then Wowhead),
  following the reasoning in the comments of Questie's `Database/DropTables/dropDB.lua` (GPL-3.0).
  We read that file to understand the order; the lookup in `Source.DropChance` is our own code.

## Game facts
- **Warcraft Wiki** (warcraft.wiki.gg), pages "Mob experience", "Quest experience" and
  "Experience to level": the classic XP rules in `Rules.lua` (mob XP formula, zero-difference
  values, gray levels, quest XP drop-off, XP per level). Only the facts and numbers are used;
  the code and wording are ours.
- **Blizzard UI source** (Gethe/wow-ui-source, `forever` branch): reference only. The level colour
  thresholds in `Rules.ColorKey` match the game's own (`DifficultyUtil.GetRelativeDifficultyColor`)
  so colours agree with the quest log; written by us, nothing pasted.
  `MapUtil.FindBestAreaNameAtMouse` showed which API names the area under the world map cursor
  (`C_MapExplorationInfo.GetExploredAreaIDsAtPosition` + `C_Map.GetAreaInfo`); `Map.lua` calls
  those game functions with its own code. Flight point names: `C_TaxiMap.GetTaxiNodesForMap`,
  as used by Blizzard's `FlightPointDataProvider`; same, API only.

- **Blizzard game art** used by reference (loaded from the game's own files, nothing copied
  into this addon): zone map tiles via `C_Map.GetMapArtLayerTextures` plus the explored-area
  overlays via `C_MapExplorationInfo.GetExploredMapTextures` (how Blizzard's
  `MapExplorationDataProvider` tiles and crops them was read for reference); the profession skill
  bar atlases (`Professions-skillbar-bg/-frame/-mask`); `GossipFrame\AvailableQuestIcon` and
  `ActiveQuestIcon`, `RaidFrame\ReadyCheck-Ready`, `TargetingFrame\UI-TargetingFrame-Skull`,
  the `auctionhouse-icon-favorite` atlas, `Tooltips\UI-Tooltip-Border`, `Common\WhiteIconFrame`,
  `Icons\INV_Misc_Book_07` (the addon's icon in the AddOns list and the window portrait; picked to
  differ from Dungeon Journal's `INV_Misc_Book_09`)
  (reward item border, tinted by quality); reward item icons from the game per item. How Blizzard's
  `ProfessionsRankBarTemplate` layers its bar was read for reference; `Art.lua` is our own code.
  The window's theme (`Theme.lua`) draws only game art by atlas name: `questlog-reward-top-frame`
  (wood bands), `QuestDetailsBackgrounds` (parchment), `questlog-frame` (gold frames, cut in nine
  pieces by our own code), `banner-smallfiligree`, `campaign_headericon_open/closed`,
  `questlog-icon-checkmark-yellow`, the Group Finder pictures `groupfinder-button-questing`,
  `-dungeons`, `-custom-pve`, `-scenarios` and `-delves` (tabs), and the `ObjectiveFont` style.
  Blizzard's `QuestMapFrame.xml` was read for which art and fonts its quest log uses.
  The on-screen quest tracker (`QuestTracker.lua`) and tracked World Map pins (`WorldMapPins.lua`,
  `WorldMapPins.xml`) call Blizzard's own `ui-questtracker-primary-objective-header`,
  `UI-QuestTracker-Secondary-Objective-Header`, `ui-questtrackerbutton-*` and `minimal-scrollbar-*` atlases,
  `ObjectiveTrackerHeaderFont` / `ObjectiveTrackerFont13` / `ObjectiveTrackerLineFont`,
  `Cursor\Attack`, `Cursor\LootAll` and `WorldMap\GEAR_64GREY`, `QuestObjectiveItemButtonTemplate`, and
  `MapCanvasDataProviderMixin` / `MapCanvasPinMixin` (Blizzard's `Blizzard_ObjectiveTracker` and
  `Blizzard_SharedMapDataProviders` were read for reference only).
- **OneMoreQuest** by Vidlec (https://github.com/Vidlec/OneMoreQuest, GPL-3.0): inspiration for the
  window's look only: dark wood lists, zone bars on the quest page's wood strip, gold frames, a
  parchment quest page and picture tabs from the Group Finder. Its files were read to see which game
  art it draws; none of its code, images or data are used, and `Theme.lua` is written from scratch.

- **WoW Forever client tables** (Blizzard's game data), build 1.60.1.71139, as exported by
  **wago.tools** (https://wago.tools/db2): `WorldMapOverlay`, `WorldMapOverlayTile`, `Map`,
  `LoadingScreens`, `AreaTable`. `tools/gen-mapdata.py` (our own) reformats them into
  `Data/MapData.lua`: every map area overlay (fully explored maps) and each dungeon's loading
  screen. Approved by Oliver as a source (2026-12-02). A few loading screen files were
  downloaded from wago.tools once to measure where the picture sits in them (the crop in
  `Art.LoadingScreenCrop`); no image files are included in LevelLog. Leatrix Maps' reveal data was *not*
  used: it has no license.

## Inspiration
- **Dungeon Journal** by Exehn (CurseForge: dungeonjournal): the idea of zone art behind headers
  and a small map with quest markers came from looking at it. It has no license, so none of its
  code or its own images (`Media/*.tga`) are used; we only checked which *Blizzard* textures it
  shows, to learn which ones exist on the Forever client.
  Its card page (two dungeons per row with picture, levels and quests) inspired our card view.
  Reading how it shows quest XP taught us that on Forever, `C_QuestLog.RequestLoadQuestByID`
  followed by `GetQuestLogRewardXP` gives the real reward for quests not in your log; our
  `QuestXP.lua` is our own code using those Blizzard functions. Its table of Forever quest XP
  values (`Data/QuestRewards.lua`) is *not* used.

## Tools and references (used while developing, not shipped)
- **Ketho/vscode-wow-api**: WoW API type annotations for lua-language-server. Ketho, MIT.
  https://github.com/Ketho/vscode-wow-api
