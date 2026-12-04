---
description: Show which background Codex or Antigravity runs are still running or finished, and read their results. Use when the user asks about the state or result of a sidekicks task.
argument-hint: "[name]"
---

Check the background runs: $ARGUMENTS

```
<wrapper> status [<name>]
```

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

To be told when a run finishes, do not call `status` repeatedly: run `<wrapper> wait <name>` with `run_in_background: true`.

Each line is a run name followed by `running`, `dead` (the job ended without a result) or `exit=<code> out=<file>`, then the agent and how long the run has taken. With a name, the model, the session id and, after a failure, the end of the error log are shown too.

`<wrapper> clean <name>` or `<wrapper> clean --all` deletes the folders of runs that are not running, reports and session ids included. Run it only when the user asks.

- For a finished run the user asked about, read the `out` file and summarize it. For `audit` and `challenge` runs it is JSON with `summary` and `findings`.
- A non-zero exit, or `exit=0` with an empty or missing report, means something went wrong: read `err<n>.log` (or `review.err`) in `.sidekicks-runs/<name>/` and look for "credits" or "limit".
- A run that stays `running` far longer than expected may be stuck: `<wrapper> tail <name>` shows its latest events and how long ago it last wrote. Stop it with `<wrapper> cancel <name>` if the user agrees.
- A run marked `worktree` has changes in its own worktree that are not in the project yet: `<wrapper> diff <name>` shows them, `land` applies them.
