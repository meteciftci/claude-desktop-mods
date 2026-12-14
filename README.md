# claude-desktop-mods

Plugins for [Claude Code](https://claude.com/claude-code) that make it easier to work with more than one AI coding tool at a time: see how much of each tool's usage limit is used, and hand work to the OpenAI Codex CLI or the Google Antigravity CLI from inside Claude.

[Türkçe](README.tr.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="ai-limits/docs/band-dark.svg">
  <img alt="The ai-limits band: Claude, Codex and Gemini rows with 5-hour and weekly bars, percentages used and time to reset, and a row of running agents" src="ai-limits/docs/band-light.svg">
</picture>

*The ai-limits band above the Claude Code prompt (example values; English by default, Turkish [on request](ai-limits/#language)).*

| Plugin | What it does |
| - | - |
| [ai-limits](ai-limits/) | Shows how much is used of the 5-hour and weekly limits of Claude, Codex and Gemini as a band above the Claude Code prompt, read straight from each tool's own CLI. Lists running sidekicks jobs and notifies you when a limit is nearly used up. |
| [sidekicks](sidekicks/) | Runs the Codex CLI or the Antigravity CLI (`agy`) as a background helper agent: delegate tasks to named parallel sessions, resume them with context, and get independent audits and adversarial reviews as structured findings. Write jobs can work in a git worktree of their own, which is removed again when the work is landed. A toast and a chime tell you when a job ends. |
| [grill](grill/) | Stress-tests a plan: Claude interviews you with its question dialog, with described options and a recommendation, a decision map, a written decision record and an optional second opinion from Codex or Antigravity. |

ai-limits and sidekicks work on their own, and better together: with both installed, the band shows which sidekicks jobs are running, so you can see at a glance which tool still has room before you hand it the next task.

## Setup from scratch

The steps below are for macOS with [Homebrew](https://brew.sh). Linux and Windows notes follow. Skip any step whose check already works.

### 1. Claude Code

Use the Claude desktop app (its Code tab), or install the terminal version:

```bash
brew install --cask claude-code
```

Check: `claude --version`. Open it once and sign in with your Claude account.

### 2. Codex CLI (for the Codex row and the default sidekicks agent)

```bash
brew install --cask codex
codex login
```

`codex login` opens your browser; sign in with your ChatGPT account (or use an OpenAI API key). Check:

```bash
codex login status     # should print "Logged in ..."
```

### 3. Antigravity CLI (for the Gemini row and the optional second agent)

```bash
brew install --cask antigravity-cli
agy
```

The first `agy` run asks you to sign in with your Google account in the browser; then quit it with Ctrl+C. Check:

```bash
agy models                                  # lists the models you can use
agy -p /usage --output-format json          # the quota ai-limits reads
```

### 4. jq and git

sidekicks needs `jq` to drive `agy`, and git for its runs (2.40 or newer to merge worktree runs into files you changed meanwhile). macOS ships git; a newer one comes with Homebrew:

```bash
brew install jq git
```

### 5. The plugins

```bash
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install ai-limits@desktop-mods
claude plugin install sidekicks@desktop-mods
claude plugin install grill@desktop-mods
```

Install only the ones you want. Then start a new Claude Code session, or run `/reload-plugins` in an open one.

### 6. Check

- **ai-limits:** the band appears above the prompt within a few seconds. A tool whose row is missing is not installed, not signed in or not found; see [Troubleshooting](#troubleshooting).
- **sidekicks:** when a session starts it says in a toast what is missing (Codex or `agy`, a sign-in, `jq`). In your project, type `/sidekicks:setup`: it shows the whole check and offers to add a short section to the project's `CLAUDE.md` so Claude uses them without being asked each time. Then try: *"Have Codex add a unit test for the parser, in its own worktree."*

### Linux and Windows

- **Codex CLI:** `npm install -g @openai/codex` (needs Node.js), then `codex login`.
- **Claude Code:** `npm install -g @anthropic-ai/claude-code`.
- **Antigravity CLI:** use the installer from Google for your system, then run `agy` once to sign in.
- **ai-limits** shows all three rows on Linux. On Windows it shows only the Claude row, because the other rows run small `/bin/sh` scripts.
- **sidekicks** runs on Linux and WSL with bash, and on native Windows with PowerShell 7 or the built-in Windows PowerShell 5.1 plus Git for Windows.

## How ai-limits gets the numbers

Nothing else needs to be installed or kept running: each tool is asked directly, every 5 minutes.

| Row | Asked through | Needs |
| - | - | - |
| Claude | Claude Code's own usage data | nothing |
| Codex | `codex app-server` (`account/rateLimits/read`) | Codex CLI, signed in |
| Gemini | `agy -p /usage --output-format json` | Antigravity CLI, signed in |

The `agy` call does not start a conversation and uses no quota. The desktop app does not get your terminal's `PATH`, so the plugin asks your login shell for it; CLIs installed with Homebrew, npm or a Node version manager are found.

## Troubleshooting

| Problem | What to check |
| - | - |
| No band at all | Run `/reload-plugins` or open a new session. The band may be hidden: click **▸ AI limits** to show it again. |
| No Codex row | `codex login status` must say logged in. Run `codex login`. |
| No Gemini row | `agy -p /usage --output-format json` must print JSON with `groups`. Run `agy` once to sign in. |
| A CLI is installed but not found | `command -v codex agy` in a new terminal must print a path. If your shell sets `PATH` only in `.zshrc`, move that line to `.zprofile`. |
| sidekicks: `'codex' not found on PATH` | Same as above; then `/sidekicks:setup`. |
| sidekicks run ends with `exit=1` and `401 Unauthorized` in `err0.log` | Codex is not signed in: `codex login`. |
| `land` says the changes conflict | You and the agent changed the same lines. Nothing was changed; the worktree is kept. Ask Claude to resolve it, or look at `.sidekicks-runs/<name>/land.patch`. |

## Update and remove

```bash
claude plugin marketplace update desktop-mods
claude plugin update ai-limits@desktop-mods
claude plugin update sidekicks@desktop-mods
```

```bash
claude plugin uninstall ai-limits@desktop-mods
claude plugin uninstall sidekicks@desktop-mods
claude plugin marketplace remove desktop-mods
```

## Privacy

- No plugin has a server or network code of its own. They run the CLIs you installed, under your own accounts.
- ai-limits reads usage figures only. It keeps the last reading in Claude Code's plugin storage on your computer, so the band can show it right away in the next session.
- sidekicks sends your task text and the code the agent reads to the provider of the agent you choose (OpenAI for Codex, Google for Antigravity), as the CLI does when you run it yourself. Everything it writes stays under `.sidekicks-runs/` in your project, which git ignores.

## Repository layout

```
.claude-plugin/marketplace.json   the marketplace: lists the plugins
ai-limits/                        the limits band (a Claude Code hooks module in TypeScript)
sidekicks/                        the helper-agent plugin (skills, bash and PowerShell wrappers, finished-job notice)
grill/                            the plan interview (a single skill)
.github/workflows/test.yml        tests on every push
```

Each plugin's README has the details: [ai-limits](ai-limits/README.md), [sidekicks](sidekicks/README.md).

## Tests

```bash
bash sidekicks/tests/run.sh        # both wrappers, against stand-ins for codex and agy
claude plugin test ai-limits       # the band, against a simulated Claude Code engine
claude plugin validate ai-limits
claude plugin test sidekicks       # the finished-job notice
claude plugin validate grill
```

None of them needs an account or uses any quota. GitHub Actions runs them on Ubuntu and macOS for every push.

## License

MIT, see each plugin's `LICENSE`. These are independent projects, not affiliated with or endorsed by Anthropic, OpenAI or Google.
