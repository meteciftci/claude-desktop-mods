#!/usr/bin/env bash
# Tests both wrappers against stand-ins for codex and agy: no account, network or credits.
#   bash tests/run.sh          sidekicks.sh, and sidekicks.ps1 too when pwsh is installed
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPTS="$HERE/../scripts"
PWSH="$(command -v pwsh || true)"
T="$(mktemp -d "${TMPDIR:-/tmp}/sidekicks-test.XXXXXX")" || exit 1
mkdir -p "$T/bin"

cat >"$T/bin/codex" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" "cwd=$PWD" >>"$SIDEKICKS_LOG"
case "$1 $2" in
  "--version "*) echo "codex-cli 0.173.0"; exit 0;;
  "exec --help") echo "--json --output-schema --sandbox resume"; exit 0;;
  "login status") exit "${STUB_LOGIN:-0}";;
esac
case " $* " in *" app-server "*)
  echo '{"id":1,"result":{}}'
  echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":45,"windowDurationMins":300,"resetsAt":999},"secondary":{"usedPercent":95,"windowDurationMins":10080,"resetsAt":999}}}}'
  exit 0;;
esac
[ "$1" = exec ] && [ -n "$STUB_LIMIT" ] && echo "You have hit your usage limit." >&2
[ "$1" = exec ] && [ -n "$STUB_WRITE" ] && echo changed >"$STUB_WRITE"
[ "$1" = exec ] && [ -z "$STUB_QUIET" ] && echo '{"type":"thread.started","thread_id":"T1"}'
[ "$1" = exec ] && [ -n "$STUB_CAP" ] && echo '{"type":"error","message":"Reconnecting... 2/5 (Selected model is at capacity. Please try a different model.)"}'
[ "$1" = exec ] && [ "$STUB_CAP" = fail ] && exit 1
sleep "${STUB_SLEEP:-0}"
[ "$1" = review ] && echo "review text"
while [ $# -gt 0 ]; do [ "$1" = -o ] && echo report >"$2"; shift; done
EOF
cat >"$T/bin/agy" <<'EOF'
#!/bin/sh
case "$1" in
  --version) echo 1.5.21; exit 0;;
  mcp) echo "NAME TYPE STATUS COMMAND/URL"; [ -z "$STUB_AGY_MCP" ] || printf '%s\n' $STUB_AGY_MCP | sed 's/$/ http enabled http:\/\/x/'; exit 0;;
  -p) echo '{"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.68},{"window":"5h","remaining_fraction":0.95}]},{"name":"Claude and GPT models","buckets":[{"window":"weekly","remaining_fraction":0.5}]}]}}}'; exit 0;;
  --help) echo "--input-format --output-format --json-schema --conversation --settings --add-dir --mode ${STUB_AGY_OLD:-"--sandbox"}"; exit 0;;
esac
cat >>"$SIDEKICKS_LOG"; echo "cwd=$PWD" >>"$SIDEKICKS_LOG"
printf '%s\n' "$@" "ssh=${SSH_CONNECTION:-}" >>"$SIDEKICKS_LOG"
while [ $# -gt 0 ]; do [ "$1" = --settings ] && cat "$2" >>"$SIDEKICKS_LOG"; shift; done
[ -n "$STUB_WRITE" ] && echo changed >"$STUB_WRITE"
echo '{"event":"result","result":{"status":"SUCCESS","response":"agy report","conversation_id":"A1"}}'
EOF
chmod +x "$T/bin/codex" "$T/bin/agy"
export PATH="$T/bin:$PATH" SIDEKICKS_LOG="$T/log"
unset SIDEKICKS_SANDBOX STUB_QUIET STUB_LOGIN STUB_AGY_OLD SIDEKICKS_AGY_SHELL SIDEKICKS_AGY_READ SIDEKICKS_AGENT SIDEKICKS_MODEL SIDEKICKS_EFFORT SIDEKICKS_AGY_MODEL SIDEKICKS_AGY_EFFORT SIDEKICKS_ROOT SIDEKICKS_SKIP_GIT_CHECK

FAIL=0
check() { # $1=description, rest=command that must succeed
  local what="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "  ok    $what"; else echo "  FAIL  $what"; FAIL=1; fi
}
logged() { grep -qx -- "$1" "$SIDEKICKS_LOG"; }
has() { case "$1" in *"$2"*) true;; *) false;; esac; }
fails() { ! "$@"; }

suite() { # $1=sh|ps
  local kind="$1"
  X() { if [ "$kind" = sh ]; then bash "$SCRIPTS/sidekicks.sh" "$@"; else "$PWSH" -NoProfile -File "$SCRIPTS/sidekicks.ps1" "$@"; fi; }
  XA() { if [ "$kind" = sh ]; then X -a agy "$@"; else X "$@" -Agent agy; fi; }
  XW() { if [ "$kind" = sh ]; then X -w "$@"; else X "$@" -Worktree; fi; }
  worktrees() { git worktree list | wc -l | tr -d ' '; }
  local P="$T/proj-$kind" out
  mkdir -p "$P"; cd "$P" || exit 1
  git init -q; git -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
  : >"$SIDEKICKS_LOG"

  check "run finishes and records the session" eval 'X run a read task && X wait a && grep -q T1 .sidekicks-runs/a/session'
  check "resume uses the recorded session" eval ': >"$SIDEKICKS_LOG"; X resume a read more && X wait a && logged T1'

  out="$(X limits 2>&1)"
  check "limits shows how much of Codex's limits is used, and flags a high one" has "$out" "codex: 5h=45% week=95% HIGH"
  check "limits shows the Gemini group of agy, and no flag when none is high" has "$out" "agy: 5h=5% week=32%"
  check "limits keeps the reading for a while" test -s .sidekicks-runs/.limits-codex
  check "limits answers the same from that reading" eval '[ "$(X limits 2>&1)" = "$out" ]'
  check "a Codex run that hit its limit is reported as failed" eval 'STUB_LIMIT=1 X run hit read task && X wait hit && grep -q "^exit=75 .*error=limit" .sidekicks-runs/hit/done'
  check "a run that did not hit a limit is not" eval 'grep -q "^exit=0 " .sidekicks-runs/a/done'
  check "a Codex run that ends at a model's capacity says so" eval 'STUB_CAP=fail X run cap1 read task && X wait cap1; grep -q "^exit=1 .*error=capacity" .sidekicks-runs/cap1/done'
  check "a run that ended some other way does not" eval '! grep -q "error=capacity" .sidekicks-runs/a/done'
  if [ "$kind" = sh ]; then
    # only sidekicks.sh has the events while the job runs
    STUB_CAP=wait STUB_SLEEP=4 X run cap2 read task >/dev/null 2>&1; sleep 1
    check "status of a run waiting for a model at capacity says so" eval 'X status cap2 2>&1 | grep -q "waiting: model at capacity (retry 2/5)"'
    X cancel cap2 >/dev/null 2>&1
  fi

  : >"$SIDEKICKS_LOG"; X review r1 >/dev/null 2>&1; X wait r1 >/dev/null 2>&1
  check "review without a target reviews uncommitted changes" logged --uncommitted
  : >"$SIDEKICKS_LOG"; X review r2 --uncommitted "look at retries" >/dev/null 2>&1; X wait r2 >/dev/null 2>&1
  check "review with instructions passes them" grep -q "look at retries" "$SIDEKICKS_LOG"
  check "review with instructions passes no target flag" fails logged --uncommitted
  check "review with instructions names the target" grep -q "uncommitted changes" "$SIDEKICKS_LOG"
  : >"$SIDEKICKS_LOG"; X review r3 --commit HEAD >/dev/null 2>&1; X wait r3 >/dev/null 2>&1
  check "review passes a commit target" logged --commit

  STUB_SLEEP=6 X run busy read first >/dev/null 2>&1
  check "a second run under a busy name is refused" fails X run busy read second
  out="$(X status busy 2>&1)"
  check "the busy run still shows running" has "$out" running
  check "and it finishes normally" X wait busy

  check "a missing @file fails" fails X challenge f1 @missing.txt
  check "a target without a value fails" fails X challenge f2 --commit
  check "an unknown commit fails (codex)" fails X challenge f3 --commit deadbeef
  check "an unknown commit fails (agy)" fails XA challenge f4 --commit deadbeef
  out="$(X status 2>&1)"
  check "rejected runs are not left running" fails eval 'printf %s "$out" | grep -E "^f[0-9] +running"'

  STUB_SLEEP=30 X run killed read task >/dev/null 2>&1
  local job; job="$(cat .sidekicks-runs/killed/pid)"
  local kids; kids="$(pgrep -P "$job")"
  # shellcheck disable=SC2086
  kill -9 "$job" $kids 2>/dev/null; sleep 1
  out="$(X status killed 2>&1)"
  check "a killed run shows dead" has "$out" dead
  check "waiting on a killed run fails" fails X wait killed
  check "its name can be used again" eval 'X run killed read again && X wait killed'

  STUB_SLEEP=30 X run stop read task >/dev/null 2>&1; sleep 1
  local sleeper; sleeper="$(pgrep -f "$T/bin/codex" | tr '\n' ' ')"
  out="$(X status stop 2>&1)"
  check "status shows the agent and the time" eval 'printf %s "$out" | grep -qE "running +\[codex, [0-9]+s\]"'
  check "status of one run shows the model" has "$out" "model=default"
  check "a running run cannot be cleaned" fails X clean stop
  check "clean --all keeps a running run" eval 'X clean --all && test -d .sidekicks-runs/stop && test ! -d .sidekicks-runs/a'
  check "cancel stops a running run" X cancel stop
  sleep 1
  check "the cancelled agent process is gone" eval 'test -n "$sleeper" && ! kill -0 $sleeper'
  out="$(X status stop 2>&1)"
  check "a cancelled run says so" has "$out" cancelled
  check "cancelling it again fails" fails X cancel stop
  check "clean removes a finished run" eval 'X clean stop && test ! -d .sidekicks-runs/stop'
  check "clean refuses a path" fails X clean ../x
  check "status of an unknown name fails" fails X status nosuch

  # hostile or foreign content in the run store
  # shellcheck disable=SC2016
  mkdir -p .sidekicks-runs/evil && echo codex >.sidekicks-runs/evil/agent && echo 'x[$(touch pwned)]' >.sidekicks-runs/evil/started && echo 'exit=0 out=x' >.sidekicks-runs/evil/done
  X status >/dev/null 2>&1
  check "a hostile start time is not evaluated" test ! -e pwned
  mkdir -p .sidekicks-runs/mine && echo keep >.sidekicks-runs/mine/file
  X clean --all >/dev/null 2>&1
  check "clean --all leaves a folder it did not make" test -f .sidekicks-runs/mine/file
  check "clean refuses a folder it did not make" fails X clean mine
  mkdir -p "$T/outside-$kind/victim" && echo 'exit=0' >"$T/outside-$kind/victim/done"
  mv .sidekicks-runs "$T/store-$kind" && ln -s "$T/outside-$kind" .sidekicks-runs
  check "clean refuses a linked run store" fails X clean --all
  check "and nothing behind the link is deleted" test -f "$T/outside-$kind/victim/done"
  rm .sidekicks-runs && mv "$T/store-$kind" .sidekicks-runs

  sleep 60 & local other=$!
  mkdir -p .sidekicks-runs/stale && echo codex >.sidekicks-runs/stale/agent && echo "$other" >.sidekicks-runs/stale/pid
  check "cancel refuses a process that is not the job" fails X cancel stale
  check "and leaves it running" kill -0 "$other"
  kill "$other"; wait "$other" 2>/dev/null

  X run old read task >/dev/null 2>&1; X wait old >/dev/null 2>&1
  STUB_SLEEP=30 STUB_QUIET=1 X run old read again >/dev/null 2>&1; sleep 1; X cancel old >/dev/null 2>&1
  check "a cancelled new run does not keep the older session" test ! -e .sidekicks-runs/old/session
  sleep 60 & other=$!
  mkdir -p .sidekicks-runs/reused && echo codex >.sidekicks-runs/reused/agent && echo "$other" >.sidekicks-runs/reused/pid
  echo "some other start" >.sidekicks-runs/reused/pidstart; echo 1 >.sidekicks-runs/reused/pidticks
  out="$(X status reused 2>&1)"
  check "a reused process id does not look like the run" has "$out" dead
  check "so its folder can be cleaned" X clean reused
  check "without touching that process" kill -0 "$other"
  kill "$other"; wait "$other" 2>/dev/null
  mkdir .sidekicks-runs/.lock-held
  check "a held name cannot be started" fails X run held read task
  rmdir .sidekicks-runs/.lock-held

  check "no name lock is left behind" eval '! ls -d .sidekicks-runs/.lock-* 2>/dev/null'

  check "agy run finishes" eval 'XA run g read task && X wait g && grep -q "agy report" .sidekicks-runs/g/out0.md'

  # a shell for agy, in its sandbox
  agy_run() { : >"$SIDEKICKS_LOG"; XA run "$1" "$2" task >/dev/null 2>&1; X wait "$1" >/dev/null 2>&1; }
  said() { grep -q -- "$1" "$SIDEKICKS_LOG"; }
  SIDEKICKS_AGY_SHELL=1 agy_run sh1 write
  check "an agy write run gets a sandboxed shell" eval 'logged --sandbox && said enableTerminalSandbox && said proceed-in-sandbox && said "mcp(\*)"'
  check "with no command or write ban" fails said 'command(\*)'
  SIDEKICKS_AGY_SHELL=1 agy_run sh2 read
  check "an agy read run gets none" eval 'fails logged --sandbox && said "command(\*)" && said "write_file(\*)"'
  SIDEKICKS_AGY_SHELL=1 agy_run m0 write
  check "an agy run without Lore keeps every MCP tool denied" eval 'said "\"mcp(\*)\"" && fails said "mcp(lore"'
  STUB_AGY_MCP="lore other" agy_run m1 read
  check "with Lore, its three read tools are allowed" eval 'said "mcp(lore/get_context)" && said "mcp(lore/search)" && said "mcp(lore/read)" && said "\"allow\""'
  check "its other tools and other servers stay denied" eval 'said "mcp(lore/create_note)" && said "mcp(lore/forget)" && said "mcp(other/\*)" && fails said "\"mcp(\*)\""'
  STUB_AGY_MCP="lore" SIDEKICKS_AGY_SHELL=1 agy_run m2 write
  check "also in a sandboxed write run" eval 'said enableTerminalSandbox && said "mcp(lore/search)" && said "mcp(lore/update_note)"'
  STUB_AGY_MCP="lore" SIDEKICKS_SANDBOX=off agy_run m3 write
  check "and in an unsandboxed write run" eval 'said always-proceed && said "mcp(lore/read)" && said "mcp(lore/update_note)"'
  SIDEKICKS_AGY_SHELL=0 agy_run sh3 write
  check "and it can be turned off" eval 'fails logged --sandbox && said "command(\*)"'
  mkdir -p "$T/home/tool/bin" "$T/home/tool/lib" "$T/home/tool/secrets"
  printf '#!/bin/sh\n' >"$T/home/tool/bin/node"; chmod +x "$T/home/tool/bin/node"
  HOME="$T/home" PATH="$T/home/tool/bin:$PATH" SIDEKICKS_AGY_SHELL=1 SIDEKICKS_AGY_READ=/opt/extra agy_run sh4 write
  check "the sandbox may read a toolchain in the home folder" eval 'said "read_file($T/home/tool/bin)" && said "read_file($T/home/tool/lib)"'
  check "but not what lies beside it" fails said "read_file($T/home/tool)"
  check "and what SIDEKICKS_AGY_READ names" said "read_file(/opt/extra)"
  : >"$SIDEKICKS_LOG"
  if [ "$kind" = sh ]; then SIDEKICKS_AGY_SHELL=1 X -a agy -w run sh5 write task >/dev/null 2>&1; else SIDEKICKS_AGY_SHELL=1 X run sh5 write task -Agent agy -Worktree >/dev/null 2>&1; fi
  X wait sh5 >/dev/null 2>&1
  check "and in a worktree run the repository" said "read_file(.*/proj-$kind/.git)"
  X clean --all >/dev/null 2>&1

  # the agy sign-in on a Linux server: uname is stubbed, which only sidekicks.sh asks
  if [ "$kind" = sh ] || [ "$(uname -s)" = Linux ]; then
    mkdir -p "$T/linux" "$T/signin/.gemini/antigravity-cli"
    printf '#!/bin/sh\necho Linux\n' >"$T/linux/uname"; chmod +x "$T/linux/uname"
    signin() { : >"$SIDEKICKS_LOG"; ( unset SSH_CONNECTION SSH_CLIENT SSH_TTY; HOME="$T/signin" PATH="$T/linux:$PATH" XA run "$1" read task && X wait "$1" ) >/dev/null 2>&1; }
    rm -f "$T/signin/.gemini/antigravity-cli/"*   # the other wrapper's turn left one
    signin s1
    check "without a token file agy's environment is left alone" grep -qx "ssh=" "$SIDEKICKS_LOG"
    echo token >"$T/signin/.gemini/antigravity-cli/antigravity-oauth-token-unified"
    signin s2
    check "with one, agy is told it is in an SSH session" grep -q "^ssh=127" "$SIDEKICKS_LOG"
  fi

  # without a sandbox
  local RO="This is a read-only task: do not create"
  told() { said "$RO" || grep -q -- "$RO" ".sidekicks-runs/$1"/prompt* 2>/dev/null; }   # sidekicks.ps1 sends prompts on stdin
  : >"$SIDEKICKS_LOG"; SIDEKICKS_SANDBOX=off X run u1 write task >/dev/null 2>&1; X wait u1 >/dev/null 2>&1
  check "SIDEKICKS_SANDBOX=off runs Codex with full access" eval 'logged danger-full-access && fails logged workspace-write && fails told u1'
  check "and the run says so" eval 'grep -q "sandbox=off" .sidekicks-runs/u1/model0'
  : >"$SIDEKICKS_LOG"; SIDEKICKS_SANDBOX=off X resume u1 read more >/dev/null 2>&1; X wait u1 >/dev/null 2>&1
  check "a read resume gets full access and is told not to write" eval 'said "sandbox_mode=.*danger-full-access" && told u1'
  : >"$SIDEKICKS_LOG"; SIDEKICKS_SANDBOX=off X audit u2 focus >/dev/null 2>&1; X wait u2 >/dev/null 2>&1
  check "so does an audit" eval 'logged danger-full-access && fails logged read-only && told u2'
  : >"$SIDEKICKS_LOG"; SIDEKICKS_SANDBOX=off X review u3 >/dev/null 2>&1; X wait u3 >/dev/null 2>&1
  check "and a review" said "sandbox_mode=.*danger-full-access"
  SIDEKICKS_SANDBOX=off agy_run u4 write
  check "an agy write run gets an unsandboxed shell" eval 'fails logged --sandbox && said always-proceed && fails said "command(\*)"'
  SIDEKICKS_SANDBOX=off agy_run u5 read
  check "an agy read run still gets no shell and no writes" eval 'said "command(\*)" && said "write_file(\*)" && said "read_file(\*)"'
  SIDEKICKS_SANDBOX=off SIDEKICKS_AGY_SHELL=0 agy_run u6 write
  check "SIDEKICKS_AGY_SHELL=0 still turns the shell off" eval 'said "command(\*)" && fails said always-proceed'
  out="$(SIDEKICKS_SANDBOX=off STUB_AGY_OLD=old SIDEKICKS_AGY_SHELL=1 X doctor 2>&1)"
  check "doctor says the sandbox is off and does not ask agy for one" eval 'has "$out" "info sandbox" && fails has "$out" "missing agy-flags"'
  check "an unknown SIDEKICKS_SANDBOX value is refused" eval '! SIDEKICKS_SANDBOX=of X run u7 read task'
  X clean --all >/dev/null 2>&1

  # doctor
  out="$(SIDEKICKS_AGY_SHELL=1 X doctor 2>&1)"
  check "doctor passes when all is there" eval 'SIDEKICKS_AGY_SHELL=1 X doctor && has "$out" "ok codex-login" && has "$out" "ok agy"'
  out="$(STUB_LOGIN=1 X doctor 2>&1)"
  check "doctor names a missing sign-in" has "$out" "missing codex-login"
  check "and fails" eval '! STUB_LOGIN=1 X doctor'
  out="$(STUB_AGY_OLD=old SIDEKICKS_AGY_SHELL=1 X doctor 2>&1)"
  check "doctor names an agy without a sandbox" has "$out" "missing agy-flags"

  # worktree runs
  : >"$SIDEKICKS_LOG"; STUB_WRITE=new.txt XW run w1 write task >/dev/null 2>&1; X wait w1 >/dev/null 2>&1
  check "a worktree run works in its worktree" eval 'test -f .sidekicks-runs/w1/wt/new.txt && test ! -e new.txt'
  check "the agent is started there" grep -q "cwd=.*/.sidekicks-runs/w1/wt" "$SIDEKICKS_LOG"
  check "a worktree run with changes keeps its worktree" eval 'grep -q "worktree=.*w1/wt" .sidekicks-runs/w1/done'
  out="$(X status w1 2>&1)"
  check "status shows the worktree" has "$out" "not landed"
  out="$(X diff w1 2>&1)"
  check "diff lists the changed file" has "$out" new.txt
  check "a new run cannot replace a worktree that was not landed" fails X run w1 write other
  : >"$SIDEKICKS_LOG"; STUB_WRITE=more.txt X resume w1 write more >/dev/null 2>&1; X wait w1 >/dev/null 2>&1
  check "resume goes on in the worktree" eval 'test -f .sidekicks-runs/w1/wt/more.txt && test -f .sidekicks-runs/w1/wt/new.txt'
  check "land applies the changes to the project" eval 'X land w1 && test -f new.txt && test -f more.txt'
  check "and removes the worktree" eval 'test ! -e .sidekicks-runs/w1/wt && test "$(worktrees)" = 1'
  check "landing again fails" fails X land w1
  XW run w2 write task >/dev/null 2>&1; X wait w2 >/dev/null 2>&1
  check "a worktree run without changes removes its worktree" eval 'test ! -e .sidekicks-runs/w2/wt && grep -q "worktree=removed" .sidekicks-runs/w2/done && test "$(worktrees)" = 1'
  STUB_WRITE=gone.txt XW run w3 write task >/dev/null 2>&1; X wait w3 >/dev/null 2>&1
  check "clean removes a worktree that was not landed" eval 'X clean w3 && test ! -e .sidekicks-runs/w3 && test "$(worktrees)" = 1'
  STUB_WRITE=clash.txt XW run w4 write task >/dev/null 2>&1; X wait w4 >/dev/null 2>&1
  echo mine >clash.txt
  check "land refuses changes that do not apply" fails X land w4
  check "and changes nothing" eval 'test "$(cat clash.txt)" = mine && test -f .sidekicks-runs/w4/wt/clash.txt'
  rm clash.txt; X clean w4 >/dev/null 2>&1
  printf '1\n2\n3\n4\n5\n6\n7\n8\n' >lines.txt; git add lines.txt; git -c user.name=t -c user.email=t@t commit -qm lines
  STUB_WRITE=x XW run w6 write task >/dev/null 2>&1; X wait w6 >/dev/null 2>&1
  sed 's/^6$/six/' lines.txt >.sidekicks-runs/w6/wt/l && mv .sidekicks-runs/w6/wt/l .sidekicks-runs/w6/wt/lines.txt
  sed 's/^4$/four/' lines.txt >l && mv l lines.txt
  check "land merges changes near the project's own" eval 'X land w6 && grep -qx four lines.txt && grep -qx six lines.txt'
  check "and leaves the project's index alone" eval 'test -z "$(git diff --cached --name-only)"'
  STUB_WRITE=x XW run w7 write task >/dev/null 2>&1; X wait w7 >/dev/null 2>&1
  sed 's/^2$/two-agent/' lines.txt >.sidekicks-runs/w7/wt/l && mv .sidekicks-runs/w7/wt/l .sidekicks-runs/w7/wt/lines.txt
  sed 's/^2$/two-mine/' lines.txt >l && mv l lines.txt
  out="$(X land w7 2>&1)"
  check "a real conflict is refused and named" has "$out" lines.txt
  check "and changes nothing" eval 'grep -qx two-mine lines.txt && test -d .sidekicks-runs/w7/wt'
  X clean w7 >/dev/null 2>&1; git checkout -q -- lines.txt; rm -f x
  if [ "$kind" = sh ]; then X -a agy -w run gw write task >/dev/null 2>&1; else X run gw write task -Agent agy -Worktree >/dev/null 2>&1; fi
  X wait gw >/dev/null 2>&1
  check "an agy worktree run is started there" grep -q "cwd=.*/.sidekicks-runs/gw/wt" "$SIDEKICKS_LOG"
  check "-w is refused for read runs" fails XW run w5 read task
  out="$(X tail w2 2>&1)"
  check "tail shows the latest events" has "$out" thread_id
  check "and how long ago the run wrote" has "$out" "ago"
  check "every worktree is gone after clean --all" eval 'X clean --all >/dev/null && test "$(worktrees)" = 1'

  # worktrees whose commits reached the project without land
  commit_in() { git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@t commit -qm agent; }
  STUB_WRITE=m1.txt XW run m1 write task >/dev/null 2>&1; X wait m1 >/dev/null 2>&1
  commit_in .sidekicks-runs/m1/wt
  X sweep >/dev/null 2>&1
  check "sweep keeps a worktree whose commit is not in the project" test -d .sidekicks-runs/m1/wt
  git merge -q "$(git -C .sidekicks-runs/m1/wt rev-parse HEAD)"
  echo extra >.sidekicks-runs/m1/wt/extra.txt; X sweep >/dev/null 2>&1
  check "and one with changes of its own" test -d .sidekicks-runs/m1/wt
  rm .sidekicks-runs/m1/wt/extra.txt; out="$(X sweep 2>&1)"
  check "sweep removes a merged, clean worktree" eval 'test ! -e .sidekicks-runs/m1/wt && test "$(worktrees)" = 1'
  check "and says which" has "$out" "removed worktree: m1"
  STUB_WRITE=m2.txt XW run m2 write task >/dev/null 2>&1; X wait m2 >/dev/null 2>&1
  commit_in .sidekicks-runs/m2/wt; git merge -q "$(git -C .sidekicks-runs/m2/wt rev-parse HEAD)"
  X status >/dev/null 2>&1
  check "status sweeps too" test ! -e .sidekicks-runs/m2/wt
  STUB_WRITE=m3.txt XW run m3 write task >/dev/null 2>&1; X wait m3 >/dev/null 2>&1
  commit_in .sidekicks-runs/m3/wt; git merge -q "$(git -C .sidekicks-runs/m3/wt rev-parse HEAD)"
  out="$(X land m3 2>&1)"
  check "land of an already merged run removes the worktree" eval 'has "$out" "already in" && test ! -e .sidekicks-runs/m3/wt'
  X clean --all >/dev/null 2>&1

  : >"$SIDEKICKS_LOG"; SIDEKICKS_SKIP_GIT_CHECK=1 X run s read task >/dev/null 2>&1; X wait s >/dev/null 2>&1
  check "SIDEKICKS_SKIP_GIT_CHECK passes the flag" logged --skip-git-repo-check
  : >"$SIDEKICKS_LOG"; X run s2 read task >/dev/null 2>&1; X wait s2 >/dev/null 2>&1
  check "without it the flag is absent" fails logged --skip-git-repo-check
}

echo "sidekicks.sh"; suite sh
if [ -n "$PWSH" ]; then echo "sidekicks.ps1"; suite ps; else echo "sidekicks.ps1 skipped: pwsh not found"; fi
if [ "$FAIL" = 0 ]; then rm -rf "${T:?}"; else echo "work folder kept: $T"; fi
exit $FAIL
