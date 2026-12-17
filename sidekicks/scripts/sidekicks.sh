#!/usr/bin/env bash
# sidekicks: background wrapper around the Codex CLI and the Antigravity CLI (agy). Outputs stay in <project>/.sidekicks-runs/<name>/.
#   sidekicks.sh [-a codex|agy] [-m MODEL] [-e EFFORT] [-w] <command> ...   (agent default: SIDEKICKS_AGENT, else codex)
#       model/effort defaults: SIDEKICKS_MODEL / SIDEKICKS_EFFORT (codex), SIDEKICKS_AGY_MODEL / SIDEKICKS_AGY_EFFORT (agy), else the CLI's own
#   sidekicks.sh run       <name> write|read "<task>"   new session in the background; .sidekicks-runs/<name>/done appears when finished
#       -w (write runs): work in a git worktree of its own, .sidekicks-runs/<name>/wt, removed again by land or clean
#   sidekicks.sh resume    <name> write|read "<task>"   continue the same session with the same agent (context is kept)
#   sidekicks.sh audit     <name> "<focus>"             read-only audit, structured findings (findings.schema.json)
#   sidekicks.sh challenge <name> [--uncommitted|--commit SHA|--base BRANCH] ["<focus>"]   review that tries to refute a change
#   sidekicks.sh review    <name> [--uncommitted|--commit SHA|--base BRANCH] ["<instructions>"]   plain code review
#   sidekicks.sh wait      <name>                       block until the run finishes (start it as a background task to get notified)
#   sidekicks.sh diff      <name>                       what a worktree run changed: a summary, and the patch in .sidekicks-runs/<name>/land.patch
#   sidekicks.sh land      <name>                       apply a worktree run's changes to the project (uncommitted) and remove its worktree
#   sidekicks.sh tail      <name> [lines]               the latest events of a run, and how long ago it last wrote
#   sidekicks.sh doctor                                 what is installed, and what is missing for the agents
#   sidekicks.sh limits                                 how much of each agent's 5-hour and weekly limit is used (HIGH past 90%); pick the agent with room
#   sidekicks.sh sweep                                  remove worktrees left behind although their commits are in the project (run and status do it too)
#   sidekicks.sh status [<name>]                        running / finished / dead runs, with agent and time; details for one name
#   sidekicks.sh cancel <name>                          stop a running job and the processes it started
#   sidekicks.sh clean  <name>|--all                    delete the folder of a run that is not running (--all: every such run)
# agy write runs get a shell in agy's sandbox on macOS; SIDEKICKS_AGY_SHELL=0|1 turns it off or on,
#   SIDEKICKS_AGY_READ=/dir[:/dir] lets sandboxed commands read more of your home folder.
# SIDEKICKS_SANDBOX=off runs the agents without a sandbox, with your full access: for servers and containers where the
#   sandbox cannot start or hides the project's files. Read runs are then read-only by instruction alone (codex).
# SIDEKICKS_SKIP_GIT_CHECK=1 lets Codex work in a folder that is not a git repository.
# A task, focus or instruction given as @path is read from that file.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCHEMA="$HERE/findings.schema.json"
ROOT="${SIDEKICKS_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"; cd "$ROOT"
AGENT=""; MODEL=""; EFFORT=""; WORKTREE=""; RUNS="$ROOT/.sidekicks-runs"
WORK="$ROOT"   # where the agent works: the project, or the run's own worktree
usage() { sed -n 2,26p "$0" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    -a|--agent)  [ $# -ge 2 ] || usage; AGENT="$2"; shift 2;;
    -m|--model)  [ $# -ge 2 ] || usage; MODEL="$2"; shift 2;;
    -e|--effort) [ $# -ge 2 ] || usage; EFFORT="$2"; shift 2;;
    -w|--worktree) WORKTREE=1; shift;;
    *) break;;
  esac
done
cmd="${1:-}"; shift || true
# A resumed session stays with the agent that created it.
if [ "$cmd" = resume ] && [ $# -ge 1 ] && [ -d "$RUNS/$1" ]; then
  prev=$(cat "$RUNS/$1/agent" 2>/dev/null || echo codex)
  [ -z "$AGENT" ] || [ "$AGENT" = "$prev" ] || { echo "run '$1' belongs to $prev; it cannot be resumed with $AGENT" >&2; exit 2; }
  AGENT="$prev"
fi
AGENT="${AGENT:-${SIDEKICKS_AGENT:-codex}}"
case "$AGENT" in
  codex) MODEL="${MODEL:-${SIDEKICKS_MODEL:-}}"; EFFORT="${EFFORT:-${SIDEKICKS_EFFORT:-}}";;
  agy)   MODEL="${MODEL:-${SIDEKICKS_AGY_MODEL:-}}"; EFFORT="${EFFORT:-${SIDEKICKS_AGY_EFFORT:-}}";;
  *) echo "unknown agent '$AGENT' (codex or agy)" >&2; exit 2;;
esac
case "$cmd" in
  run|resume|audit|challenge|review)
    command -v "$AGENT" >/dev/null || { echo "'$AGENT' not found on PATH" >&2; exit 1; }
    [ "$AGENT" != agy ] || command -v jq >/dev/null || { echo "the agy agent needs jq" >&2; exit 1; };;
esac
OPTS=(); RC=(); AG=()   # codex exec takes -m, codex review takes -c model=...
[ -n "$MODEL" ] && { OPTS+=(-m "$MODEL"); RC+=(-c "model=\"$MODEL\""); AG+=(--model "$MODEL"); }
[ -n "$EFFORT" ] && { OPTS+=(-c "model_reasoning_effort=\"$EFFORT\""); RC+=(-c "model_reasoning_effort=\"$EFFORT\""); AG+=(--effort "$EFFORT"); }
LABEL="agent=$AGENT model=${MODEL:-default} effort=${EFFORT:-default}"
case "${SIDEKICKS_SANDBOX:-}" in
  ''|on|1) UNSAFE="";;
  off|0) UNSAFE=1; LABEL="$LABEL sandbox=off";;
  *) echo "SIDEKICKS_SANDBOX must be on or off, not '$SIDEKICKS_SANDBOX'" >&2; exit 2;;
esac
sandbox() {
  case "$1" in write|read) ;; *) echo "expected write|read, got '$1'" >&2; exit 2;; esac
  if [ -n "$UNSAFE" ]; then echo danger-full-access; elif [ "$1" = write ]; then echo workspace-write; else echo read-only; fi
}
# Without a sandbox nothing stops Codex from writing in a read run, so it is told not to.
READONLY="This is a read-only task: do not create, change or delete any file."
guard() { if [ -n "$UNSAFE" ] && [ "$1" = read ]; then printf '%s\n\n%s' "$READONLY" "$2"; else printf '%s' "$2"; fi; }   # $1=write|read $2=prompt
text() { case "$1" in @*) cat "${1#@}";; *) printf '%s' "$1";; esac; }   # literal text or @file
stamp() { LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null; }   # start time: tells a process from a later one with the same id
alive() { # $1=run dir
  local p; [ -s "$1/pid" ] || return 1; p=$(cat "$1/pid")
  kill -0 "$p" 2>/dev/null || return 1
  [ ! -s "$1/pidstart" ] || [ "$(stamp "$p")" = "$(cat "$1/pidstart")" ]
}
PENDING=""   # run dir claimed but with no job yet; a failure there must not leave it looking busy
LOCK=""      # name lock held by this call
trap 'code=$?; if [ -n "$PENDING" ]; then echo "exit=$code error=not-started" >"$PENDING/done"; fi
      if [ -n "$LOCK" ]; then rmdir "$LOCK" 2>/dev/null || true; fi' EXIT
busy() { [ ! -s "$1/done" ] && alive "$1"; }   # $1=run dir
valid() { case "$1" in ''|.*|*[!A-Za-z0-9._-]*) echo "invalid run name '$1' (letters, digits, . _ - only)" >&2; exit 2;; esac; }
# One lock per name, outside the run directory: claiming, cancelling and deleting a run never overlap.
lock() { # $1=name; fails when another call holds it
  local l="$RUNS/.lock-$1"
  mkdir "$l" 2>/dev/null || return 1
  LOCK="$l"
}
unlock() { rmdir "$LOCK" 2>/dev/null || true; LOCK=""; }
locked() { echo "run '$1' is being started, cancelled or cleaned by another call (if none is running, remove $RUNS/.lock-$1)" >&2; exit 1; }
job_pid() { # $1=run dir; run inside the job's subshell. Both files appear whole, the id first.
  local p; p=$(sh -c 'echo $PPID')
  echo "$p" >"$1/pid.new" && mv -f "$1/pid.new" "$1/pid"
  stamp "$p" >"$1/pidstart.new" || true; mv -f "$1/pidstart.new" "$1/pidstart"
}
rundir() { # validates the run name, claims its directory and sets D. Call it only once the inputs are known to be good.
  valid "$1"
  D="${RUNS:?}/$1"; mkdir -p "$D"; [ -f "$RUNS/.gitignore" ] || echo '*' >"$RUNS/.gitignore"   # keeps run output out of git
  lock "$1" || locked "$1"
  if busy "$D"; then echo "run '$1' is still running; wait for it or use another name" >&2; exit 1; fi
  rm -f "${D:?}/done" "${D:?}/pid" "${D:?}/pidstart" "${D:?}/current"
  if [ "$cmd" = resume ]; then   # read under the lock: a clean or another run may have come in between
    [ -s "$D/session" ] && [ "$(cat "$D/agent" 2>/dev/null || echo codex)" = "$AGENT" ] || { echo "run '$1' changed while it was being resumed; see: sidekicks.sh status $1" >&2; exit 1; }
    SID=$(cat "$D/session")
  else rm -f "${D:?}/session"; fi   # a new session: the old one must not be resumed in its place
  echo $$ >"$D/pid"
  PENDING="$D"
  date +%s >"$D/started"
  unlock
}
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }   # GNU, then BSD
# A worktree run works in $D/wt, made from the commit in $D/base. It is removed when its changes are landed or
# the run is cleaned, and at the end of a job that changed nothing, so no copies of the project pile up.
wt_make() { # $1=run dir: makes or reuses its worktree and points WORK at it
  local d="$1"
  if [ ! -d "$d/wt" ]; then
    git rev-parse -q --verify HEAD >/dev/null || { echo "a worktree needs a commit to start from" >&2; exit 1; }
    git worktree add -q --detach "$d/wt" HEAD >&2 || { echo "could not create a worktree in $d/wt" >&2; exit 1; }
    git rev-parse HEAD >"$d/base"
  fi
  WORK="$d/wt"
}
wt_remove() { # $1=run dir
  [ -e "$1/wt" ] || return 0
  git -C "$ROOT" worktree remove --force "$1/wt" >/dev/null 2>&1 || rm -rf "${1:?}/wt"
  git -C "$ROOT" worktree prune >/dev/null 2>&1 || true
}
wt_tidy() { # $1=run dir, at the end of a job: prints what became of the worktree for the done line
  local wt="$1/wt"; [ -d "$wt" ] || return 0
  if [ -z "$(git -C "$wt" status --porcelain 2>/dev/null)" ] && [ "$(git -C "$wt" rev-parse HEAD 2>/dev/null)" = "$(cat "$1/base" 2>/dev/null)" ]; then
    wt_remove "$1"; printf ' worktree=removed(no-changes)'
  else printf ' worktree=%s' "$wt"; fi
}
# A worktree whose work reached the project by git itself (a commit merged or fast-forwarded, not land) holds
# nothing of its own: it is clean and its HEAD is part of the project's HEAD.
wt_landed() { # $1=run dir
  local wt="$1/wt" s h
  [ -e "$wt/.git" ] && [ -s "$1/done" ] || return 1
  s=$(git -C "$wt" status --porcelain --untracked-files=normal --ignore-submodules=none 2>/dev/null) || return 1
  [ -z "$s" ] || return 1
  h=$(git -C "$wt" rev-parse -q --verify HEAD) || return 1
  git -C "$ROOT" merge-base --is-ancestor "$h" HEAD 2>/dev/null
}
wt_sweep() { # removes every such worktree; base stays, so resume can make a new one
  local d n
  for d in "$RUNS"/*/; do
    d="${d%/}"; n=$(basename "$d")
    [ -e "$d/wt" ] && ours "$d" && wt_landed "$d" || continue
    lock "$n" || continue
    # Looked at again under the lock: a resume may have started in between.
    if ! busy "$d" && wt_landed "$d"; then wt_remove "$d"; echo "removed worktree: $n (its commits are already in the project)"; fi
    unlock
  done
}
wt_merge() { # $1=run dir: when the patch does not apply as is, a three-way merge with the project's current files
  # (uncommitted and new ones included) against the worktree's base. Writes merge.patch and returns 1 on a conflict.
  local d="$1" tmp ours theirs oc tc out tree id=(-c user.name=sidekicks -c user.email=sidekicks@localhost)
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/sidekicks-land.XXXXXX") || return 2
  # Temporary indexes: neither the project's index nor the worktree's is touched.
  ours=$(GIT_INDEX_FILE="$tmp/ours" sh -c 'git -C "$1" add -A && git -C "$1" write-tree' _ "$ROOT") &&
  theirs=$(GIT_INDEX_FILE="$tmp/theirs" sh -c 'git -C "$1" add -A && git -C "$1" write-tree' _ "$d/wt") &&
  oc=$(git "${id[@]}" commit-tree "$ours" -m project) && tc=$(git "${id[@]}" commit-tree "$theirs" -m "$(basename "$d")") || { rm -rf "$tmp"; return 2; }
  rm -rf "$tmp"
  local rc=0; out=$(git merge-tree --write-tree --name-only --merge-base="$(cat "$d/base")" "$oc" "$tc") || rc=$?
  [ "$rc" -le 1 ] || return 2   # 1 is a conflict; anything else, git could not merge (older than 2.40?)
  if [ "$rc" = 1 ]; then
    # After the tree id come the conflicting paths, then a blank line and the messages.
    printf '%s\n' "$out" | sed -n '2,/^$/p' | sed '/^$/d' | sort -u >"$d/conflicts"
    return 1
  fi
  tree=$(printf '%s\n' "$out" | head -n 1)
  git diff --binary "$ours" "$tree" >"$d/merge.patch"
}
wt_patch() { # $1=run dir: writes everything the worktree changed since its base, new files included, to land.patch
  git -C "$1/wt" add -A && git -C "$1/wt" diff --cached --binary "$(cat "$1/base")" >"$1/land.patch"
}
span() { # $1=seconds
  if [ "$1" -ge 3600 ]; then printf '%dh%02dm' $(($1/3600)) $(($1%3600/60))
  elif [ "$1" -ge 60 ]; then printf '%dm%02ds' $(($1/60)) $(($1%60))
  else printf '%ds' "$1"; fi
}
about() { # $1=run dir: agent, and how long the last run has taken or took
  local a s end
  a=$(cat "$1/agent" 2>/dev/null || echo codex); s=$(cat "$1/started" 2>/dev/null || true)
  # Arithmetic below evaluates its input as an expression, so only a plain number gets there.
  case "$s" in *[!0-9]*|?????????????*) s="";; esac
  if [ -s "$1/done" ]; then end=$(mtime "$1/done"); elif alive "$1"; then end=$(date +%s); else end=""; fi
  if [ -n "$s" ] && [ -n "$end" ]; then printf '%s, %s' "$a" "$(span $((end > 10#$s ? end - 10#$s : 0)))"; else printf '%s' "$a"; fi
  [ ! -d "$1/wt" ] || printf ', worktree'
}
details() { # $1=run dir: model, session, and the end of the error log when the run did not succeed
  local n model err
  n=$(find "$1" -maxdepth 1 -name 'events*.jsonl' | wc -l | tr -d ' ')
  if [ -f "$1/review.err" ] && [ "$1/review.err" -nt "$1/events$((n-1)).jsonl" ]; then model="$1/model-review"; err="$1/review.err"
  else model="$1/model$((n-1))"; err="$1/err$((n-1)).log"; fi
  [ ! -f "$model" ] || echo "  $(cat "$model")"
  [ ! -s "$1/session" ] || echo "  session=$(cat "$1/session")"
  [ ! -d "$1/wt" ] || echo "  worktree=$1/wt (not landed: see diff, land or clean)"
  if ! busy "$1" && ! grep -q '^exit=0 ' "$1/done" 2>/dev/null && [ -s "$err" ]; then echo "  last lines of $err:"; tail -n 5 "$err" | sed 's/^/    /'; fi
}
ours() { [ ! -L "$1" ] && { [ -f "$1/agent" ] || [ -f "$1/done" ]; }; }   # $1=dir: made by this wrapper
tree() { # $1=pid: it and every process below it
  ps -A -o pid= -o ppid= | awk -v root="$1" '{kids[$2]=kids[$2] " " $1}
    END { q=root; while ((n=split(q,a," ")) > 0) { q=""; for (i=1;i<=n;i++) { print a[i]; q=q kids[a[i]] } } }'
}
cancel() { # $1=run dir
  local d="$1" name job pids found p i sid; name=$(basename "$d")
  lock "$name" || locked "$name"
  busy "$d" || { echo "run '$name' is not running" >&2; exit 1; }
  job=$(cat "$d/pid")
  # A process id can be reused after a crash or reboot: only the recorded job is stopped.
  [ -s "$d/pidstart" ] || { echo "run '$name' has no recorded job identity; nothing was stopped (stop process $job by hand)" >&2; exit 1; }
  # Freeze the whole tree before killing it: a frozen process starts nothing new and keeps its id.
  # The job stays alive until the end, so an interrupted cancel can simply be repeated.
  kill -STOP "$job" 2>/dev/null || true
  pids="$job"
  for i in 1 2 3 4 5; do
    found=$(tree "$job" | tr '\n' ' ')
    for p in $found; do kill -STOP "$p" 2>/dev/null || true; done
    [ "$found" != "$pids " ] || break
    pids="${found% }"
  done
  if [ -s "$d/done" ]; then   # it finished on its own just before
    for p in $pids; do kill -CONT "$p" 2>/dev/null || true; done
    unlock; echo "run '$name' finished before it could be cancelled: $(cat "$d/done")"; return 0
  fi
  for p in $pids; do [ "$p" = "$job" ] || kill -9 "$p" 2>/dev/null || true; done
  kill -9 "$job" 2>/dev/null || true
  sleep 0.3
  for p in $pids; do
    case "$(ps -o stat= -p "$p" 2>/dev/null)" in ''|*Z*) ;; *) echo "run '$name': process $p could not be stopped" >&2; exit 1;; esac
  done
  if [ -s "$d/current" ]; then   # only the events of the cancelled attempt
    sid=$(grep -o '"thread_id":"[^"]*"' "$d/$(cat "$d/current")" 2>/dev/null | head -n 1 | cut -d'"' -f4 || true)
    [ -z "$sid" ] || echo "$sid" >"$d/session"
  fi
  echo "exit=130 error=cancelled" >"$d/done"   # last: until here the name stays locked
  unlock
  echo "cancelled: $name"
}
launched() { # $1=dir: return only once the job has recorded its own pid
  local i=0
  while [ ! -s "$1/done" ] && [ ! -f "$1/pidstart" ] && [ $i -lt 100 ]; do sleep 0.05; i=$((i+1)); done
  PENDING=""
}
# Codex can exit 0 although its credits or usage limit ran out; its error log says so, and the run is then reported as failed (75).
LIMIT_WORDS='usage limit|out of credits|credits? (have|has )?(run out|exhausted)|rate limit'
# Codex retries a model that is at capacity up to five times, writing each try as an error event (not to err*.log) and waiting meanwhile.
CAP_WORDS='at capacity'
capacity() { # $1=dir: print "retry n/5" when the newest event of the run is such an error
  local f last; f=$(ls -t "$1"/events*.jsonl 2>/dev/null | head -n 1 || true); [ -n "$f" ] || return 1
  last=$(tail -n 1 "$f" 2>/dev/null); case "$last" in *'"type":"error"'*) ;; *) return 1;; esac
  printf '%s' "$last" | grep -qiE "$CAP_WORDS" || return 1
  printf '%s\n' "$last" | sed -n 's/.*Reconnecting\.\.\. \([0-9]*\/[0-9]*\).*/retry \1/p'; return 0
}
cap_state() { local r; r=$(capacity "$1") || return 0; printf ', waiting: model at capacity (%s); consider cancelling and using another model or agent' "${r:-retrying}"; }
start() { # $1=dir, rest=codex command; runs it in the background and records the session id
  local d="$1"; shift; local n; n=$(find "$d" -maxdepth 1 -name 'events*.jsonl' | wc -l | tr -d ' ')
  local ev="$d/events$n.jsonl" out="$d/out$n.md"
  echo "$LABEL" >"$d/model$n"; echo codex >"$d/agent"; echo "events$n.jsonl" >"$d/current"
  # Double fork + nohup: the job survives the calling shell. stdin from /dev/null so Codex never waits for input.
  ( ( set +e; cd "$WORK"; job_pid "$d"; nohup "$@" -o "$out" </dev/null >"$ev" 2>"$d/err$n.log"; code=$?
      cd "$ROOT"; sid=$(grep -m1 -o '"thread_id":"[^"]*"' "$ev" | cut -d'"' -f4); [ -n "$sid" ] && echo "$sid" >"$d/session"
      note=""; if [ "$code" = 0 ] && grep -qiE "$LIMIT_WORDS" "$d/err$n.log" 2>/dev/null; then code=75; note=" error=limit"; elif [ "$code" != 0 ] && [ "$code" != 130 ] && capacity "$d" >/dev/null; then note=" error=capacity"; fi
      echo "exit=$code out=$out$note$(wt_tidy "$d")" >"$d/done" ) >/dev/null 2>&1 & )
  launched "$d"
  echo "started: $d ($LABEL, output $out)"
}
# agy exits 0 and reports SUCCESS even when a tool was denied or nothing was produced, so the result event is checked here.
agy_job() { # $1=dir $2=n $3=1 if structured output is expected, rest=agy command; the prompt is in prompt<n>.jsonl
  local d="$1" n="$2" structured="$3"; shift 3
  local ev="$d/events$n.jsonl" out="$d/out$n.md" code res sid denied field='.response // empty'
  [ "$structured" = 1 ] && field='.structured_output // empty'
  cd "$WORK"; job_pid "$d"
  nohup "$@" <"$d/prompt$n.jsonl" >"$ev" 2>"$d/err$n.log"; code=$?
  cd "$ROOT"
  res=$(jq -Rc 'fromjson? | select(.event=="result") | .result' "$ev" | tail -n 1)
  printf '%s' "$res" | jq -r "$field" >"$out"
  sid=$(printf '%s' "$res" | jq -r '.conversation_id // empty'); [ -n "$sid" ] && echo "$sid" >"$d/session"
  denied=$(printf '%s' "$res" | jq -r '[.denied_actions[]?.display_name] | unique | join(",")')
  if [ "$code" = 0 ] && { [ "$(printf '%s' "$res" | jq -r '.status // empty')" != SUCCESS ] || [ ! -s "$out" ]; }; then code=1; fi
  echo "exit=$code out=$out${denied:+ denied=$denied}$(wt_tidy "$d")" >"$d/done"
}
# agy can run commands in its own terminal sandbox: writes only in the workspace and temp folders, no network,
# .git read-only. Only tried on macOS, so only there by default.
agy_shell() { case "${SIDEKICKS_AGY_SHELL:-}" in 1) true;; 0) false;; *) [ "$(uname -s)" = Darwin ];; esac; }
# The sandbox hides the home folder. Prints what is granted for reading: the toolchains installed there (their
# program and library folders only, as what lies beside them can hold tokens), a worktree's repository and
# SIDEKICKS_AGY_READ.
agy_reads() {
  local c p q bin top s
  for c in node npm python3 pnpm yarn bun deno go cargo rustc java mvn gradle dotnet ruby flutter dart; do
    p=$(command -v "$c" 2>/dev/null) || continue
    for q in "$p" "$(realpath "$p" 2>/dev/null || true)"; do
      case "$q" in "${HOME:?}"/*) ;; *) continue;; esac
      bin=$(dirname "$q"); [ "$bin" != "$HOME" ] || continue
      echo "$bin"
      [ "$(basename "$bin")" = bin ] || continue
      top=$(dirname "$bin"); [ "$top" != "$HOME" ] || continue
      for s in lib libexec include; do [ ! -d "$top/$s" ] || echo "$top/$s"; done
    done
  done
  [ "$WORK" = "$ROOT" ] || (cd "$WORK" && cd "$(git rev-parse --git-common-dir)" && pwd) 2>/dev/null || true
  printf '%s\n' "${SIDEKICKS_AGY_READ:-}" | tr ':' '\n'
}
# On Linux agy reads its sign-in from a token file only in an SSH session, and asks to sign in again where the SSH
# variables are missing (as in a Claude Code session on a server). With such a file there, it is told it is in one.
agy_signin() {
  local f
  [ "$(uname -s)" = Linux ] && [ -z "${SSH_CONNECTION:-}${SSH_CLIENT:-}${SSH_TTY:-}" ] || return 0
  for f in "${HOME:-}"/.gemini/antigravity-cli/antigravity-oauth-token*; do
    [ ! -s "$f" ] || export SSH_CONNECTION="127.0.0.1 0 127.0.0.1 22"
  done
}
# MCP tools are denied. With a Lore server configured, its three read tools (get_context, search, read) are the one exception. A deny rule
# beats an allow rule in agy and only "mcp(*)" or "mcp(<server>/*)" can be a wildcard, so mcp(*) cannot be kept next to the allow rules:
# every other configured server is denied by name, and so is every Lore tool but the three. Without Lore nothing changes.
agy_mcp() { # sets MCP_DENY and MCP_ALLOW, JSON list items
  local s lore= others=
  MCP_DENY='"mcp(*)"'; MCP_ALLOW=
  while read -r s _; do
    case "$s" in "") ;; lore) lore=1 ;; *) others="$others,$(jq -nc --arg v "mcp($s/*)" '$v')" ;; esac
  done < <(agy mcp list 2>/dev/null | tail -n +2)
  [ -n "$lore" ] || return 0
  MCP_DENY='"mcp(lore/create_note)","mcp(lore/update_note)","mcp(lore/forget)","mcp(lore/list_projects)","mcp(lore/list_recent)"'"$others"
  MCP_ALLOW='"mcp(lore/get_context)","mcp(lore/search)","mcp(lore/read)"'
}
agy_start() { # $1=dir $2=write|read $3=schema path or "" $4=prompt $5=session id or ""
  agy_signin
  local d="$1" n; n=$(find "$d" -maxdepth 1 -name 'events*.jsonl' | wc -l | tr -d ' ')
  agy_mcp
  local deny="\"command(*)\",$MCP_DENY" note="You cannot run shell commands; use your file reading and search tools. Do not try to build or test."
  local a=(agy -p= --input-format stream-json --output-format stream-json --add-dir "$WORK" --settings "$d/settings$n.json")
  if [ -n "$UNSAFE" ] && [ "$2" = write ] && [ "${SIDEKICKS_AGY_SHELL:-}" != 0 ]; then
    a+=(--mode accept-edits)
    note="You can run shell commands, for example to build and test. They are not sandboxed: they run with the user's full access. Change files only inside the workspace and temporary folders, and do not commit. Say in your report what you changed outside the workspace, such as installed packages."
    echo '{"enableTerminalSandbox":false,"toolPermission":"always-proceed","permissions":{"deny":['"$MCP_DENY"'],"allow":["read_file(*)"'"${MCP_ALLOW:+,$MCP_ALLOW}"']}}' >"$d/settings$n.json"
  elif [ "$2" = write ] && agy_shell; then
    a+=(--mode accept-edits --sandbox)
    note="You can run shell commands, for example to build and test. They run in a sandbox: they can write only inside the workspace and temporary folders, have no network, and cannot change .git, so do not commit or install packages. Never ask to run a command outside the sandbox: it is refused and ends your run without an answer. Say in your report if the sandbox stopped a command."
    agy_reads | jq -Rsc --argjson deny "[$MCP_DENY]" --argjson mcp "[${MCP_ALLOW}]" '{enableTerminalSandbox:true,toolPermission:"proceed-in-sandbox",permissions:{deny:$deny,allow:((split("\n")|map(select(length>0))|unique|map("read_file(\(.))"))+$mcp)}}' >"$d/settings$n.json"
  else
    if [ "$2" = write ]; then a+=(--mode accept-edits)
    else deny="\"write_file(*)\",$deny"; note="$note This is a read-only task: do not create or change any file."; fi
    # Deny rules are what enforce the mode: in print mode --add-dir allows writes, and command allow rules also pass chained commands.
    local allow="${UNSAFE:+\"read_file(*)\"}"; allow="$allow${allow:+${MCP_ALLOW:+,}}$MCP_ALLOW"
    echo "{\"permissions\":{\"deny\":[$deny]${allow:+,\"allow\":[$allow]}}}" >"$d/settings$n.json"
  fi
  [ -n "$3" ] && a+=(--json-schema "$3")
  [ -n "${5:-}" ] && a+=(--conversation "$5")
  printf '%s\n\n%s' "$note" "$4" | jq -Rsc '{event:"user",message:{content:.}}' >"$d/prompt$n.jsonl"
  echo "$LABEL" >"$d/model$n"; echo agy >"$d/agent"
  local structured=0; [ -n "$3" ] && structured=1
  ( ( set +e; agy_job "$d" "$n" "$structured" "${a[@]}" ${AG[@]+"${AG[@]}"} ) >/dev/null 2>&1 & )
  launched "$d"
  echo "started: $d ($LABEL, output $d/out$n.md)"
}
changes() { # agy cannot run git, so the change itself goes into the prompt
  case "${1:-}" in
    --commit) git show "$2";;
    --base)   git diff "$2...HEAD";;
    *)        git diff HEAD && printf '\ngit status (read untracked files yourself):\n' && git status --short --untracked-files=all;;
  esac
}
target() { # turns the challenge target into the git command Codex should run itself
  case "${1:-}" in
    --commit) echo "the commit shown by \`git show $2\`";;
    --base)   echo "the branch diff shown by \`git diff $2...HEAD\`";;
    *)        echo "the uncommitted changes shown by \`git diff HEAD\` and \`git status\` (including untracked new files)";;
  esac
}
parse_target() { # reads a leading target option into TGT (empty if none) and its length into USED
  TGT=(); USED=0
  case "${1:-}" in
    --uncommitted) TGT=(--uncommitted); USED=1;;
    --commit|--base)
      [ $# -ge 2 ] && [ -n "$2" ] || { echo "$1 needs a value" >&2; exit 2; }
      git rev-parse --verify --quiet "$2^{commit}" >/dev/null || { echo "$1: '$2' is not a commit in $ROOT" >&2; exit 2; }
      TGT=("$1" "$2"); USED=2;;
    --*) echo "unknown option '$1'" >&2; exit 2;;
  esac
}
CHECK=(); [ "${SIDEKICKS_SKIP_GIT_CHECK:-}" = 1 ] && CHECK=(--skip-git-repo-check)
structured() { # $1=dir $2=prompt: read-only run with findings.schema.json output
  if [ "$AGENT" = agy ]; then agy_start "$1" read "$SCHEMA" "$2"
  else start "$1" codex exec -C "$ROOT" ${CHECK[@]+"${CHECK[@]}"} ${OPTS[@]+"${OPTS[@]}"} -s "$(sandbox read)" --json --output-schema "$SCHEMA" "$(guard read "$2")"; fi
}
# One line each: "ok|info|warn|missing <id>: <text>". Exits 1 when something is missing.
say() { printf '%s %s: %s\n' "$1" "$2" "$3"; [ "$1" != missing ] || BAD=1; }
lists() { # $1=help text, rest=words it must contain: prints those it does not
  local help="$1" w; shift
  for w in "$@"; do case "$help" in *"$w"*) ;; *) printf '%s ' "$w";; esac; done
}
doctor() {
  BAD=0; local v lack codex="" agy=""
  command -v codex >/dev/null && codex=1; command -v agy >/dev/null && agy=1
  if command -v git >/dev/null; then say ok git "$(git --version)"; else say missing git "git is not installed"; fi
  [ -n "$codex$agy" ] || say missing agent "neither codex nor agy is on PATH; install Codex with: npm install -g @openai/codex"
  [ -z "$UNSAFE" ] || say info sandbox "off (SIDEKICKS_SANDBOX): the agents run with your full access"
  if [ -n "$codex" ]; then
    v=$(codex --version </dev/null 2>&1 | tail -n 1) || v="version unknown"
    lack=$(lists "$(codex exec --help </dev/null 2>&1)" --json --output-schema --sandbox resume)
    if [ -n "$lack" ]; then say missing codex-flags "$v lacks: ${lack}(update Codex)"; else say ok codex "$v"; fi
    if codex login status </dev/null >/dev/null 2>&1; then say ok codex-login "signed in"
    else say missing codex-login "not signed in; run in your own terminal: codex login"; fi
  elif [ -n "$agy" ]; then
    if [ "${SIDEKICKS_AGENT:-}" = agy ]; then say info codex "not installed (agy is the default agent)"
    else say warn default-agent "codex is not installed but is the default agent; set SIDEKICKS_AGENT=agy or install it"; fi
  fi
  if [ -n "$agy" ]; then
    v=$(agy --version </dev/null 2>&1 | tail -n 1) || v="version unknown"
    local want=(--input-format --output-format --json-schema --conversation --settings --add-dir --mode)
    [ -n "$UNSAFE" ] || ! agy_shell || want+=(--sandbox)
    lack=$(lists "$(agy --help </dev/null 2>&1)" "${want[@]}")
    if [ -n "$lack" ]; then say missing agy-flags "agy $v lacks: ${lack}(update agy)"; else say ok agy "agy $v (sign-in not checked: agy models)"; fi
    if command -v jq >/dev/null; then say ok jq "$(jq --version)"; else say missing jq "agy needs jq (macOS: brew install jq)"; fi
  elif [ -n "$codex" ]; then say info agy "not installed (optional)"; fi
  return "$BAD"
}
# How much of each agent's limits is used, read the way the ai-limits plugin does it. Prints "<used> <window minutes>" lines.
codex_read() {
  local f p q; f=$(mktemp "${TMPDIR:-/tmp}/sidekicks-limits.XXXXXX")
  # The app server drops a request on end of input, so the input stays open until the answer is there.
  ( { printf '%s\n' '{"id":1,"method":"initialize","params":{"clientInfo":{"name":"sidekicks","version":"1"}}}' '{"method":"initialized","params":{}}' '{"id":2,"method":"account/rateLimits/read","params":{}}'; sleep 15; } | codex -s read-only -a never app-server >"$f" 2>/dev/null ) >/dev/null 2>&1 &
  p=$!
  for _ in $(seq 150); do grep -q '"id":2' "$f" 2>/dev/null && break; kill -0 "$p" 2>/dev/null || break; sleep 0.1; done
  for q in $(tree "$p"); do kill "$q" 2>/dev/null || true; done
  if command -v jq >/dev/null; then
    jq -Rr 'fromjson? | select(.id==2) | .result.rateLimits | [.primary,.secondary][] | select(.usedPercent != null) | "\(.usedPercent|round) \(.windowDurationMins)"' "$f" 2>/dev/null || true
  else
    grep '"id":2' "$f" | grep -o '"usedPercent":[0-9.]*\|"windowDurationMins":[0-9]*' | sed 's/.*://' | paste - - | awk '{printf "%d %d\n", $1+0.5, $2}' || true
  fi
  rm -f "$f"
}
agy_read() { # only the Gemini group counts; the other models have a group of their own
  agy_signin
  agy -p /usage --output-format json </dev/null 2>/dev/null | jq -Rr 'fromjson? | .command.data.groups[]? | select((.name // "") | test("^gemini"; "i")) | .buckets[]? | select(.remaining_fraction != null) | "\((100 - .remaining_fraction * 100) | round) \(if .window == "5h" then 300 elif .window == "weekly" then 10080 else 0 end)"' || true
}
limits() { # a reading is kept for 2 minutes: Codex takes a few seconds to answer
  local a r cache used mins line high five week
  for a in codex agy; do
    command -v "$a" >/dev/null || continue
    [ "$a" != agy ] || command -v jq >/dev/null || continue
    cache="$RUNS/.limits-$a"; r=""
    if [ ! -L "$RUNS" ] && [ -s "$cache" ] && [ $(( $(date +%s) - $(mtime "$cache") )) -lt 120 ]; then r=$(cat "$cache"); fi
    if [ -z "$r" ]; then
      r=$("${a}_read")
      [ -z "$r" ] || [ -L "$RUNS" ] || { mkdir -p "$RUNS"; printf '%s\n' "$r" >"$cache"; }
    fi
    if [ -z "$r" ]; then echo "$a: no reading (not signed in, or too slow)"; continue; fi
    line="$a:"; high=""; five=""; week=""
    while read -r used mins; do
      case "$mins" in 300) five=" 5h=$used%";; 10080) week=" week=$used%";; *) continue;; esac
      [ "$used" -le 90 ] || high=1
    done <<<"$r"
    echo "$line$five$week${high:+ HIGH}"
  done
  return 0
}
case "$cmd" in run|status) [ -L "$RUNS" ] || wt_sweep >&2;; esac
case "$cmd" in
  doctor) doctor;;
  limits) limits;;
  sweep)  [ -L "$RUNS" ] || wt_sweep;;
  run)    [ $# -ge 3 ] || usage; sb=$(sandbox "$2"); task=$(text "$3"); valid "$1"
          [ -z "$WORKTREE" ] || [ "$2" = write ] || { echo "-w is for write runs" >&2; exit 2; }
          [ ! -d "$RUNS/$1/wt" ] || busy "$RUNS/$1" || { echo "run '$1' has a worktree that was not landed; land or clean it first, or resume it" >&2; exit 1; }
          rundir "$1"; d="$D"; rm -f "$d/base"; [ -z "$WORKTREE" ] || wt_make "$d"
          if [ "$AGENT" = agy ]; then agy_start "$d" "$2" "" "$task"
          else start "$d" codex exec -C "$WORK" ${CHECK[@]+"${CHECK[@]}"} ${OPTS[@]+"${OPTS[@]}"} -s "$sb" --json "$(guard "$2" "$task")"; fi;;
  resume) [ $# -ge 3 ] || usage; sb=$(sandbox "$2"); task=$(text "$3")
          [ -s "$RUNS/$1/session" ] || { echo "no session recorded for '$1' (still running, or it never started; see: sidekicks.sh status $1)" >&2; exit 1; }
          rundir "$1"; d="$D"; sid="$SID"
          # A worktree run goes on in its worktree; one removed for having no changes is made again from HEAD.
          if [ -s "$d/base" ]; then wt_make "$d"; fi
          if [ "$AGENT" = agy ]; then agy_start "$d" "$2" "" "$task" "$sid"
          else start "$d" codex exec resume "$sid" ${CHECK[@]+"${CHECK[@]}"} ${OPTS[@]+"${OPTS[@]}"} -c "sandbox_mode=\"$sb\"" --json "$(guard "$2" "$task")"; fi;;
  audit)  [ $# -ge 2 ] || usage; focus=$(text "$2"); rundir "$1"; d="$D"
          prompt="Code review (read-only). $focus
Report each finding with a concrete scenario and file:line. Mark anything you are not sure of as confidence=possible."
          structured "$d" "$prompt";;
  challenge)
          [ $# -ge 1 ] || usage; name="$1"; shift; parse_target "$@"; tgt=$(target ${TGT[@]+"${TGT[@]}"}); diff=""
          if [ "$AGENT" = agy ]; then diff=$(changes ${TGT[@]+"${TGT[@]}"}); tgt="the change included at the end of this message"; fi
          shift "$USED"; focus=""; [ $# -ge 1 ] && focus=$(text "$1")
          prompt="Adversarial code review (read-only). Under review: $tgt. Read the surrounding code where needed.
The goal is not to approve the change but to try to show it is wrong: broken invariants, missing guards, unhandled error paths,
and assumptions that stop holding under retries, concurrent operations, partially completed operations and bad input.
Question the chosen approach itself too: was there a simpler or safer way?
${focus:+Priority focus: $focus. Weight this, but still report any other significant problem you can defend.}
Report only findings that matter; no style, naming or unsupported suspicion. Prefer one strong finding over several weak ones.
In each finding's scenario field give, in order: what breaks, why this code path is reachable, the likely impact, and a concrete change that reduces the risk.
Do not invent files, lines or behavior; mark a finding that rests on inference as confidence=possible. If the change is sound, say so
plainly in summary and leave findings empty. Write summary as a short ship / do-not-ship assessment."
          rundir "$name"; structured "$D" "$prompt${diff:+

Change under review:
$diff}";;
  review) [ $# -ge 1 ] || usage; name="$1"; shift; parse_target "$@"; shift "$USED"
          extra=""; [ $# -ge 1 ] && extra=$(text "$1")
          if [ "$AGENT" = agy ]; then
            diff=$(changes ${TGT[@]+"${TGT[@]}"}); rundir "$name"
            agy_start "$D" read "" "Code review of the change below. Read the surrounding code where needed. List real problems, most severe first, each with file:line and a concrete scenario. $extra

$diff"
            exit 0
          fi
          # codex review takes a target option or instructions, never both: with instructions the target goes into the text.
          if [ -n "$extra" ]; then args=("$extra

Review $(target ${TGT[@]+"${TGT[@]}"}).")
          elif [ ${#TGT[@]} -gt 0 ]; then args=("${TGT[@]}")
          else args=(--uncommitted); fi
          # codex review has no -s option. With a target flag there is no prompt to carry the read-only rule.
          if [ -n "$UNSAFE" ]; then RC+=(-c 'sandbox_mode="danger-full-access"'); [ -z "$extra" ] || args=("$(guard read "${args[0]}")"); fi
          rundir "$name"; d="$D"; echo "$LABEL" >"$d/model-review"; echo codex >"$d/agent"
          ( ( set +e; job_pid "$d"; nohup codex review ${RC[@]+"${RC[@]}"} "${args[@]}" </dev/null >"$d/review.md" 2>"$d/review.err"; echo "exit=$? out=$d/review.md" >"$d/done" ) >/dev/null 2>&1 & )
          launched "$d"
          echo "started: $d ($LABEL, output $d/review.md)";;
  wait)   [ $# -ge 1 ] || usage; d="$RUNS/$1"; [ -d "$d" ] || { echo "no run named '$1'" >&2; exit 1; }
          gone=0
          while [ ! -s "$d/done" ]; do
            if ! alive "$d"; then
              gone=$((gone+1)); sleep 1
              # While the name is locked a cancel may still be about to write done.
              if [ ! -s "$d/done" ] && { [ ! -d "$RUNS/.lock-$1" ] || [ $gone -ge 5 ]; }; then echo "$1: the job process ended without writing done; see $d" >&2; exit 1; fi
            fi
            sleep 3
          done
          echo "$1 finished: $(cat "$d/done")";;
  diff|land)
          [ $# -ge 1 ] || usage; valid "$1"; d="$RUNS/$1"; [ -d "$d" ] || { echo "no run named '$1'" >&2; exit 1; }
          [ -d "$d/wt" ] && [ -s "$d/base" ] || { echo "run '$1' has no worktree (run it with -w; a landed or empty one is already removed)" >&2; exit 1; }
          lock "$1" || locked "$1"
          ! busy "$d" || { echo "run '$1' is still running" >&2; exit 1; }
          if [ "$cmd" = land ] && wt_landed "$d"; then
            wt_remove "$d"; rm -f "$d/base"; unlock; echo "landed: $1 (its commits were already in $ROOT; worktree removed)"; exit 0
          fi
          wt_patch "$d" || { echo "could not read the changes in $d/wt" >&2; exit 1; }
          if [ "$cmd" = diff ]; then
            if [ -s "$d/land.patch" ]; then git apply --stat "$d/land.patch"; echo "patch: $d/land.patch"; else echo "no changes"; fi
            unlock; exit 0
          fi
          if [ -s "$d/land.patch" ]; then
            # git apply changes nothing unless every part applies; if it does not, the changes are merged three-way.
            if ! git -C "$ROOT" apply --whitespace=nowarn "$d/land.patch" 2>/dev/null; then
              rm -f "$d/conflicts"; code=0; wt_merge "$d" || code=$?
              if [ "$code" = 1 ]; then
                echo "the changes conflict with the project in: $(tr '\n' ' ' <"$d/conflicts")" >&2
                echo "nothing was changed. Worktree kept: $d/wt, patch: $d/land.patch" >&2; exit 1
              fi
              [ "$code" = 0 ] && git -C "$ROOT" apply --whitespace=nowarn "$d/merge.patch" ||
                { echo "the changes could not be merged into $ROOT; nothing was changed. Worktree kept: $d/wt, patch: $d/land.patch" >&2; exit 1; }
              echo "merged with the project's own changes"
            fi
            git -C "$ROOT" apply --stat "$d/land.patch"
          fi
          wt_remove "$d"; rm -f "$d/base"; unlock
          echo "landed: $1 (changes are uncommitted in $ROOT; worktree removed)";;
  tail)   [ $# -ge 1 ] || usage; valid "$1"; d="$RUNS/$1"; [ -d "$d" ] || { echo "no run named '$1'" >&2; exit 1; }
          lines="${2:-15}"; case "$lines" in ''|*[!0-9]*) echo "lines must be a number" >&2; exit 2;; esac
          f=$(ls -t "$d"/events*.jsonl "$d"/review.md 2>/dev/null | head -n 1 || true)
          [ -n "$f" ] || { echo "run '$1' has written no events yet" >&2; exit 1; }
          if [ -s "$d/done" ]; then echo "state: $(cat "$d/done")"; elif alive "$d"; then echo "state: running$(cap_state "$d")"; else echo "state: dead"; fi
          echo "last write to $(basename "$f"): $(span $(( $(date +%s) - $(mtime "$f") )) ) ago"
          tail -n "$lines" "$f" | cut -c1-300;;
  status) found=0
          for d in "$RUNS"/${1:-*}/; do
            d="${d%/}"; [ -d "$d" ] || continue
            found=1
            if [ -s "$d/done" ]; then state=$(cat "$d/done")
            elif alive "$d"; then state="running$(cap_state "$d")"
            elif [ -s "$d/done" ]; then state=$(cat "$d/done")   # it finished between the two checks
            else state="dead (ended without a result; see $d)"; fi
            printf '%-28s %s  [%s]\n' "$(basename "$d")" "$state" "$(about "$d")"
            [ $# -eq 0 ] || details "$d"
          done
          [ $# -eq 0 ] || [ "$found" = 1 ] || { echo "no run named '$1'" >&2; exit 1; };;
  cancel) [ $# -ge 1 ] || usage; valid "$1"; [ -d "$RUNS/$1" ] || { echo "no run named '$1'" >&2; exit 1; }
          cancel "$RUNS/$1";;
  clean)  [ $# -ge 1 ] || usage
          # Deleting through a link would reach outside the project.
          [ ! -L "$RUNS" ] || { echo "$RUNS is a link; delete runs there by hand" >&2; exit 1; }
          if [ "$1" = --all ]; then
            for d in "$RUNS"/*/; do
              d="${d%/}"; [ -d "$d" ] || continue; n=$(basename "$d")
              if ! ours "$d"; then echo "kept (not a run folder): $n"
              elif ! lock "$n"; then echo "kept (in use): $n"
              else
                if busy "$d"; then echo "kept (running): $n"; else wt_remove "$d"; rm -rf "${RUNS:?}/${n:?}"; echo "removed: $n"; fi
                unlock
              fi
            done
          else
            valid "$1"; d="$RUNS/$1"; [ -d "$d" ] || { echo "no run named '$1'" >&2; exit 1; }
            ours "$d" || { echo "$d is not a run folder; left alone" >&2; exit 1; }
            lock "$1" || locked "$1"
            ! busy "$d" || { echo "run '$1' is still running; cancel it first" >&2; exit 1; }
            wt_remove "$d"; rm -rf "${RUNS:?}/${1:?}"; unlock; echo "removed: $1"
          fi;;
  *) usage;;
esac
