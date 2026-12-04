---
description: Run an adversarial read-only Codex review that tries to prove a specific change wrong, with structured JSON findings. Use after a significant change, before committing or merging, or when the user wants a second opinion on a diff.
argument-hint: "[name] [--uncommitted | --commit SHA | --base BRANCH] [focus]"
---

Start an adversarial Codex review of one change: $ARGUMENTS

```
<wrapper> challenge <name> [--uncommitted | --commit SHA | --base BRANCH] ["<focus>"]
```

- With no target, the uncommitted changes are reviewed. If no name was given, pick one such as `challenge-<topic>`.
- The optional focus weights the review (for example "retries and data loss"); Codex still reports other serious problems.
- Codex looks for broken invariants, missing guards, unhandled error and retry paths, concurrency and half-finished operations, and questions the approach itself.
- The final report, `.sidekicks-runs/<name>/out<n>.md`, is JSON: `summary` (a ship / do-not-ship assessment) and `findings[]` with `severity`, `title`, `file`, `line`, `scenario`, `confidence`. An empty `findings` means Codex found the change sound.
- Try to refute each finding in the code before acting on it. Fix the real ones (or send them to the session that wrote the code with `resume`), then rebuild and retest.

To use the Antigravity CLI instead of Codex (when the user asks for Antigravity, `agy` or a Gemini model), put `-a agy` before the command. Read the "Antigravity (agy)" section of the `sidekicks:workflow` skill first: its limits differ.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

The command returns immediately and the job continues in the background. Right after it starts, run `<wrapper> wait <name>` with the Bash tool and `run_in_background: true`, so you are notified when the run finishes; do not poll `status` and do not wait for the user to ask. Then tell the user the run name and carry on with other work. When the notification arrives, read the result and continue. For the full workflow, output files and pitfalls, see the `sidekicks:workflow` skill.
