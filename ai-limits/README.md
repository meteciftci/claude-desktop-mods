# ai-limits

A band above the Claude Code prompt that shows what is **left** of the 5-hour and weekly usage limits of Claude, Codex and Gemini, each read straight from the tool's own CLI.

[Türkçe](README.tr.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/band-dark.svg">
  <img alt="The ai-limits band: Claude, Codex and Gemini rows with 5-hour and weekly bars, percentages left and time to reset, and a row of running agents" src="docs/band-light.svg">
</picture>

*Example values. The interface text is in Turkish: `5 saat` = 5 hours, `Hafta` = week, `sa`/`dk`/`g` = hours/minutes/days, `Ajanlar` = agents.*

## What it shows

- **One row per tool** that has data: a bar for the 5-hour window and one for the week. The bar and the percentage go from green at 100% left to red at 0%. Next to each one is the time until the window resets (`2sa 18dk`, `3g 23sa`). A window whose reset time has passed shows 100%.
- **An `Ajanlar` (agents) row** when jobs started with the [sidekicks](../sidekicks/) plugin are running in the open project: name, agent and how long it has run. Up to three are listed, with `+N` for the rest.
- In a terminal the bars are drawn with block characters; in the desktop app as small graphics.

Limits are read every 5 minutes, and the Claude limit also every time Claude Code reports usage. Running jobs are checked every 10 seconds.

## Notifications

- **Low limit:** when less than 10% of a window is left, you get one notification for that window, with the time until it resets. It is not repeated until the window resets.
- **Job finished:** when a sidekicks job that the band saw running ends, a card headed `Sidekicks · <name>` appears above the band, green when it finished, red when it failed (with its exit code), grey when it was cancelled. It shows the agent, how long the job ran, and whether a worktree is still waiting to be landed. **Sonucu incele** (look at the result) asks Claude to read and summarize it; **Kapat** closes the card. A short chime plays for a finished or failed job (macOS; other systems stay silent), and a system notification is sent where the client supports one. The card shows even while the band is hidden with `/limitler`.

The low-limit notice goes through Claude Code's notification channel (the desktop app's, or your terminal's); where there is none, it appears as a toast.

## Where the numbers come from

Nothing else needs to be installed: each tool is asked directly.

| Row | Source | Needs |
| - | - | - |
| Claude | Claude Code's own usage data | nothing |
| Codex | `codex app-server`, method `account/rateLimits/read` | the Codex CLI, signed in |
| Gemini | `agy -p /usage --output-format json` (the Gemini model group) | the Antigravity CLI, signed in |

- The `agy` call answers the `/usage` command without starting a conversation or using any quota.
- The desktop app starts without your login shell's `PATH`, so the plugin asks your login shell (`$SHELL -lc`) for it and also looks in `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`. CLIs installed through Homebrew, npm or a Node version manager are found.
- A tool that is not installed, not signed in or slow does not block the others; its row is left out until it answers. A reading that misses one window keeps the last value of that window.

## Controls

- **↻** at the top right of the band reads every tool and the running jobs again right away, instead of waiting for the next 5-minute reading. It shows `…` while the reading is under way (the Codex reading takes about 6 seconds).
- `/limitler` hides or shows the band. The choice is remembered across sessions.

## Requirements

- Claude Code, in the desktop app or a terminal.
- macOS or Linux: the Codex and Gemini rows and the agents row run small `/bin/sh` scripts. On Windows only the Claude row appears.

## Install

On macOS with Homebrew, the whole setup is:

```bash
brew install --cask codex antigravity-cli      # skip the ones you do not use
codex login                                    # sign in to Codex in the browser
agy                                            # sign in to Antigravity in the browser, then Ctrl+C
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install ai-limits@desktop-mods
```

Then start a new Claude Code session or run `/reload-plugins`. The first reading takes a few seconds.

Check that each CLI answers the way the plugin asks it:

```bash
codex login status                         # "Logged in ..."
agy -p /usage --output-format json         # JSON with "groups"
```

The [repository README](../README.md#setup-from-scratch) has the step-by-step setup, Linux notes and troubleshooting.

## Privacy

- The plugin only reads usage percentages and reset times. The Codex reply also carries account details; they are dropped as it is read.
- The last reading of each tool, and which low-limit notifications were already sent, are kept in Claude Code's plugin storage on your computer.
- No data leaves your computer through the plugin; the CLIs talk to their own services as they always do.

## Development

```bash
claude plugin validate ai-limits
claude plugin test ai-limits
```

The code is one hooks module, `hooks/register.tsx`, with its tests in `hooks/register.test.tsx` and its state types in `types/index.d.ts`.

## License

MIT
