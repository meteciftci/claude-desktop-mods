---
description: Stop a running Codex or Antigravity background run started with sidekicks. Use when the user asks to cancel, stop or abort such a run.
argument-hint: "<name>"
---

Stop a background run: $ARGUMENTS

```
<wrapper> cancel <name>
```

- If no name was given, run `<wrapper> status` first. With exactly one running run, cancel it; otherwise ask which one.
- The job and the processes it started are stopped, and the run shows `exit=130 error=cancelled`.
- A cancelled `write` run may have left files half changed: check `git status` and `git diff`, and tell the user. Do not revert anything unasked. For a worktree run the half changes are only in its worktree; offer `clean` to drop them or `diff` to look at them.
- `resume` works afterwards only if `status <name>` shows a session id. Otherwise start the task again with `run`.
- A `wait` still running for that name ends by itself.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).
