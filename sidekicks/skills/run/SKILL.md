---
description: Delegate a task to the Codex CLI in the background as a new session. Use when the user asks to hand a coding task to Codex or to run something with Codex.
argument-hint: "[name] [write|read] [--worktree] <task>"
---

Start a new background Codex session for: $ARGUMENTS

```
<wrapper> run <name> write|read "<task>"
```

- If no name was given, pick a short descriptive one (letters, digits, `.`, `_`, `-`). Use `write` when Codex should edit files, `read` for analysis only; default to `write` for implementation tasks.
- Turn the request into a well-bounded task: which files Codex may write, which it must not touch, the acceptance criterion, and that it cannot run the build (you will). Ask it to end with a short summary.
- For a long task, write it to a file and pass `@path`.
- Add `-w` before the command (`<wrapper> -w run <name> write "<task>"`) to give a `write` run its own git worktree when it could clash with your edits or another write run, or when the user asks for one. Then read the "Worktrees" section of the `sidekicks:workflow` skill: the worktree must end with `land` or `clean`.
- When the `wait` notification arrives, read `.sidekicks-runs/<name>/out<n>.md`, then build and test yourself before reporting success. An `exit=0` with no file changes usually means Codex ran out of credits; check `err<n>.log`.

To use the Antigravity CLI instead of Codex (when the user asks for Antigravity, `agy` or a Gemini model), put `-a agy` before the command. Read the "Antigravity (agy)" section of the `sidekicks:workflow` skill first: its limits differ.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

The command returns immediately and the job continues in the background. Right after it starts, run `<wrapper> wait <name>` with the Bash tool and `run_in_background: true`, so you are notified when the run finishes; do not poll `status` and do not wait for the user to ask. Then tell the user the run name and carry on with other work. When the notification arrives, read the result and continue. For the full workflow, output files and pitfalls, see the `sidekicks:workflow` skill.
