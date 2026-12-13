# tools (development only, not loaded by the game)

Offline test harness: runs LevelLog's logic under LuaJIT against the QuestieDB you have installed.

- `qdb.lua`: loads QuestieDB's files in TOC order with tiny stand-ins for the WoW API it needs.
- `encoding.lua`: our own stand-in for WoW's `C_EncodingUtil` (base64, zlib via LuaJIT FFI, CBOR).
- `zones-report.lua`: loads LevelLog's files and prints the zone ranking at a few levels.

```
QDB="$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/QuestieDB" \
  luajit tools/zones-report.lua
```
Add `FACTION=Horde` in front for an orc instead of a human.

## Map data (`Data/MapData.lua`)

`gen-mapdata.py` builds `Data/MapData.lua` (map area overlays for fully explored maps, dungeon
loading screens) from WoW Forever's client tables, exported by wago.tools. Rerun it when Forever
gets a patch that changes maps. Find the newest Forever build under `wowf` at
https://wago.tools/builds and use it in both places below (1.60.1.71139 was used last):

```
mkdir -p /tmp/levellog-tables
for t in WorldMapOverlay WorldMapOverlayTile Map LoadingScreens AreaTable; do
  curl -s -o "/tmp/levellog-tables/$t.csv" "https://wago.tools/db2/$t/csv?build=1.60.1.71139"
done
python3 tools/gen-mapdata.py /tmp/levellog-tables 1.60.1.71139
```

## Renaming from LevelingJournal (one time)

The addon was called Levelzone, then Leveling Journal. With WoW closed, `bash tools/rename-saved-data.sh`
copies the saved data to the new names (old files kept as a backup) and switches the
`Interface/AddOns` link from `LevelingJournal` to `LevelLog`. Safe to run twice.
