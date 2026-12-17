# sidekicks

Use the OpenAI Codex CLI as a background sidekick from Claude Code. Claude stays the lead agent: it plans, splits the work, builds and verifies. Codex writes code and reviews changes in the background, in as many named sessions as you need. The Google Antigravity CLI (`agy`) can be used the same way.

[Türkçe](README.tr.md)

## Why

- **Separate limits.** The two tools have their own usage limits; when one runs low, work continues on the other.
- **A different model is a different pair of eyes.** A review by another model catches mistakes that a model reviewing its own work misses.
- **Parallel work.** Codex writes code in the background while Claude builds, tests and checks the result.

The rule the plugin teaches Claude: whoever does the work does not verify it. Claude builds and tests Codex's output itself, and tries to refute review findings before acting on them.

## Requirements

- [Codex CLI](https://github.com/openai/codex) installed and signed in: `brew install --cask codex` (macOS) or `npm install -g @openai/codex`, then `codex login`.
- Optional: the Antigravity CLI (`agy`), installed and signed in. On macOS, Linux and WSL it also needs `jq`.
- macOS, Linux or WSL: bash and git. Landing a worktree run onto files you changed meanwhile needs git 2.40 or newer.
- Native Windows: Git for Windows, and PowerShell 7 or the built-in Windows PowerShell 5.1.

When a session starts, the plugin checks these (macOS and Linux) and says in a toast what is missing: once, and again only when the list changes. `/sidekicks:setup` shows the whole check and how to fix it; `scripts/sidekicks.sh doctor` prints it in a terminal. A Claude Code plugin has no install step of its own, and nothing is installed for you.

## Install

sidekicks lives in the `sidekicks/` folder of [meteciftci/claude-desktop-mods](https://github.com/meteciftci/claude-desktop-mods), whose plugin marketplace is named `desktop-mods`.

**1. Install the Codex CLI** (skip if `codex --version` already works):

```bash
brew install --cask codex        # macOS; elsewhere: npm install -g @openai/codex
codex login
```

`codex login` opens the browser to sign in; `codex login status` confirms it. For Antigravity: `brew install --cask antigravity-cli` and `brew install jq`, then run `agy` once to sign in. Step-by-step setup and troubleshooting are in the [repository README](../README.md#setup-from-scratch).

**2. Add the plugin** from your terminal:

```
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install sidekicks@desktop-mods
```

**3. Check the setup.** Start a new Claude Code session (or run `/reload-plugins`) in your project and run:

```
/sidekicks:setup
```

It checks what is installed and signed in, and offers to add a section to the project's `CLAUDE.md` so Claude uses Codex without being asked each time.

### Update and remove

```
claude plugin marketplace update desktop-mods
claude plugin update sidekicks@desktop-mods
claude plugin uninstall sidekicks@desktop-mods
```

## Language

The plugin comes in English. For Turkish:

```bash
echo '{"language":"tr"}' | claude plugin configure sidekicks@desktop-mods --values-stdin
```

Run it with `"en"` to switch back. It can also be picked in the `/config` menu of `claude` in a terminal. Then start a new session or run `/reload-plugins`.

## Commands

You can type these, or just ask ("have Codex implement the parser while you write the tests", "get a second opinion on this diff") and Claude picks the right one.

| Command | What it does |
| - | - |
| `/sidekicks:run [name] [write\|read] <task>` | Starts a new Codex session in the background |
| `/sidekicks:resume <name> <follow-up>` | Continues that session; Codex keeps its context |
| `/sidekicks:audit [name] <focus>` | Read-only audit with a free focus, structured findings |
| `/sidekicks:challenge [name] [--uncommitted \| --commit SHA \| --base BRANCH] [focus]` | Adversarial review that tries to prove one change wrong |
| `/sidekicks:review [name] [target] [instructions]` | Codex's built-in `codex review`; with no target, the uncommitted changes |
| `/sidekicks:status [name]` | Shows running and finished runs, with agent and time; details for one name |
| `/sidekicks:cancel <name>` | Stops a running job and the processes it started |
| `/sidekicks:land <name>` | Applies a worktree run's changes to the project and removes its worktree |
| `/sidekicks:setup` | Checks the Codex install; offers a `CLAUDE.md` section |

### You do not have to use the commands

The slash commands are shortcuts. In a normal conversation, sentences like "give this task to Codex", "use Codex as a subagent for the backend" or "ask Codex for a second opinion on this change" are enough, in any language: Claude loads the matching skill and runs the wrapper itself. Only `/sidekicks:setup` has to be typed as a command.

By default Claude reaches for Codex when you mention it. If you want Claude to hand work to Codex on its own in every session of a project, without being asked each time, the project's `CLAUDE.md` needs the "Lead agent notes" section. `/sidekicks:setup` offers to add it for you.

## How it works

The plugin ships a small wrapper, `scripts/sidekicks.sh` (bash) and `scripts/sidekicks.ps1` (PowerShell 7 or 5.1), around `codex exec`, `codex exec resume`, `codex review` and `agy` print mode. Each run has a name and its own directory, `.sidekicks-runs/<name>/`, at the project root:

| File | Content |
| - | - |
| `out<n>.md` | Codex's final report (JSON for `audit` and `challenge`) |
| `events<n>.jsonl` | Codex's event stream |
| `err<n>.log` | stderr |
| `session` | Codex session id, used by `resume` |
| `model<n>` | Model and effort used |
| `agent` | `codex` or `agy`, used by `resume` |
| `done` | Written when the run finishes, with the exit code |

Runs are detached, so they survive the shell that started them. Claude is told to start `wait <name>` as a background task after each run, so Claude Code notifies it when the run finishes. Also, the reports stay on disk: Claude reads only what it needs instead of having the whole output pushed into the conversation. `.sidekicks-runs/` ignores itself in git.

`audit` and `challenge` return findings in a fixed JSON shape (`scripts/findings.schema.json`): severity P1 to P3, title, file, line, scenario and confidence.

### Antigravity (agy)

Codex is the default. Ask for it ("give this to Antigravity", "get a Gemini review"), pass `-a agy` (`-Agent agy` on Windows), or set `SIDEKICKS_AGENT=agy`. Commands, run directories and the findings format are the same; `resume` stays with the agent that created the run. The limits differ:

- **No MCP tools**, in any mode, except the three read tools of a Lore server named `lore` in agy (`get_context`, `search`, `read`; its write tools and every other server stay denied; without Lore nothing changes), and no shell except in `write` runs on macOS. `audit`, `challenge`, `review` and `read` runs cannot write files either. The wrapper sets this in a settings file passed for that run only; your own agy settings are not changed. It never uses `--dangerously-skip-permissions`. These limits are loosened by [`SIDEKICKS_SANDBOX=off`](#servers-and-containers).
- **The macOS shell** runs in agy's terminal sandbox (`--sandbox`), so agy can build and test its own work. Tried with agy 1.5.21: commands could write in the project (or the run's worktree) and `/tmp`; writing elsewhere in the home folder, reading there or in `~/.config`, the network and writing to `.git` were refused. Files in the project, `.env` included, can be read. A request to run something outside the sandbox is refused and ends the run without an answer. Command allow rules in your own agy settings still apply and may let those commands out of it.
- The sandbox hides the home folder, so the wrapper grants reading the `bin`, `lib`, `libexec` and `include` folders of common toolchains installed there, and a worktree's repository. Add others with `SIDEKICKS_AGY_READ=/dir[:/dir]`. `SIDEKICKS_AGY_SHELL=0` turns the shell off; `1` turns it on on Linux or Windows, which has not been tried.
- For `challenge` and `review`, which have no shell, the wrapper puts the diff into the prompt.
- `review` uses a prompt written by the wrapper, and its result is in `out<n>.md`.
- agy exits 0 even when a tool was denied. The wrapper reports a missing result as a failure and lists refused tools as `denied=` in `done`.

Tested with agy 1.5.20 and 1.5.21 and the bash wrapper, including a worktree run landed into a project with its own uncommitted changes. The PowerShell agy path has only been run against the test stand-ins.

### Servers and containers

On a Linux server, in a container or over SSH, the agents' sandbox may fail to start or may hide files: commands end with `bwrap` or `landlock` errors, or the report says the project could not be read. Turn the sandbox off with `SIDEKICKS_SANDBOX=off`, for every Claude Code session on that machine in `~/.claude/settings.json`, or for one project in `.claude/settings.local.json`:

```json
{ "env": { "SIDEKICKS_SANDBOX": "off" } }
```

Then start a new session. **The agents then run with your user's full access**: they can read and change any file you can, use the network and run any command without asking. Use it only on a machine or container where that is acceptable.

- Codex runs with `danger-full-access`. `read`, `audit`, `challenge` and `review` runs are then read-only by instruction alone, so look at `git status` after them.
- agy `write` runs get a shell on every system, without the terminal sandbox (`SIDEKICKS_AGY_SHELL=0` still turns it off). Its other runs still get no shell and no file writes, but may read outside the project. MCP tools stay denied, except those three Lore read tools.
- A worktree (`-w`) no longer keeps an agent away from your files; it is only where it is told to work.
- `status` marks such runs with `sandbox=off`, and `doctor` says the sandbox is off.

### Model and effort

By default Codex uses the model from its own configuration. Override per call with `-m <model> -e low|medium|high|xhigh` (`-Model` / `-Effort` on Windows), or set `SIDEKICKS_MODEL` / `SIDEKICKS_EFFORT` in the environment. For agy the variables are `SIDEKICKS_AGY_MODEL` / `SIDEKICKS_AGY_EFFORT`, and model ids come from `agy models`. Claude is told to use the strongest model for large tasks and adversarial reviews, and a smaller one for short follow-ups.

A second `run` or `resume` under a name that is still running is refused. `status` shows `running`, `dead` (the job ended without a result) or the exit code, with the agent and the time taken.

### Worktrees

`run -w <name> write "<task>"` (`-Worktree` on Windows) gives a `write` run a git worktree of its own at `.sidekicks-runs/<name>/wt`, made from the current commit. The agent edits there, so several write runs never touch each other's files or yours. `resume` goes on in the same worktree. Uncommitted changes in your project are not in the worktree.

Worktrees do not pile up. Every way out removes the worktree and its git record:

- `land <name>` applies everything the run changed, new files included, to your project as uncommitted changes and removes the worktree. Where you changed the same files meanwhile, it merges three-way (`git merge-tree`, git 2.40 or newer) without touching your index. Only a real conflict (both sides changed the same lines) stops it: then nothing is changed, the conflicting files are named, and the worktree and `land.patch` are kept.
- A worktree whose commits you merged with git instead of `land` is removed too, once it has no changes of its own and its commit is part of the project's current branch. `run`, `status` and `sweep` check this, and so does the plugin once a minute while Claude Code is open (macOS and Linux).
- A run that changed nothing removes its worktree when it ends (`done` says `worktree=removed(no-changes)`).
- `clean <name>` and `clean --all` remove the worktree with the run folder.

`diff <name>` shows what a worktree run changed and writes the patch to `land.patch`, without landing it. `status` marks runs whose worktree has not been landed yet.

`tail <name> [lines]` shows a run's latest events and how long ago it last wrote, to tell a slow run from a stuck one.

`limits` shows how much of each agent's 5-hour and weekly limit is used, for example `codex: 5h=45% week=95% HIGH` (`HIGH` is past 90%), read the way the [ai-limits](../ai-limits/) plugin does it: from Codex's app server and from `agy -p /usage` (the Gemini group). It takes a few seconds and is kept for 2 minutes. Claude is told to run it before handing work out, and to pick the agent with room. On Linux `agy` reads a sign-in kept in a token file only in an SSH session, so where the SSH variables are missing and the file is there, the wrapper sets `SSH_CONNECTION`. This goes for agy runs too.

`cancel <name>` stops a running job; a `write` run may leave files half changed, so look at `git diff`. On Windows a cancelled run usually cannot be resumed. `clean <name>` or `clean --all` deletes the folders of runs that are not running, reports and session ids included.

### Notifications

When a run of the open project ends, a toast headed `sidekicks` appears at the top right for 15 seconds: the run's name and whether it finished, failed (with the exit code) or was cancelled, the agent, how long it ran, and whether a worktree is still waiting to be landed. A finished or failed run also plays a short chime (macOS), and a system notification titled `Sidekicks · <name>` is sent where the client supports one. The text is in Turkish. Runs are looked at every 10 seconds, so a run that starts and ends in between gets no toast. This needs a Claude Code that runs hooks modules, on macOS or Linux.

With the [ai-limits](../ai-limits/) plugin from the same repository, running jobs also show above the Claude Code prompt.

Codex only works inside a git repository (or a folder it trusts). To let it work elsewhere, set `SIDEKICKS_SKIP_GIT_CHECK=1`; without git there is no history to undo a `write` run.

## Tests

`bash tests/run.sh` runs both wrappers (`sidekicks.ps1` when `pwsh` is installed) against stand-ins for `codex` and `agy`, so it needs no account. GitHub Actions runs it on Ubuntu and macOS for every push. The worktree flow (run, resume, diff, land, clean) was also run for real with Codex CLI 0.173 and agy 1.5.21.

## What the plugin runs and sends

- The plugin has no MCP server and no network code of its own. Its one hooks module reads `.sidekicks-runs/` with a small `/bin/sh` script every 10 seconds to announce runs that ended, and runs the wrapper's `doctor` (versions and `codex login status`) when a session starts; everything else runs only when Claude calls the wrapper script.
- The wrapper runs your locally installed `codex` command in your project directory. Codex sends your task text and the code it reads to OpenAI under your own Codex account, as it does when you run it yourself.
- With `-a agy`, your task text and the code it reads go to Google under your own Antigravity account instead (and to the provider of the model you pick, as agy handles it).
- With `-a agy`, `write` runs on macOS may run shell commands, in agy's sandbox as described above; what they print goes to Google too.
- Codex `write` runs use Codex's `workspace-write` sandbox and can edit files in the project. `audit`, `challenge` and `read` runs use the `read-only` sandbox. With `SIDEKICKS_SANDBOX=off`, which only you set, there is no sandbox at all.
- The only files the plugin writes are under `.sidekicks-runs/` in your project.

## Compared with the official Codex plugin

OpenAI publishes its own Codex plugin for Claude Code, [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc), which is maintained by OpenAI and offers more polished job control. sidekicks is a lighter alternative built for a lead agent that hands out several jobs at once: every run has a name and can be resumed on its own, results stay in files, and findings follow a schema you can edit. The `challenge` command was inspired by that plugin's adversarial review. The two can be installed side by side.

## Limitations

- Codex CLI flags change between versions. The wrapper was written against `codex exec --json -o --output-schema` and `codex exec resume`; `/sidekicks:setup` checks that your version has them.
- Codex can exit with code 0 when its credits or limit ran out. The wrapper reads the error log for that and ends the run as `exit=75 error=limit`; Claude still checks `git status` for other quiet failures.
- When the chosen Codex model is at capacity, Codex retries five times and writes each try to the events. `status <name>` shows `running, waiting: model at capacity (retry n/5)` (bash wrapper) and a run that gives up ends with `error=capacity`; use another model or agent then.

## License

MIT. sidekicks is an independent project and is not affiliated with or endorsed by OpenAI or Anthropic. Codex is a product of OpenAI.
