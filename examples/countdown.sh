#!/bin/bash
# Counts down to something, and shows it only when it comes near.
#
#   ./countdown.sh "Train to Utrecht" 18:40
#   ./countdown.sh "Theater" "2027-06-01 20:15" 90      from 90 minutes before, instead of 60
#
# The same title again changes the time. Eiland keeps the plan, also when you restart your Mac, so nothing has to stay
# open. To call it off, right-click the island and choose Call Off a Planned Activity.
set -eu
PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"

title="${1:-}" when="${2:-}" before="${3:-60}"
case "$before" in *[!0-9]* | 0) title="" ;; esac
[ -n "$title" ] && [ -n "$when" ] || { echo "Usage: $0 <title> <time> [minutes before]" >&2; exit 2; }

seconds() { date -j "$@" "$when:00" +%s 2>/dev/null || { echo "Write the time as 18:40 or \"2027-06-01 18:40\"." >&2; exit 2; }; }
now="$(date +%s)"
case "$when" in
  *-*) end="$(seconds -f '%Y-%m-%d %H:%M:%S')" ;;
  *)
    end="$(seconds -f '%H:%M:%S')"
    # That time has been today, so it is about tomorrow.
    [ "$end" -gt "$now" ] || end="$(seconds -v+1d -f '%H:%M:%S')" ;;
esac
moment() { date -j -f %s "$1" '+%Y-%m-%d %H:%M'; }
start=$((end - 10#$before * 60))
name="countdown-$(printf %s "$title" | cksum | cut -d ' ' -f 1)"

# Here an error is welcome: without Eiland there is nobody to keep the plan.
if [ "$start" -gt $((now + 60)) ]; then
  eiland start "$name" --title "$title" --icon calendar --until "$(moment "$end")" --at "$(moment "$start")" --alert
  echo "The island shows it from $(moment "$start")."
else
  eiland start "$name" --title "$title" --icon calendar --until "$(moment "$end")"
fi
