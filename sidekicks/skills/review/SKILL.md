---
description: Run the Codex CLI built-in code review (codex review) in the background on uncommitted changes, a commit or a branch diff. Use when the user asks for a plain Codex review.
argument-hint: "[name] [--uncommitted | --commit SHA | --base BRANCH] [instructions]"
---

Start Codex's built-in review: $ARGUMENTS

```
<wrapper> review <name> [--uncommitted | --commit SHA | --base BRANCH] ["<instructions>"]
```

- If no name was given, pick one such as `review-1`. If no target was given, use `--uncommitted`.
- The result is free-form text in `.sidekicks-runs/<name>/review.md` (stderr in `review.err`).
- For a review that actively tries to break the change and returns structured findings, use `challenge` instead.
- Verify what the review claims in the code before acting on it.

To use the Antigravity CLI instead of Codex (when the user asks for Antigravity, `agy` or a Gemini model), put `-a agy` before the command. Read the "Antigravity (agy)" section of the `sidekicks:workflow` skill first: its limits differ.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

The command returns immediately and the job continues in the background. Right after it starts, run `<wrapper> wait <name>` with the Bash tool and `run_in_background: true`, so you are notified when the run finishes; do not poll `status` and do not wait for the user to ask. Then tell the user the run name and carry on with other work. When the notification arrives, read the result and continue. For the full workflow, output files and pitfalls, see the `sidekicks:workflow` skill.
