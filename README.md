# LevelLog

A levelling helper for World of Warcraft: Forever. It tells you which zones fit your level, how
strong the enemies there are, how many quests you have left in each zone, and roughly how much
XP and time those quests are worth.

Quest and NPC data comes from **QuestieDB** (installed with Questie), which LevelLog reads while
the game runs. It doesn't copy that data. LevelLog also learns your own pace (seconds per kill, time
per quest for travel and hand-ins, XP/hour per zone), so its estimates improve as you play. A
quest's time = its estimated kills x your seconds per kill + your fixed time per quest.

Requires: QuestieDB. Early development, see [ROADMAP.md](ROADMAP.md).

## Commands
- `/ll` opens the window on the quests of the zone or dungeon you're in (plan for another level with the arrows).
- `/ll quests` opens the window on the quests of the zone you're in.
- Keybinds: Options > Keybindings > LevelLog (open/close, quests in this zone).
- In the window: click a column title to sort, click a zone to see its quests, click a quest for
  its details: where it starts and where you hand it in (each with a "Pin on map" button),
  objectives with drop chances, and the whole quest chain with what's next. Click a step in the
  chain to jump to it.
- Zones and Dungeons show as picture cards (the zone's map, the dungeon's loading screen), two
  per row. "List view" (bottom right) switches to a sortable table.
- A zone's quests are split into visits: what you can solo now, what's for later ("Back at 31":
  orange/red quests or ones you can't take yet) and elite quests for a group. When the solo
  quests are done, the zone says "Done for now" and when to come back.
- The Quest log tab lists the quests you have: progress, where to go next (the objectives' camp,
  or the hand-in once it's done), XP and where you are in the chain. Click one for its details:
  the whole chain, start and hand-in, a map with where the objectives are, and the rewards.
- Dungeons have their own tab.
- The look: picture tabs across the top, dark wood lists, gold frames, and each quest's Details on
  parchment like the game's own quest page. Only the game's own art is used.
- Quest XP is what Forever really pays: LevelLog reads rewards from your quest log and quest
  windows, and asks the game about dungeon quests near your level and the zone you open
  (Forever gives dungeon quests more than the classic numbers); the rest are scaled.
  `/ll xp` shows how far off the data is. Right-click a dungeon to mark it done (per character); it's hidden
  from then on. Tick "Done and outleveled" to see those again and right-click to unmark.
  Dungeons whose quests you've all done hide by themselves.
- "Starts at" names the place (Sentinel Hill, Goldshire) rather than the quest giver. Names come
  from the area on the world map at that spot (once you've explored it), the nearest flight
  point, or what the game called the place when you last talked to that NPC.
- `/ll zones` best zones for your level. `/ll zones 30` plans ahead for level 30.
- `/ll here` how the zone you're in fits your level.
- `/ll stats` what you've earned in this zone so far, and your quest pace.
- `/ll resetstats` forget this character's zone and pace data.

Credits: [CREDITS.md](CREDITS.md).
