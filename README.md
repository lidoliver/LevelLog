# Levelzone

A levelling helper for World of Warcraft: Forever. It tells you which zones fit your level, how
strong the enemies there are, how many quests you have left in each zone, and roughly how much
XP and time those quests are worth.

Quest and NPC data comes from **QuestieDB** (installed with Questie), which Levelzone reads while
the game runs. It doesn't copy that data. Levelzone also learns your own pace (XP/hour per zone,
minutes per quest), so its estimates improve as you play.

Requires: QuestieDB. Early development, see [ROADMAP.md](ROADMAP.md).

## Commands
- `/lz` opens the window (Zones and Quests tabs, plan for another level with the arrows).
- `/lz quests` opens the window on the quests of the zone you're in.
- `/lz zones` best zones for your level. `/lz zones 30` plans ahead for level 30.
- `/lz here` how the zone you're in fits your level.
- `/lz stats` what you've earned in this zone so far, and your quest pace.
- `/lz resetstats` forget this character's zone and pace data.

Credits and borrowing policy: [CREDITS.md](CREDITS.md).
