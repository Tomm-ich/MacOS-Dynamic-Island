#!/bin/bash
# Follows a run of GitHub Actions, with the number of steps that are done.
#
#   ./github-actions.sh               the newest run of the branch you are on
#   ./github-actions.sh 1234567890    one run, by the number in its web address
#
# Needs gh, the command of GitHub, and a folder with a project from GitHub. Control-C stops looking: the run goes on.
set -u
PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"
island() { eiland "$@" --if-running >/dev/null 2>&1 || true; }

command -v gh >/dev/null || { echo "This needs gh. See https://cli.github.com" >&2; exit 1; }
run="${1:-$(gh run list --branch "$(git branch --show-current)" --limit 1 --json databaseId --jq '.[0].databaseId')}"
case "$run" in '' | *[!0-9]*) echo "There is no run to follow." >&2; exit 1 ;; esac

name="github-$run"
trap 'island stop "$name"' EXIT
trap 'exit 130' INT TERM HUP
island start "$name" --title "GitHub Actions" --icon gearshape.fill

# In one line: how it goes, how it ended, steps done, all steps, and the name, which can have any character in it.
question='([.jobs[].steps[]?]) as $steps | [.status, .conclusion, ([$steps[] | select(.status == "completed")] | length),
  ($steps | length), .workflowName] | map(tostring) | join("|")'
misses=4   # The first time it must work. After that, a short loss of the connection is no reason to give up.
while true; do
  if answer="$(gh run view "$run" --json status,conclusion,jobs,workflowName --jq "$question")"; then
    misses=0
    IFS='|' read -r status conclusion ready total title <<< "$answer"
    [ "$status" != completed ] || break
    progress=unknown text="Waiting for its turn"
    [ "$total" = 0 ] || progress=$((ready * 100 / total)) text="$ready of $total steps"
    island update "$name" --title "$title" --text "$text" --progress "$progress"
  else
    misses=$((misses + 1)); [ "$misses" -lt 5 ] || exit 1
  fi
  sleep 10
done

echo "$title: $conclusion"
case "$conclusion" in
  success) island stop "$name" --done ;;
  cancelled | skipped | neutral) ;;
  *) island stop "$name" --failed; exit 1 ;;
esac
