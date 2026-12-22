#!/bin/bash
# Follows a long build. Shows real progress for tools that print something like [12/345] or [ 45%], such as
# swift build, ninja and the Makefiles of CMake. For any other command you see how long it takes.
#
#   ./build.sh swift build
#   ./build.sh cmake --build build
#
# It ends the way your command did, so you can use it in other scripts.
PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"
[ $# -gt 0 ] || { echo "Usage: $0 <command>" >&2; exit 2; }

if [ "$1" != --inside ]; then
  # Without Eiland on this Mac, only the build itself.
  command -v eiland >/dev/null || exec "$@"
  exec eiland run --title "Building $(basename -- "$PWD")" --icon hammer.fill -- /bin/bash "$0" --inside "$@"
fi
shift

steps='\[ *([0-9]+) */ *([0-9]+) *\]' percents='\[ *([0-9]+)% *\]' shown=-1
"$@" 2>&1 | while IFS= read -r line || [ -n "$line" ]; do
  printf '%s\n' "$line"
  if [[ $line =~ $steps ]] && [ "$((10#${BASH_REMATCH[2]}))" -gt 0 ]; then
    percent=$((10#${BASH_REMATCH[1]} * 100 / 10#${BASH_REMATCH[2]}))
  elif [[ $line =~ $percents ]]; then
    percent=$((10#${BASH_REMATCH[1]}))
  else
    continue
  fi
  [ "$percent" != "$shown" ] && [ "$percent" -le 100 ] || continue
  shown=$percent
  # No name needed: inside 'eiland run' it is clear which activity this is about.
  eiland update --progress "$percent" --if-running >/dev/null 2>&1
done
exit "${PIPESTATUS[0]}"
