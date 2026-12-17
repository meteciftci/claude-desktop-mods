---
description: How to work with the OpenAI Codex CLI or the Google Antigravity CLI (agy) as a second agent, with Claude as the lead. Use whenever the user asks, in any wording or language, to give work to Codex, use Codex as a subagent or helper agent, run Codex in the background or in parallel, or get an independent review or second opinion from a different model, and whenever they mention Codex, Antigravity, agy or sidekicks.
---

# Lead agent + Codex sidekick

You are the **lead**: you plan, split the work, build, test and verify. The Codex CLI is the **sidekick**: it writes code and audits changes in the background while you keep working. The two tools have separate usage limits, and a different model catches mistakes that a model reviewing its own work misses.

**Core rule: whoever does the work does not verify it.** Even when Codex reports "tests pass", run the build and the tests yourself.

## The wrapper

Invoke the wrapper with the Bash tool (macOS, Linux, WSL):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh" [-a codex|agy] [-m MODEL] [-e EFFORT] [-w] <command> ...
```

On native Windows use the PowerShell version, with `-Agent` / `-Model` / `-Effort` instead of `-a` / `-m` / `-e`. If `pwsh` (PowerShell 7) is not installed, call `powershell` (Windows PowerShell 5.1) with the same arguments:

```bash
pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1" <command> ... [-Agent codex|agy] [-Model MODEL] [-Effort EFFORT] [-Worktree]
```

| Command | Purpose |
| - | - |
| `run <name> write\|read "<task>"` | New Codex session in the background |
| `resume <name> write\|read "<task>"` | Continue that session; Codex keeps its context |
| `audit <name> "<focus>"` | Read-only audit with a free focus, structured findings |
| `challenge <name> [--uncommitted\|--commit SHA\|--base BRANCH] ["<focus>"]` | Read-only review that tries to prove one change wrong |
| `review <name> [--uncommitted\|--commit SHA\|--base BRANCH] ["<instructions>"]` | Codex's built-in `codex review` |
| `wait <name>` | Blocks until the run finishes |
| `diff <name>` | What a worktree run changed; writes `land.patch` |
| `land <name>` | Applies a worktree run's changes to the project and removes the worktree |
| `doctor` | Say what is installed and signed in, and what is missing |
| `limits` | How much of each agent's 5-hour and weekly limit is used (`codex: 5h=45% week=95% HIGH`; `HIGH` is past 90%); kept for 2 minutes |
| `sweep` | Removes clean worktrees whose commits are already in the project (`run` and `status` do it too) |
| `tail <name> [lines]` | Latest events of a run and how long ago it last wrote |
| `status [<name>]` | `running`, `dead`, or `exit=<code> out=<file>`, with agent and time; details for one name |
| `cancel <name>` | Stops a running job and the processes it started |
| `clean <name>\|--all` | Deletes finished runs, reports and session ids included; only when the user asks |

- `<name>` is a short label you choose (letters, digits, `.`, `_`, `-`). Each name is its own Codex session, so several can run in parallel.
- A name that is still running cannot be reused; wait for it, cancel it or pick another.
- Outside a git repository Codex refuses to work unless `SIDEKICKS_SKIP_GIT_CHECK=1` is set; ask the user before setting it for a `write` run.
- `write` lets Codex edit the project (`workspace-write` sandbox); `read` is read-only.
- **On a server or in a container** the sandbox may not start or may hide the project's files (on Linux: `bwrap` or `landlock` errors, "Permission denied" on files that exist, a report saying nothing could be read). `SIDEKICKS_SANDBOX=off` runs both agents without a sandbox. It gives them the user's full access, so **never set it on your own**: say what failed and ask. For every session: `"env": {"SIDEKICKS_SANDBOX": "off"}` in `~/.claude/settings.json` or the project's `.claude/settings.local.json`, set by the user. With it off, `read`, `audit`, `challenge` and `review` runs of Codex are read-only by instruction alone: check `git status` after them.
- Everything lands in `.sidekicks-runs/<name>/` at the project root (git-ignored automatically): `out<n>.md` is the final report, `events<n>.jsonl` the event stream, `err<n>.log` stderr, `session` the session id, `done` appears when the run finishes. `<n>` counts up with each run or resume under the same name.
- For a long task, or one with quotes in it, write the text to a file and pass `@path` instead of the text.
- Every command except `wait` returns immediately. Right after starting a run, call `wait <name>` with the Bash tool and `run_in_background: true`: you are notified when it finishes, without polling. One `wait` per run. Do other work meanwhile; when notified, read `out<n>.md`, only as much as you need.

## Worktrees

`-w` (`-Worktree` on Windows) on a `write` run gives it a git worktree of its own, `.sidekicks-runs/<name>/wt`, made from HEAD. Use it when two write runs work at once, when the run could clash with files you are editing, or when the user asks. `resume` goes on in the same worktree. Uncommitted changes of the project are not in it: commit or describe them first if the task needs them.

A worktree is a full copy of the project, so **never leave one behind**:

- When the run is done and checked (build and test inside the worktree), `land <name>`: the changes become uncommitted changes in the project and the worktree is removed. Then build and test in the project again.
- `land` merges three-way with what changed in the project meanwhile. If it reports a conflict, nothing changed and the worktree stays; resolve it with the user.
- If the work is not wanted, `clean <name>` (with the user's agreement) removes it.
- A run that changed nothing removes its worktree by itself.
- If you took a run's commit over with git (merge, fast-forward) instead of `land`, the clean worktree is removed by the next `run`, `status` or `sweep`. A cherry-picked or copied change is not recognized: `clean <name>` it.
- Before you end your work, `status` must show no run marked `worktree` that you started, unless the user asked to keep it.

## Antigravity (agy)

Codex is the default. Use `-a agy` when the user asks for Antigravity, `agy` or a Gemini model, or sets `SIDEKICKS_AGENT=agy`. The commands, run directories and findings format are the same. `resume` remembers the agent of the run, so `-a` is not needed there. What differs:

- **No MCP tools**, in any mode. Exception: agy may call the Lore read tools (`get_context`, `search`, `read`) when a Lore server is configured; Lore writes stay denied.
- **A shell only in `write` runs on macOS**, inside agy's terminal sandbox: it may build and test, but writes only in the workspace and temp folders, has **no network** and cannot change `.git` (no commit, no package install). Tests that need the network or write elsewhere are yours. Do not ask it to leave the sandbox: that ends the run without an answer. If a tool installed in the home folder is "not permitted", set `SIDEKICKS_AGY_READ=/its/folder`. `SIDEKICKS_AGY_SHELL=0` turns the shell off; `1` turns it on elsewhere (untried).
- On Linux and Windows `write` runs have no shell: they only read and edit files, and every build, test and command is yours. Say so in the task.
- `read`, `audit`, `challenge` and `review` have no shell anywhere and also deny file writes. For `challenge` and `review` the wrapper puts the diff into the prompt; contents of untracked files are not included, agy reads them itself.
- `review` is a prompt written by the wrapper (agy has no built-in review); its result is in `out<n>.md`.
- `done` shows `denied=<tools>` when agy was refused a tool. Check what is missing from the result.
- Model names come from `agy models` (for example an id ending in `-high`). Defaults come from `SIDEKICKS_AGY_MODEL` / `SIDEKICKS_AGY_EFFORT`.
- The bash wrapper needs `jq`.

## Typical flow

0. **Check the limits** with `limits` before the first run of a session and when work moves to the other agent. An agent marked `HIGH` is nearly out: give the work to the other one, or tell the user when both are.
1. **Split** the work into parts that do not touch each other's files (for example backend to Codex, UI to a Claude subagent).
2. **Delegate** the heavy or clearly bounded part with `run <name> write` (`-w` for its own worktree).
3. **Keep working** on another part while it runs.
4. **Verify yourself**: build, tests, lint, and a real run where possible.
5. **On failure, `resume`** the same name with the error. Do not re-explain the context, and do not start a new run for a follow-up.
6. **Independent check** after every significant change: `challenge` for one specific change, `audit` for a broader sweep.
7. **Try to refute each finding** in the code before acting on it. Findings are sometimes wrong or overstated. Send the real ones back with `resume`, then rebuild.

## Writing the task

- Bound the scope by file: "Write only A, B and their tests. Do not touch directory X (another agent is working there)."
- Give an acceptance criterion: "Add a unit test for every fix."
- State the sandbox limits so Codex does not waste effort: "You cannot run the build or a server; I will build. End with a short summary."
- Include decisions the user already made and risks they accepted, so they are not reported back as findings.
- For reviews, use neutral wording ("code review", "audit") and ask for a concrete scenario and file:line.

## Model and effort

Without `-m` / `-e` (or the `SIDEKICKS_MODEL` / `SIDEKICKS_EFFORT` environment variables, `SIDEKICKS_AGY_MODEL` / `SIDEKICKS_AGY_EFFORT` for agy) the CLI uses its own configured default. Use the strongest model with `high` or `xhigh` effort for large multi-file work and for `challenge`; use a smaller model or `medium` for small, bounded fixes and `resume` follow-ups. The model can change on `resume` without losing the session. Model names depend on the user's Codex account; if you do not know a valid one, omit `-m`.

## Pitfalls

- **A run that hit its limit ends as `exit=75 error=limit`.** Codex can exit 0 when its credits or usage limit ran out; the wrapper reads its error log and reports that as a failure. Other quiet failures can still look like `exit=0`, so confirm with `git status` that files actually changed.
- **A model at capacity is a wait, not a failure of the task.** When OpenAI has no room for the chosen Codex model, Codex retries five times and says so in the events, not in the error log. `status <name>` then shows `running, waiting: model at capacity (retry n/5)` (`sidekicks.sh` only; `sidekicks.ps1` has the events when the job ends). If it stays that way for a few minutes, cancel the run and start it again with another Codex model or hand it to another agent. After the five tries the run ends as `error=capacity`, and a second attempt with the same model usually meets the same wall.
- **Two agents writing the same file overwrite each other.** Keep file sets disjoint, run them one after the other, or give each its own worktree with `-w` and `land` them one by one.
- **Codex's sandbox may not be able to run** builds, devices or servers. Verification stays with you.
- **"Tests pass" may mean a subset ran.** Run the full suite yourself.
- **`resume` needs a finished earlier run** under that name; the session id is recorded when the run ends.
- **A run that seems stuck**: `tail <name>` shows whether it still writes events.
- If `codex` is not found or not logged in, tell the user to run `/sidekicks:setup`.

When reporting to the user, keep these apart: built, tested, run for real, and merely claimed by Codex.
