#!/bin/bash
# Shows whether Claude Code is working, waits for you, or is done.
#
#   mkdir -p ~/.claude/hooks && cp claude-code.sh ~/.claude/hooks/
#
# Then add the hooks from README.md in this folder to ~/.claude/settings.json.
# The island shows the name of the folder, and nothing of what you or Claude wrote.

PATH="$PATH:/Applications/Eiland.app/Contents/Helpers"
island() { eiland "$@" --if-running >/dev/null 2>&1; }

# Claude Code sends a description of the event. Every session gets its own place in the island.
session="$(grep -oE '"session_id" *: *"[A-Za-z0-9-]+"' | head -n 1 | cut -d '"' -f 4)"
name="claude-${session:-session}"
folder="$(basename -- "${CLAUDE_PROJECT_DIR:-$PWD}")"

case "${1:-}" in
  start)   island start "$name" --title "Claude" --text "Working in $folder" --icon sparkles ;;
  working) island update "$name" --text "Working in $folder" --icon sparkles --color cyan ;;
  waiting) island update "$name" --text "Waiting for you in $folder" --icon hand.raised.fill --color orange --alert ;;
  done)    island stop "$name" --done ;;
  failed)  island stop "$name" --failed ;;
  gone)    island stop "$name" ;;
esac

# To Claude Code, another number could mean that it has to stop.
exit 0
