#!/bin/bash
# Copies what is new or changed in a folder to another disk, and shows how far it is.
#
#   ./backup.sh ~/Documents /Volumes/Backup/Documents
#
# Both folders must exist, so that a disk you forgot to connect does not fill up your Mac. A file that changed replaces
# the older copy. Nothing is deleted: what you threw away stays in the backup.
set -uo pipefail
PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"
island() { eiland "$@" --if-running >/dev/null 2>&1 || true; }

[ $# = 2 ] && [ -d "$1" ] && [ -d "$2" ] || { echo "Usage: $0 <folder> <existing folder for the backup>" >&2; exit 2; }
from="$(CDPATH='' cd -- "$1" && pwd -P)" && to="$(CDPATH='' cd -- "$2" && pwd -P)" || exit 1
case "$to/" in "${from%/}"/*) echo "The backup cannot be inside the folder itself." >&2; exit 2 ;; esac

name="backup-$$"
trap 'island stop "$name"' EXIT
trap 'exit 130' INT TERM HUP
island start "$name" --title "Backup" --text "Looking for changes" --icon externaldrive.fill

# First without copying anything, to know how much there is to do. %l is the size of a file, and %b makes
# rsync report it when the file is there, not when it begins.
copy() { rsync -a --out-format='%l %b' "$@" "$from/" "$to/"; }
total="$(copy --dry-run 2>/dev/null | awk '{ sum += $1 } END { printf "%.0f", sum }')"

copy | {
  copied=0 shown=-1
  while read -r size _; do
    case "$size" in '' | *[!0-9]*) continue ;; esac
    copied=$((copied + size)) percent=$((total > 0 ? copied * 100 / total : 100))
    [ "$percent" -gt "$shown" ] && [ "$percent" -le 100 ] || continue
    shown=$percent
    island update "$name" --text "Copying $(basename -- "$from")" --progress "$percent"
  done
}
result=${PIPESTATUS[0]}
[ "$result" = 0 ] && island stop "$name" --done || island stop "$name" --failed
exit "$result"
