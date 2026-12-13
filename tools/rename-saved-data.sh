#!/usr/bin/env bash
# One-time move from the addon's old name (LevelingJournal) to LevelLog, run with WoW CLOSED:
#   * copies the saved data (account-wide and every character) to the new file names and
#     renames the variables inside (LevelingJournalDB -> LevelLogDB, LevelingJournalCharDB ->
#     LevelLogCharDB). The old files stay as a backup; nothing is overwritten.
#   * points Interface/AddOns/LevelLog at this repo and removes the old LevelingJournal link.
# Rename the project folder first if you want to: the link goes to wherever this script lives.
# Usage: bash tools/rename-saved-data.sh [path to the _forever_ folder]
set -euo pipefail

forever="${1:-$HOME/Games/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_}"
repo="$(cd "$(dirname "$0")/.." && pwd)"

if pgrep -f '_forever_.Wow\.exe' >/dev/null; then
    echo "WoW is still running. Close it completely (WoW writes its saved data on exit), then run this again."
    exit 1
fi
[ -d "$forever/WTF" ] || { echo "No WTF folder in: $forever"; exit 1; }

moved=0
while IFS= read -r -d '' old; do
    new="$(dirname "$old")/LevelLog.lua"
    if [ -e "$new" ]; then
        echo "skip (already there): ${new#"$forever"/}"
        continue
    fi
    sed -e 's/^LevelingJournalDB = /LevelLogDB = /' -e 's/^LevelingJournalCharDB = /LevelLogCharDB = /' \
        "$old" > "$new"
    echo "copied: ${old#"$forever"/} -> LevelLog.lua"
    moved=$((moved + 1))
done < <(find "$forever/WTF/Account" -path '*/SavedVariables/LevelingJournal.lua' -print0)
echo "$moved saved data file(s) copied; the old LevelingJournal.lua files are kept as a backup."

addons="$forever/Interface/AddOns"
# -L as well as -e: a link to a folder that was moved or renamed counts as "there" too.
if [ -L "$addons/LevelLog" ] || [ ! -e "$addons/LevelLog" ]; then
    if [ "$(readlink "$addons/LevelLog" 2>/dev/null)" != "$repo" ]; then
        ln -sfn "$repo" "$addons/LevelLog"
        echo "linked: Interface/AddOns/LevelLog -> $repo"
    fi
else
    echo "Interface/AddOns/LevelLog is a real folder, not a link: left alone."
fi
if [ -L "$addons/LevelingJournal" ]; then
    rm "$addons/LevelingJournal"
    echo "removed the old link: Interface/AddOns/LevelingJournal"
fi
echo "Done. Start WoW: the addon is now called LevelLog (/ll)."
