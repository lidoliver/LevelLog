# Credits

## Borrowing policy
We do not copy anyone's code, art or text without first checking that its license allows it.
If we do borrow, we **always** credit it: here, and in a comment at the spot it's used.
No license means all rights reserved, so we don't copy it. We read it to learn and write our own, or we ask the author.

Each borrowed item gets an entry like this:

```
### <what we took>
- Source:  <URL, exact file, commit/version>
- Author:  <name / handle>
- License: <SPDX id> (checked <date>)
- Used in: <our file(s)>
- Changes: <what we modified>
```

## Borrowed code
*None yet.*

## Data used at runtime (not copied)
- **QuestieDB** by the Questie team (code: Logonz; data: Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler,
  Cheeq, TechnoHunter, Yttrium and many others). Levelzone requires the player to install QuestieDB
  and calls its public API (`LibQuestieDB`, `src/api.lua`) while the game runs: quests, NPCs, items,
  zone tables, quest XP. None of its code or data is copied into this addon.
  Its LICENSE.md: GPL-3.0 for new contributions; older data partly "all rights reserved", which is
  why we read it in place instead of copying it (checked 2026-12-02, QuestieDB 1.1.9).
  https://github.com/Questie/Questie
- **Drop chances** (read from QuestieDB's support tables, not copied): `QuestieItemDropCorrections`
  (Questie's hand corrections), cmangos data, and Wowhead data that Questie's own scripts collected.
  Levelzone looks them up in the same order Questie does (corrections, then cmangos, then Wowhead),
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

## Tools and references (used while developing, not shipped)
- **Ketho/vscode-wow-api**: WoW API type annotations for lua-language-server. Ketho, MIT.
  https://github.com/Ketho/vscode-wow-api
