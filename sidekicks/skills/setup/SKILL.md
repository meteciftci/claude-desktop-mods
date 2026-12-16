---
description: Check that the Codex CLI (and optionally the Antigravity CLI) is installed and logged in for sidekicks, and optionally add lead-agent notes to the project's CLAUDE.md.
disable-model-invocation: true
---

Set up sidekicks for this machine and project. Report what you find at each step; do not install anything without the user's go-ahead.

1. **Check the dependencies.** Run the wrapper's doctor and show its lines:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh" doctor
   ```

   On Windows without WSL: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1" doctor` (or `powershell` instead of `pwsh`). Each line is `ok`, `info`, `warn` or `missing`. On Linux servers and containers, also tell the user that if the agents cannot read the project's files, the sandbox is the usual cause and `SIDEKICKS_SANDBOX=off` turns it off (see the README, "Servers and containers"); they decide and set it, not you. Tell the user how to fix every `missing` and `warn` line:
   - Codex CLI: `npm install -g @openai/codex` (Node.js required), then `codex login` in their own terminal. Signing in is interactive, so the user has to do it.
   - Antigravity CLI (optional): installing, updating (`agy update`) and signing in are up to the user.
   - `jq` (only for agy on macOS, Linux and WSL): `brew install jq` or the system's package manager.
2. **Antigravity sign-in.** Only if doctor lists agy: run `agy models`, which confirms it.
3. **Run it again** after anything was installed.
4. **Windows only.** Check `pwsh --version`. The wrapper runs on PowerShell 7 and on the built-in Windows PowerShell 5.1 (`powershell`); PowerShell 7 is recommended (`winget install Microsoft.PowerShell`) but not required. Under WSL, use the bash wrapper and keep the project on the WSL filesystem, not under `/mnt/c`.
5. **Run directory.** Nothing to do: the wrapper creates `.sidekicks-runs/` at the project root with its own `.gitignore` on first use.
6. **CLAUDE.md (ask first).** Offer to append this section to the project's `CLAUDE.md` so every session uses Codex without being told:

   ```markdown
   ## Lead agent notes
   - Use Codex actively through the sidekicks plugin (run / resume / audit / challenge / review / wait / status / cancel); output is in `.sidekicks-runs/`.
     After starting a run, call `wait` as a background task instead of polling. `-a agy` uses Antigravity instead of Codex.
     Pick model and effort to fit the job. For follow-ups use `resume`; do not re-explain context.
   - Hand independent parts out in parallel (Codex + Claude subagents); never let two agents write the same files at once.
     Parallel write runs get `-w` (their own worktree); `land` or `clean` every worktree before finishing.
   - Build, test and real-run verification stay with the lead. Keep "built / tested / run for real / claimed" apart when reporting.
   - After every significant change, run a `challenge` review and try to refute its findings before acting on them.
   ```

Finish with a one-line summary of what is ready and what the user still has to do.
