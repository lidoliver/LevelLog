#!/usr/bin/env bash
# One-time move from the addon's old name (Levelzone) to LevelingJournal, run with WoW CLOSED:
#   * copies the saved data (account-wide and every character) to the new file names and
#     renames the variables inside (LevelzoneDB -> LevelingJournalDB, LevelzoneCharDB ->
#     LevelingJournalCharDB). The old files stay as a backup; nothing is overwritten.
#   * points Interface/AddOns/LevelingJournal at this repo and removes the old Levelzone link.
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
    new="$(dirname "$old")/LevelingJournal.lua"
    if [ -e "$new" ]; then
        echo "skip (already there): ${new#"$forever"/}"
        continue
    fi
    sed -e 's/^LevelzoneDB = /LevelingJournalDB = /' -e 's/^LevelzoneCharDB = /LevelingJournalCharDB = /' \
        "$old" > "$new"
    echo "copied: ${old#"$forever"/} -> LevelingJournal.lua"
    moved=$((moved + 1))
done < <(find "$forever/WTF/Account" -path '*/SavedVariables/Levelzone.lua' -print0)
echo "$moved saved data file(s) copied; the old Levelzone.lua files are kept as a backup."

addons="$forever/Interface/AddOns"
# -L as well as -e: a link to a folder that was moved or renamed counts as "there" too.
if [ -L "$addons/LevelingJournal" ] || [ ! -e "$addons/LevelingJournal" ]; then
    if [ "$(readlink "$addons/LevelingJournal" 2>/dev/null)" != "$repo" ]; then
        ln -sfn "$repo" "$addons/LevelingJournal"
        echo "linked: Interface/AddOns/LevelingJournal -> $repo"
    fi
else
    echo "Interface/AddOns/LevelingJournal is a real folder, not a link: left alone."
fi
if [ -L "$addons/Levelzone" ]; then
    rm "$addons/Levelzone"
    echo "removed the old link: Interface/AddOns/Levelzone"
fi
echo "Done. Start WoW: the addon is now called Leveling Journal (/lj)."
