#!/bin/bash
# Shows a git push, and whether it arrived.
#
#   cp -n git-push.sh /path/to/your/project/.git/hooks/pre-push
#
# If there is a pre-push already, -n leaves it alone. Git LFS makes one, for example. Then call this script from there.
# Git has nothing that runs after a push. So this starts just before it, does not hold it up, and looks afterwards.
PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"
island() { eiland "$@" --if-running >/dev/null 2>&1; }

# Git tells what it is about to push. Only a branch counts, and not one that you delete: that is all zeros.
branch="" commit=""
while read -r _ new target _; do
  case "$target" in refs/heads/*) [ -z "${new//0/}" ] || { branch="${target#refs/heads/}"; commit="$new"; } ;; esac
done
# Without a name for the other side, such as origin, git does not remember what arrived.
[ -n "$branch" ] && git config "remote.$1.fetch" >/dev/null || exit 0

name="push-$$"
island start "$name" --title "Pushing $branch" --text "$(basename -- "$PWD")" --icon arrow.up.circle.fill
{
  while kill -0 "$PPID"; do sleep 1; done
  if [ "$(git rev-parse --verify --quiet "refs/remotes/$1/$branch")" = "$commit" ]; then
    island stop "$name" --done
  else
    island stop "$name" --failed
  fi
} </dev/null >/dev/null 2>&1 &
exit 0
