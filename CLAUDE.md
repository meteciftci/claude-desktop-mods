# claude-desktop-mods

A Claude Code plugin marketplace (`desktop-mods`) with three plugins:

- `ai-limits/`: a hooks module that draws a band above the prompt with how much is used of the Claude, Codex and Gemini limits.
- `sidekicks/`: skills and bash / PowerShell wrappers that run the Codex CLI or the Antigravity CLI (`agy`) as background agents, plus a hooks module for finished-job notices and left-behind worktrees.
- `grill/`: a single skill that interviews the person about a plan with the AskUserQuestion dialog. Keep it code-free: a card above the prompt (one message per answer), the visualize HTML form (it can only fill the message box, not send) and a hooks-module form under the reply (looked poor) were each tried and dropped.

## Versioning

- Each plugin has its own version, in its `.claude-plugin/plugin.json`. Bump it with every change that users should receive.
- New behaviour raises the middle number, a fix the last one.
- The middle number stops at 9: **after 0.9.x comes 1.0.0** (and after 1.9.x, 2.0.0). Never write 0.10.0.

## Checks

```bash
bash sidekicks/tests/run.sh            # both wrappers (pwsh too, if installed) against stand-ins
claude plugin validate ai-limits
claude plugin test ai-limits
claude plugin validate sidekicks
claude plugin test sidekicks
claude plugin validate grill
```

If `claude` is not on `PATH`, use `/opt/homebrew/bin/claude`. GitHub Actions runs the same checks on every push.

## Conventions

- Commit messages are English Conventional Commits.
- The interface text of the plugins is English by default, with Turkish as a choice (the `language` option of `ai-limits` and `sidekicks`): add every string to both. Plugin descriptions are English. Talk to the maintainer in Turkish.
- READMEs exist in English and Turkish (`README.md`, `README.tr.md`), at the root and in each plugin: change both.
- `sidekicks.sh` and `sidekicks.ps1` (with `sidekicks-worker.ps1`) do the same things: change them together and cover both in `tests/run.sh`.
- The script that lists agent runs is in both hooks modules, since an installed plugin cannot import from another.
- A worktree made by sidekicks must never be left behind, and one holding work that is not in the project must never be removed.
- The pictures in `ai-limits/docs/` are drawn by hand, not screenshots: update them when the band's look changes.

## Releasing

After a push, the installed plugins are updated with:

```bash
claude plugin marketplace update desktop-mods
claude plugin update ai-limits@desktop-mods
claude plugin update sidekicks@desktop-mods
claude plugin update grill@desktop-mods
```
