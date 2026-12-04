---
description: Run a read-only Codex audit of the codebase with a free focus and structured JSON findings. Use for a broad independent sweep, such as security, error handling or a module the user names.
argument-hint: "[name] <focus>"
---

Start a read-only Codex audit: $ARGUMENTS

```
<wrapper> audit <name> "<focus>"
```

- If no name was given, pick one such as `audit-auth`. Put the area and the kind of problem to look for in the focus, plus any decisions or accepted risks Codex should not report.
- The final report, `.sidekicks-runs/<name>/out<n>.md`, is JSON: `summary` and `findings[]` with `severity` (P1 to P3), `title`, `file`, `line`, `scenario`, `confidence` (`certain` or `possible`).
- Check each finding against the code and try to refute it before acting. Present the ones that hold, most severe first, and say which you discarded and why.

To use the Antigravity CLI instead of Codex (when the user asks for Antigravity, `agy` or a Gemini model), put `-a agy` before the command. Read the "Antigravity (agy)" section of the `sidekicks:workflow` skill first: its limits differ.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`, with `-Agent` / `-Model` / `-Effort` in place of `-a` / `-m` / `-e`; if `pwsh` is not installed, `powershell` works the same way).

The command returns immediately and the job continues in the background. Right after it starts, run `<wrapper> wait <name>` with the Bash tool and `run_in_background: true`, so you are notified when the run finishes; do not poll `status` and do not wait for the user to ask. Then tell the user the run name and carry on with other work. When the notification arrives, read the result and continue. For the full workflow, output files and pitfalls, see the `sidekicks:workflow` skill.
