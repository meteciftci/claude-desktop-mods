---
description: Continue an existing Codex or Antigravity session by run name, keeping its context. Use for follow-ups such as fixing a build error or review findings in work the sidekick already did.
argument-hint: "<name> [write|read] <follow-up>"
---

Continue an existing Codex session: $ARGUMENTS

```
<wrapper> resume <name> write|read "<follow-up>"
```

- Use the same run name as the original `run`; run `status` first if you are unsure of the name or whether it has finished. A session can only be resumed after its previous run ended.
- Codex remembers the earlier conversation, so send only what is new: the failing test output, the findings to fix. Do not re-explain the task.
- A smaller model or lower effort (`-m`, `-e`) is usually enough for a small follow-up.
- A worktree run goes on in its own worktree, so build and test the follow-up there (`.sidekicks-runs/<name>/wt`), then `land` it.
- When it finishes, build and test again yourself.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

The command returns immediately and the job continues in the background. Right after it starts, run `<wrapper> wait <name>` with the Bash tool and `run_in_background: true`, so you are notified when the run finishes; do not poll `status` and do not wait for the user to ask. Then tell the user the run name and carry on with other work. When the notification arrives, read the result and continue. For the full workflow, output files and pitfalls, see the `sidekicks:workflow` skill.
