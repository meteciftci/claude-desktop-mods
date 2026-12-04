---
description: Apply the changes of a sidekicks run that worked in its own git worktree (started with -w) to the project, then remove the worktree. Use when such a run finished and its work was checked, or when the user asks to land, merge or take over a worktree run.
argument-hint: "<name>"
---

Land a worktree run: $ARGUMENTS

```
<wrapper> diff <name>   # what the run changed; also writes .sidekicks-runs/<name>/land.patch
<wrapper> land <name>   # applies it to the project as uncommitted changes and removes the worktree
```

- If no name was given, run `<wrapper> status` and pick the run marked `worktree`; with more than one, ask which.
- Before landing, build and test in the worktree (`.sidekicks-runs/<name>/wt`) and look at `diff`. Landing applies the changes, it does not check them.
- Changes the project got meanwhile in the same files are merged three-way. Only when both sides changed the same lines does `land` stop: nothing is changed, the conflicting files are named and the worktree is kept. Tell the user, show `land.patch`, and resolve the overlap together (for example edit the worktree's copy to match), then land again.
- After landing, build and test once more in the project. Nothing is committed: commit only if the user asks.
- To throw the work away instead, `<wrapper> clean <name>` removes the worktree with the run, only when the user agrees.

Wrapper: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.sh"` (native Windows: `pwsh -NoProfile -ExecutionPolicy Bypass -File "${CLAUDE_PLUGIN_ROOT}/scripts/sidekicks.ps1"`; if `pwsh` is not installed, `powershell` works the same way).
