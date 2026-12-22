# Examples

Small scripts that put something useful in the island through the [`eiland` command](../docs/GUIDE.md#terminal). Each one is short enough to read before you use it.

| Script | What you see in the island |
|---|---|
| [`claude-code.sh`](claude-code.sh) | Whether Claude Code is working, waits for you, or is done |
| [`github-actions.sh`](github-actions.sh) | A run of GitHub Actions, with the number of steps that are done |
| [`backup.sh`](backup.sh) | How far the backup of a folder is |
| [`build.sh`](build.sh) | How far a long build is, or how long it takes |
| [`git-push.sh`](git-push.sh) | A push, and whether it arrived |
| [`countdown.sh`](countdown.sh) | The time that is left, from an hour before something begins |

## Try one

The scripts come with the source code of Eiland:

```bash
git clone https://github.com/Tomm-ich/MacOS-Dynamic-Island.git && cd MacOS-Dynamic-Island/examples
./build.sh sleep 5
```

The top of every script tells how to use it.

- **You need** Eiland 3.2 or later in your Applications folder. `github-actions.sh` also needs [`gh`](https://cli.github.com), the command of GitHub.
- **Is Eiland not open?** Then the scripts do their work without it. Only `countdown.sh` tells you, because Eiland is the one that keeps the plan.
- **What others can see.** The island shows names of folders and branches, never a password or what is in a file.

## Claude Code

Copy the script:

```bash
mkdir -p ~/.claude/hooks && cp claude-code.sh ~/.claude/hooks/
```

Then add this to `~/.claude/settings.json`. Do you have `"hooks"` in there already? Add these lines to it.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh start" }] }],
    "PostToolUse": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh working" }] }],
    "Notification": [{ "matcher": "permission_prompt|elicitation_dialog", "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh waiting" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh done" }] }],
    "StopFailure": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh failed" }] }],
    "Interrupt": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh gone" }] }],
    "SessionEnd": [{ "hooks": [{ "type": "command", "command": "~/.claude/hooks/claude-code.sh gone" }] }]
  }
}
```

`Interrupt` needs Claude Code 2.1.335 or later, so leave that line out in an older version. Claude Code reports a question about six seconds after it appears, so you only hear about the ones you did not answer yet. The [documentation of Claude Code](https://code.claude.com/docs/en/hooks) explains all hooks.

## Make your own

Two lines are enough:

```bash
eiland start laundry --title "Laundry" --icon washer.fill --until 45m --if-running
eiland update laundry --text "Hang it out" --alert --if-running
```

With `--if-running` a script goes on as usual when Eiland is not open. The [guide](../docs/GUIDE.md#all-commands) has all commands and options.

Did you make something that others can use? [Send it in](../CONTRIBUTING.md).
