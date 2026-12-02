# tools (development only, not loaded by the game)

Offline test harness: runs Levelzone's logic under LuaJIT against the QuestieDB you have installed.

- `qdb.lua`: loads QuestieDB's files in TOC order with tiny stand-ins for the WoW API it needs.
- `encoding.lua`: our own stand-in for WoW's `C_EncodingUtil` (base64, zlib via LuaJIT FFI, CBOR).
- `zones-report.lua`: loads Levelzone's files and prints the zone ranking at a few levels.

```
QDB="$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/QuestieDB" \
  luajit tools/zones-report.lua
```
Add `FACTION=Horde` in front for an orc instead of a human.
