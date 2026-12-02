---
name: claude-usage
description: Manage Claude subscription usage for autonomous work. `/claude-usage 80` sets a threshold so autonomous agents pause when the 5-hour or weekly usage reaches it and resume after the reset. Also `/claude-usage` (status) and `/claude-usage off`. Use before long-running or looping autonomous tasks.
---

# Claude Usage Gate

Reads 5-hour and weekly utilization from the Claude Code OAuth usage API and compares it to a
user-set threshold. State lives in `~/.config/claude-usage/config.json`.

```bash
USAGE=~/.claude/skills/claude-usage/scripts/usage.sh
```

The API rate-limits hard (429, ~5 min), so `usage.sh` caches the response for 5 minutes and falls
back to stale data. Readings can lag by up to that long.

## `/claude-usage` commands

| Invocation | Run |
|---|---|
| `/claude-usage` | `bash "$USAGE" status` — show 5h / weekly usage, reset times, threshold |
| `/claude-usage <1-100>` | `bash "$USAGE" set <n>` — pause autonomous work at n% of either window |
| `/claude-usage off` | `bash "$USAGE" set off` — remove the threshold |

Report the script's output as-is, in a line or two.

## Honoring the threshold (autonomous agents)

If a threshold is set, check the gate **before starting each new unit of work** (each loop
iteration, each subtask, each scheduled wakeup):

```bash
bash "$USAGE" gate
```

- Exit 0 (`OK ...`): continue.
- Exit 10 (`PAUSE <seconds> (over N%: ...)`): do not start new work. Wait `<seconds>` (until the
  exceeded window resets, plus a minute), then run the gate again before continuing.
  - In a `/loop` or other self-paced run, use `ScheduleWakeup` with that delay (the runtime clamps
    to 3600s, so re-check the gate on each wake and reschedule if still paused).
  - Otherwise run `bash "$USAGE" wait` with `run_in_background: true`; it blocks until usage is
    back under the threshold and you are notified when it exits.
- If usage can't be read the gate fails open (`OK (usage unavailable ...)`).

When pausing or resuming, send a short `/beacon notify` if the beacon skill is configured, so the
user knows why work stopped.

Finish the unit of work already in progress; the gate only prevents starting new work.
