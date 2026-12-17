# sidekicks: background wrapper around the Codex CLI and the Antigravity CLI (Windows; PowerShell 7 or Windows PowerShell 5.1). Outputs stay in <project>\.sidekicks-runs\<name>\.
#   sidekicks.ps1 run       <name> write|read "<task>"   new session in the background; .sidekicks-runs\<name>\done appears when finished
#       -Worktree (write runs): work in a git worktree of its own, .sidekicks-runs\<name>\wt, removed again by land or clean
#   sidekicks.ps1 resume    <name> write|read "<task>"   continue the same session with the same agent (context is kept)
#   sidekicks.ps1 audit     <name> "<focus>"             read-only audit, structured findings (findings.schema.json)
#   sidekicks.ps1 challenge <name> [--uncommitted|--commit SHA|--base BRANCH] ["<focus>"]   review that tries to refute a change
#   sidekicks.ps1 review    <name> [--uncommitted|--commit SHA|--base BRANCH] ["<instructions>"]
#   sidekicks.ps1 wait      <name>                       block until the run finishes (start it as a background task to get notified)
#   sidekicks.ps1 diff      <name>                       what a worktree run changed: a summary, and the patch in .sidekicks-runs\<name>\land.patch
#   sidekicks.ps1 land      <name>                       apply a worktree run's changes to the project (uncommitted) and remove its worktree
#   sidekicks.ps1 tail      <name> [lines]               the latest events of a run, and how long ago it last wrote
#   sidekicks.ps1 doctor                                 what is installed, and what is missing for the agents
#   sidekicks.ps1 limits                                 how much of each agent's 5-hour and weekly limit is used (HIGH past 90%); pick the agent with room
#   sidekicks.ps1 sweep                                  remove worktrees left behind although their commits are in the project (run and status do it too)
#   sidekicks.ps1 status [<name>]                        running / finished / dead runs, with agent and time; details for one name
#   sidekicks.ps1 cancel    <name>                       stop a running job and the processes it started
#   sidekicks.ps1 clean     <name>|--all                 delete the folder of a run that is not running (--all: every such run)
#   agy write runs get a shell in agy's sandbox on macOS; SIDEKICKS_AGY_SHELL=0|1 turns it off or on,
#     SIDEKICKS_AGY_READ=/dir[:/dir] lets sandboxed commands read more of your home folder.
#   SIDEKICKS_SANDBOX=off runs the agents without a sandbox, with your full access: for servers and containers where the
#     sandbox cannot start or hides the project's files. Read runs are then read-only by instruction alone (codex).
#   SIDEKICKS_SKIP_GIT_CHECK=1 lets Codex work in a folder that is not a git repository.
#   Optional on any command: -Agent codex|agy (default: SIDEKICKS_AGENT, else codex), -Model <model> -Effort <level>
#     model/effort defaults: SIDEKICKS_MODEL / SIDEKICKS_EFFORT (codex), SIDEKICKS_AGY_MODEL / SIDEKICKS_AGY_EFFORT (agy), else the CLI's own
#   A task or focus given as @path is read from that file.
param(
  [Parameter(Position = 0)][string]$Cmd,
  [Parameter(Position = 1)][string]$Name,
  [string]$Agent,
  [string]$Model,
  [string]$Effort,
  [switch]$Worktree,
  [Parameter(Position = 2, ValueFromRemainingArguments = $true)][string[]]$Rest
)
$ErrorActionPreference = 'Stop'
$Root = $env:SIDEKICKS_ROOT
if (-not $Root) { try { $Root = (& git rev-parse --show-toplevel 2>$null) } catch { $Root = $null } }
if (-not $Root) { $Root = (Get-Location).Path }
$Root = (Resolve-Path $Root).Path
$Runs = Join-Path $Root '.sidekicks-runs'
$script:Work = $Root   # where the agent works: the project, or the run's own worktree
$Worker = Join-Path $PSScriptRoot 'sidekicks-worker.ps1'
$Schema = Join-Path $PSScriptRoot 'findings.schema.json'
$Utf8 = New-Object System.Text.UTF8Encoding $false
# Start the worker with the same PowerShell that runs this script (pwsh.exe or powershell.exe).
$Shell = (Get-Process -Id $PID).Path
$Hidden = @{}; if ($env:OS -eq 'Windows_NT') { $Hidden = @{ WindowStyle = 'Hidden' } }
# A resumed session stays with the agent that created it.
if ($Cmd -eq 'resume' -and $Name -and (Test-Path (Join-Path $Runs $Name))) {
  $agentFile = Join-Path (Join-Path $Runs $Name) 'agent'
  $prev = if (Test-Path $agentFile) { [System.IO.File]::ReadAllText($agentFile).Trim() } else { 'codex' }
  if ($Agent -and $Agent -ne $prev) { throw "run '$Name' belongs to $prev; it cannot be resumed with $Agent" }
  $Agent = $prev
}
if (-not $Agent) { $Agent = if ($env:SIDEKICKS_AGENT) { $env:SIDEKICKS_AGENT } else { 'codex' } }
if ($Agent -cnotin @('codex', 'agy')) { throw "unknown agent '$Agent' (codex or agy)" }
if (-not $Model) { $Model = if ($Agent -eq 'agy') { $env:SIDEKICKS_AGY_MODEL } else { $env:SIDEKICKS_MODEL } }
if (-not $Effort) { $Effort = if ($Agent -eq 'agy') { $env:SIDEKICKS_AGY_EFFORT } else { $env:SIDEKICKS_EFFORT } }
if ($Cmd -in @('run', 'resume', 'audit', 'challenge', 'review') -and -not (Get-Command $Agent -ErrorAction SilentlyContinue)) { throw "'$Agent' not found on PATH" }
$ModelArgs = @()
if ($Model) { $ModelArgs += @('-m', $Model) }
# -c values carry no embedded quotes: Windows PowerShell 5.1 drops them when calling a native command, and Codex reads a bare value as a string.
if ($Effort) { $ModelArgs += @('-c', "model_reasoning_effort=$Effort") }
$Label = "agent=$Agent model=$(if ($Model) { $Model } else { 'default' }) effort=$(if ($Effort) { $Effort } else { 'default' })"
$Unsafe = $false
if ($env:SIDEKICKS_SANDBOX) {
  if ($env:SIDEKICKS_SANDBOX -in @('off', '0')) { $Unsafe = $true; $Label = "$Label sandbox=off" }
  elseif ($env:SIDEKICKS_SANDBOX -notin @('on', '1')) { throw "SIDEKICKS_SANDBOX must be on or off, not '$($env:SIDEKICKS_SANDBOX)'" }
}

function Sandbox([string]$m) {
  if ($m -notin @('write', 'read')) { throw "expected write|read, got '$m'" }
  if ($Unsafe) { return 'danger-full-access' }
  if ($m -eq 'write') { return 'workspace-write' }
  return 'read-only'
}

# Without a sandbox nothing stops Codex from writing in a read run, so it is told not to.
function Guard([string]$Mode, [string]$Prompt) {
  if ($Unsafe -and $Mode -eq 'read') { return "This is a read-only task: do not create, change or delete any file.`n`n$Prompt" }
  return $Prompt
}

# Literal text, or the contents of a file when given as @path.
function Text([string]$s) {
  if ($s -and $s.StartsWith('@')) { return [System.IO.File]::ReadAllText((Resolve-Path $s.Substring(1)).Path) }
  return $s
}

function Test-Alive([string]$d) {
  $pidFile = Join-Path $d 'pid'
  if (-not (Test-Path $pidFile)) { return $false }
  try { $jobId = [System.IO.File]::ReadAllText($pidFile).Trim() } catch { return $true }
  if (-not $jobId) { return $true }
  $p = Get-Process -Id $jobId -ErrorAction SilentlyContinue
  if (-not $p) { return $false }
  # The worker records its start time: a later process with the same id is not the job.
  $ticks = Join-Path $d 'pidticks'
  # On Linux .NET derives the start time from the uptime at each call, so two readings differ slightly: within a second is the same process.
  if (Test-Path $ticks) { try { return [math]::Abs([long][System.IO.File]::ReadAllText($ticks).Trim() - $p.StartTime.ToUniversalTime().Ticks) -le 10000000 } catch { return $true } }
  return $true
}

function Test-Busy([string]$d) { return (-not (Test-Path (Join-Path $d 'done'))) -and (Test-Alive $d) }

function Test-Name([string]$n) {
  if (-not $n -or $n.StartsWith('.') -or $n -notmatch '^[A-Za-z0-9._-]+$') { throw "invalid run name '$n' (letters, digits, . _ - only)" }
}

function Find-Run([string]$n) {
  Test-Name $n
  $d = Join-Path $Runs $n
  if (-not (Test-Path $d)) { throw "no run named '$n'" }
  return $d
}

function Read-Line([string]$p) { if (Test-Path $p) { return [System.IO.File]::ReadAllText($p).Trim() } else { return '' } }

function Format-Span([long]$s) {
  if ($s -ge 3600) { return '{0}h{1:00}m' -f [math]::Floor($s / 3600), [math]::Floor(($s % 3600) / 60) }
  if ($s -ge 60) { return '{0}m{1:00}s' -f [math]::Floor($s / 60), ($s % 60) }
  return "${s}s"
}

# Agent, and how long the last run has taken or took.
function Get-About([string]$d) {
  $a = Read-Line (Join-Path $d 'agent'); if (-not $a) { $a = 'codex' }
  $started = Read-Line (Join-Path $d 'started')
  $done = Join-Path $d 'done'
  $end = $null
  if (Test-Path $done) { $end = ([DateTimeOffset](Get-Item $done).LastWriteTimeUtc).ToUnixTimeSeconds() }
  elseif (Test-Alive $d) { $end = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
  $wt = if (Test-Path (Join-Path $d 'wt')) { ', worktree' } else { '' }
  if ($started -match '^[0-9]{1,12}$' -and $null -ne $end) { return "$a, $(Format-Span ([math]::Max(0, $end - [long]$started)))$wt" }
  return "$a$wt"
}

# Model, session, and the end of the error log when the run did not succeed.
function Get-Details([string]$d) {
  # model<n> is written at the start of a run; its event file only appears when the job ends.
  $n = @(Get-ChildItem -Path $d -Filter 'model*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^model\d+$' }).Count - 1
  $model = Join-Path $d "model$n"; $err = Join-Path $d "err$n.log"
  $reviewErr = Join-Path $d 'review.err'
  if ((Test-Path $reviewErr) -and (-not (Test-Path $err) -or (Get-Item $reviewErr).LastWriteTimeUtc -gt (Get-Item $err).LastWriteTimeUtc)) {
    $model = Join-Path $d 'model-review'; $err = $reviewErr
  }
  if (Test-Path $model) { "  $(Read-Line $model)" }
  $sid = Read-Line (Join-Path $d 'session'); if ($sid) { "  session=$sid" }
  if (Test-Path (Join-Path $d 'wt')) { "  worktree=$(Join-Path $d 'wt') (not landed: see diff, land or clean)" }
  if (-not (Test-Busy $d) -and (Read-Line (Join-Path $d 'done')) -notlike 'exit=0 *' -and (Test-Path $err) -and (Get-Item $err).Length) {
    "  last lines of ${err}:"; Get-Content $err -Tail 5 | ForEach-Object { "    $_" }
  }
}

function Stop-Run([string]$d) {
  $n = Split-Path $d -Leaf
  Use-Lock $n
  if (-not (Test-Busy $d)) { throw "run '$n' is not running" }
  $jobId = [int](Read-Line (Join-Path $d 'pid'))
  # A process id can be reused after a crash or reboot: only the worker of this run is stopped.
  $line = if ($env:OS -eq 'Windows_NT') { (Get-CimInstance Win32_Process -Filter "ProcessId=$jobId").CommandLine } else { (& ps -o command= -p $jobId) -join ' ' }
  if ($line -notlike '*sidekicks-worker.ps1*' -or $line -notmatch ([regex]::Escape($d) + '("|\s|$)')) { throw "process $jobId is not the job of run '$n'; nothing was stopped" }
  if ($env:OS -eq 'Windows_NT') { & taskkill /T /F /PID $jobId | Out-Null; $failed = $LASTEXITCODE -ne 0 }
  else { $job = [System.Diagnostics.Process]::GetProcessById($jobId); $job.Kill($true); $failed = -not $job.WaitForExit(5000) }
  if ($failed -and -not (Test-Path (Join-Path $d 'done'))) { throw "run '$n' could not be stopped completely; check process $jobId" }
  $done = Join-Path $d 'done'
  if (Test-Path $done) { Unlock-Name; return "run '$n' finished before it could be cancelled: $(Read-Line $done)" }
  [System.IO.File]::WriteAllText($done, "exit=130 error=cancelled`n", $Utf8)
  Unlock-Name
  return "cancelled: $n"
}

# A worktree run works in <dir>\wt, made from the commit in <dir>\base. It is removed when its changes are landed or
# the run is cleaned, and at the end of a job that changed nothing (the worker does that), so no copies of the project pile up.
function New-Worktree([string]$d) {
  $wt = Join-Path $d 'wt'
  if (-not (Test-Path $wt)) {
    & git -C $Root rev-parse -q --verify HEAD 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'a worktree needs a commit to start from' }
    & git -C $Root worktree add -q --detach $wt HEAD 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "could not create a worktree in $wt" }
    [System.IO.File]::WriteAllText((Join-Path $d 'base'), (Git-Text @('-C', $Root, 'rev-parse', 'HEAD')), $Utf8)
  }
  $script:Work = $wt
}

function Remove-Worktree([string]$d) {
  $wt = Join-Path $d 'wt'
  if (-not (Test-Path $wt)) { return }
  & git -C $Root worktree remove --force $wt 2>&1 | Out-Null
  if (Test-Path $wt) { Remove-Item -LiteralPath $wt -Recurse -Force -ErrorAction SilentlyContinue }
  & git -C $Root worktree prune 2>&1 | Out-Null
}

# A worktree whose work reached the project by git itself (a commit merged or fast-forwarded, not land) holds
# nothing of its own: it is clean and its HEAD is part of the project's HEAD.
function Test-Landed([string]$d) {
  $wt = Join-Path $d 'wt'
  if (-not (Test-Path (Join-Path $wt '.git')) -or -not (Test-Path (Join-Path $d 'done'))) { return $false }
  # git writes to stderr on a broken worktree; that only means "keep it".
  $ErrorActionPreference = 'Continue'
  $changed = @(& git -C $wt status --porcelain --untracked-files=normal --ignore-submodules=none 2>$null)
  if ($LASTEXITCODE -ne 0 -or $changed.Count) { return $false }
  $head = & git -C $wt rev-parse -q --verify HEAD 2>$null
  if ($LASTEXITCODE -ne 0) { return $false }
  & git -C $Root merge-base --is-ancestor $head HEAD 2>$null
  return ($LASTEXITCODE -eq 0)
}

# Removes every such worktree; base stays, so resume can make a new one.
function Clear-Landed {
  if (-not (Test-Path $Runs) -or (Test-Link $Runs)) { return }
  foreach ($run in @(Get-ChildItem -Path $Runs -Directory -ErrorAction SilentlyContinue | Where-Object { -not $_.Name.StartsWith('.') })) {
    $d = $run.FullName
    if (-not (Test-Path (Join-Path $d 'wt')) -or -not (Test-Ours $d) -or -not (Test-Landed $d)) { continue }
    if (-not (Lock-Name $run.Name)) { continue }
    # Looked at again under the lock: a resume may have started in between.
    try { if (-not (Test-Busy $d) -and (Test-Landed $d)) { Remove-Worktree $d; "removed worktree: $($run.Name) (its commits are already in the project)" } }
    finally { Unlock-Name }
  }
}

# Everything the worktree changed since its base, new files included, in land.patch.
function Write-Patch([string]$d) {
  $wt = Join-Path $d 'wt'; $patch = Join-Path $d 'land.patch'
  & git -C $wt add -A 2>&1 | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "could not read the changes in $wt" }
  & git -C $wt diff --cached --binary --output=$patch (Read-Line (Join-Path $d 'base'))
  if ($LASTEXITCODE -ne 0) { throw "could not read the changes in $wt" }
  return $patch
}

# When the patch does not apply as is: a three-way merge with the project's current files (uncommitted and new ones
# included) against the worktree's base. Writes merge.patch; returns 0, 1 on a conflict (paths in <dir>\conflicts), 2 if git cannot merge.
function Merge-Worktree([string]$d) {
  $wt = Join-Path $d 'wt'
  $id = @('-c', 'user.name=sidekicks', '-c', 'user.email=sidekicks@localhost')
  $tmp = Join-Path ([System.IO.Path]::GetTempPath()) "sidekicks-land-$([guid]::NewGuid())"
  New-Item -ItemType Directory -Path $tmp | Out-Null
  $saved = $env:GIT_INDEX_FILE
  # Temporary indexes: neither the project's index nor the worktree's is touched.
  try {
    $env:GIT_INDEX_FILE = Join-Path $tmp 'ours'
    & git -C $Root add -A 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { return 2 }
    $ours = & git -C $Root write-tree; if ($LASTEXITCODE -ne 0) { return 2 }
    $env:GIT_INDEX_FILE = Join-Path $tmp 'theirs'
    & git -C $wt add -A 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { return 2 }
    $theirs = & git -C $wt write-tree; if ($LASTEXITCODE -ne 0) { return 2 }
  }
  finally {
    if ($null -eq $saved) { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue } else { $env:GIT_INDEX_FILE = $saved }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
  $oc = & git -C $Root @id commit-tree $ours -m project; if ($LASTEXITCODE -ne 0) { return 2 }
  $tc = & git -C $Root @id commit-tree $theirs -m (Split-Path $d -Leaf); if ($LASTEXITCODE -ne 0) { return 2 }
  $out = @(& git -C $Root merge-tree --write-tree --name-only "--merge-base=$(Read-Line (Join-Path $d 'base'))" $oc $tc)
  $rc = $LASTEXITCODE
  if ($rc -gt 1) { return 2 }
  if ($rc -eq 1) {
    # After the tree id come the conflicting paths, then a blank line and the messages.
    $paths = @(); foreach ($line in ($out | Select-Object -Skip 1)) { if (-not $line) { break }; $paths += $line }
    [System.IO.File]::WriteAllText((Join-Path $d 'conflicts'), (($paths | Sort-Object -Unique) -join "`n"), $Utf8)
    return 1
  }
  & git -C $Root diff --binary "--output=$(Join-Path $d 'merge.patch')" $ours $out[0]
  if ($LASTEXITCODE -ne 0) { return 2 }
  return 0
}

function Remove-Run([string]$d) {
  Remove-Worktree $d
  Remove-Item -LiteralPath $d -Recurse -Force
  "removed: $(Split-Path $d -Leaf)"
}

# The run directory claimed but with no job yet; a failure there must not leave it looking busy.
$script:Pending = $null

# Returns only once the job has recorded its own pid.
function Wait-Launched([string]$d) {
  for ($i = 0; $i -lt 200; $i++) {
    if (Test-Path (Join-Path $d 'done')) { break }
    try { if ([System.IO.File]::ReadAllText((Join-Path $d 'pid')).Trim() -ne "$PID") { break } } catch { }
    Start-Sleep -Milliseconds 50
  }
  $script:Pending = $null
}

# One lock per name, outside the run directory: claiming, cancelling and deleting a run never overlap.
$script:Lock = $null
function Lock-Name([string]$n) {
  $l = Join-Path $Runs ".lock-$n"
  try { New-Item -ItemType Directory -Path $l -ErrorAction Stop | Out-Null } catch { return $false }
  $script:Lock = $l
  return $true
}
function Unlock-Name { if ($script:Lock) { Remove-Item -LiteralPath $script:Lock -Force -ErrorAction SilentlyContinue; $script:Lock = $null } }
function Use-Lock([string]$n) { if (-not (Lock-Name $n)) { throw "run '$n' is being started, cancelled or cleaned by another call (if none is running, remove $(Join-Path $Runs ".lock-$n"))" } }

function Test-Link([string]$p) { $i = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; return [bool]($i -and ($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) }

# Made by this wrapper, and not a link to somewhere else.
function Test-Ours([string]$d) { return (-not (Test-Link $d)) -and ((Test-Path (Join-Path $d 'agent')) -or (Test-Path (Join-Path $d 'done'))) }

# Validates the run name, claims its directory, returns the path. Call it only once the inputs are known to be good.
function RunDir([string]$n) {
  Test-Name $n
  $d = Join-Path $Runs $n
  New-Item -ItemType Directory -Force -Path $d | Out-Null
  $ignore = Join-Path $Runs '.gitignore'   # keeps run output out of git
  if (-not (Test-Path $ignore)) { [System.IO.File]::WriteAllText($ignore, "*`n", $Utf8) }
  Use-Lock $n
  if (Test-Busy $d) { throw "run '$n' is still running; wait for it or use another name" }
  Remove-Item (Join-Path $d 'done'), (Join-Path $d 'pid'), (Join-Path $d 'pidticks') -ErrorAction SilentlyContinue
  if ($Cmd -eq 'resume') {   # read under the lock: a clean or another run may have come in between
    $kind = Read-Line (Join-Path $d 'agent'); if (-not $kind) { $kind = 'codex' }
    $script:Sid = Read-Line (Join-Path $d 'session')
    if (-not $script:Sid -or $kind -ne $Agent) { throw "run '$n' changed while it was being resumed; see: sidekicks.ps1 status $n" }
  }
  else { Remove-Item (Join-Path $d 'session') -ErrorAction SilentlyContinue }   # a new session: the old one must not be resumed in its place
  [System.IO.File]::WriteAllText((Join-Path $d 'pid'), "$PID", $Utf8)
  $script:Pending = $d
  [System.IO.File]::WriteAllText((Join-Path $d 'started'), "$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())", $Utf8)
  Unlock-Name
  return $d
}

function Start-CodexJob([string]$Dir, [string[]]$CodexArgs, [string]$Prompt) {
  $n = @(Get-ChildItem -Path $Dir -Filter 'events*.jsonl' -ErrorAction SilentlyContinue).Count
  # Task and arguments go through files: no quoting or non-ASCII problems.
  [System.IO.File]::WriteAllText((Join-Path $Dir "prompt$n.txt"), $Prompt, $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir 'agent'), 'codex', $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir "args$n.json"), (ConvertTo-Json -InputObject @($CodexArgs)), $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir "model$n"), $Label, $Utf8)
  # Separate hidden process: the job survives the calling shell.
  Start-Process -FilePath $Shell @Hidden -WorkingDirectory $Root -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Worker`"", '-Dir', "`"$Dir`"", '-N', $n, '-Root', "`"$Root`"", '-Work', "`"$($script:Work)`""
  ) | Out-Null
  Wait-Launched $Dir
  Write-Output "started: $Dir ($Label, output $(Join-Path $Dir "out$n.md"))"
}

# agy can run commands in its own terminal sandbox: writes only in the workspace and temp folders, no network,
# .git read-only. Only tried on macOS, so only there by default.
function Test-AgyShell {
  if ($env:SIDEKICKS_AGY_SHELL -eq '1') { return $true }
  if ($env:SIDEKICKS_AGY_SHELL -eq '0') { return $false }
  return [bool]$IsMacOS
}

# The sandbox hides the home folder. Returns what is granted for reading: the toolchains installed there (their
# program and library folders only, as what lies beside them can hold tokens), a worktree's repository and
# SIDEKICKS_AGY_READ.
function Get-AgyReads {
  $reads = @()
  $userHome = [Environment]::GetEnvironmentVariable('HOME')
  if (-not $userHome) { $userHome = $env:USERPROFILE }
  foreach ($c in @('node', 'npm', 'python3', 'pnpm', 'yarn', 'bun', 'deno', 'go', 'cargo', 'rustc', 'java', 'mvn', 'gradle', 'dotnet', 'ruby', 'flutter', 'dart')) {
    $found = @(Get-Command $c -CommandType Application -ErrorAction SilentlyContinue)
    if (-not $found.Count) { continue }
    $paths = @($found[0].Source)
    if (Get-Command realpath -CommandType Application -ErrorAction SilentlyContinue) { $paths += @(& realpath $found[0].Source 2>$null) }
    foreach ($q in $paths) {
      if (-not $userHome -or -not $q -or -not $q.StartsWith($userHome + [System.IO.Path]::DirectorySeparatorChar)) { continue }
      $bin = Split-Path $q -Parent
      if ($bin -eq $userHome) { continue }
      $reads += $bin
      if ((Split-Path $bin -Leaf) -ne 'bin') { continue }
      $top = Split-Path $bin -Parent
      if ($top -eq $userHome) { continue }
      foreach ($s in @('lib', 'libexec', 'include')) { $p = Join-Path $top $s; if (Test-Path $p -PathType Container) { $reads += $p } }
    }
  }
  if ($script:Work -ne $Root) {
    $common = (& git -C $script:Work rev-parse --git-common-dir 2>$null)
    if ($common) {
      if (-not [System.IO.Path]::IsPathRooted($common)) { $common = Join-Path $script:Work $common }
      $reads += (Resolve-Path $common).Path
    }
  }
  if ($env:SIDEKICKS_AGY_READ) { $reads += $env:SIDEKICKS_AGY_READ.Split([System.IO.Path]::PathSeparator) }
  return @($reads | Where-Object { $_ } | Sort-Object -Unique)
}

# On Linux agy reads its sign-in from a token file only in an SSH session, and asks to sign in again where the SSH
# variables are missing (as in a Claude Code session on a server). With such a file there, it is told it is in one.
function Set-AgySignin {
  if (-not $IsLinux -or $env:SSH_CONNECTION -or $env:SSH_CLIENT -or $env:SSH_TTY -or -not $env:HOME) { return }
  $files = Get-ChildItem -Path (Join-Path $env:HOME '.gemini/antigravity-cli') -Filter 'antigravity-oauth-token*' -ErrorAction SilentlyContinue
  if (@($files | Where-Object { $_.Length -gt 0 }).Count) { $env:SSH_CONNECTION = '127.0.0.1 0 127.0.0.1 22' }
}

# MCP tools are denied. With a Lore server configured, its three read tools are the one exception: a deny rule beats an allow rule in agy
# and only "mcp(*)" or "mcp(<server>/*)" can be a wildcard, so every other server and every other Lore tool is denied by name instead.
function Get-AgyMcp {
  $deny = @('mcp(*)'); $allow = @()
  $servers = @(& agy mcp list 2>$null | Select-Object -Skip 1 | ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ })
  if ($servers -contains 'lore') {
    $deny = @('mcp(lore/create_note)', 'mcp(lore/update_note)', 'mcp(lore/forget)', 'mcp(lore/list_projects)', 'mcp(lore/list_recent)') + @($servers | Where-Object { $_ -ne 'lore' } | ForEach-Object { "mcp($_/*)" })
    $allow = @('mcp(lore/get_context)', 'mcp(lore/search)', 'mcp(lore/read)')
  }
  return @{ Deny = $deny; Allow = $allow }
}

function Start-AgyJob([string]$Dir, [string]$Mode, [string]$SchemaPath, [string]$Prompt, [string]$Sid) {
  Set-AgySignin
  $n = @(Get-ChildItem -Path $Dir -Filter 'events*.jsonl' -ErrorAction SilentlyContinue).Count
  $mcp = Get-AgyMcp
  $deny = @('command(*)') + $mcp.Deny
  $note = 'You cannot run shell commands; use your file reading and search tools. Do not try to build or test.'
  $settings = Join-Path $Dir "settings$n.json"
  $a = @('-p=', '--input-format', 'stream-json', '--output-format', 'stream-json', '--add-dir', $script:Work, '--settings', $settings)
  if ($Unsafe -and $Mode -eq 'write' -and $env:SIDEKICKS_AGY_SHELL -ne '0') {
    $a += @('--mode', 'accept-edits')
    $note = "You can run shell commands, for example to build and test. They are not sandboxed: they run with the user's full access. Change files only inside the workspace and temporary folders, and do not commit. Say in your report what you changed outside the workspace, such as installed packages."
    $config = @{ enableTerminalSandbox = $false; toolPermission = 'always-proceed'; permissions = @{ deny = $mcp.Deny; allow = @('read_file(*)') + $mcp.Allow } }
  } elseif ($Mode -eq 'write' -and (Test-AgyShell)) {
    $a += @('--mode', 'accept-edits', '--sandbox')
    $note = 'You can run shell commands, for example to build and test. They run in a sandbox: they can write only inside the workspace and temporary folders, have no network, and cannot change .git, so do not commit or install packages. Never ask to run a command outside the sandbox: it is refused and ends your run without an answer. Say in your report if the sandbox stopped a command.'
    $allow = @(Get-AgyReads | ForEach-Object { "read_file($_)" })
    $config = @{ enableTerminalSandbox = $true; toolPermission = 'proceed-in-sandbox'; permissions = @{ deny = $mcp.Deny; allow = @($allow) + $mcp.Allow } }
  } else {
    if ($Mode -eq 'write') { $a += @('--mode', 'accept-edits') }
    else { $deny = @('write_file(*)') + $deny; $note = "$note This is a read-only task: do not create or change any file." }
    # Deny rules are what enforce the mode: in print mode --add-dir allows writes, and command allow rules also pass chained commands.
    $config = @{ permissions = @{ deny = $deny } }
    $allow = @(); if ($Unsafe) { $allow += 'read_file(*)' }
    $allow += $mcp.Allow
    if ($allow.Count) { $config.permissions.allow = $allow }
  }
  [System.IO.File]::WriteAllText($settings, (ConvertTo-Json -Depth 4 -InputObject $config), $Utf8)
  if ($SchemaPath) { $a += @('--json-schema', $SchemaPath) }
  if ($Sid) { $a += @('--conversation', $Sid) }
  if ($Model) { $a += @('--model', $Model) }
  if ($Effort) { $a += @('--effort', $Effort) }
  $message = ConvertTo-Json -Compress -Depth 4 -InputObject @{ event = 'user'; message = @{ content = "$note`n`n$Prompt" } }
  [System.IO.File]::WriteAllText((Join-Path $Dir "prompt$n.jsonl"), "$message`n", $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir "args$n.json"), (ConvertTo-Json -InputObject @($a)), $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir 'agent'), 'agy', $Utf8)
  [System.IO.File]::WriteAllText((Join-Path $Dir "model$n"), $Label, $Utf8)
  $extra = @('-Agy'); if ($SchemaPath) { $extra += '-Structured' }
  Start-Process -FilePath $Shell @Hidden -WorkingDirectory $Root -ArgumentList (@(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Worker`"", '-Dir', "`"$Dir`"", '-N', $n, '-Root', "`"$Root`"", '-Work', "`"$($script:Work)`""
  ) + $extra) | Out-Null
  Wait-Launched $Dir
  Write-Output "started: $Dir ($Label, output $(Join-Path $Dir "out$n.md"))"
}

function Git-Text([string[]]$GitArgs) {
  $lines = & git @GitArgs
  if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed" }
  return (@($lines) -join "`n")
}

# agy cannot run git, so the change itself goes into the prompt.
function Changes([string[]]$t) {
  if ($t.Count -ge 2 -and $t[0] -eq '--commit') { return Git-Text @('show', $t[1]) }
  if ($t.Count -ge 2 -and $t[0] -eq '--base') { return Git-Text @('diff', "$($t[1])...HEAD") }
  $diff = Git-Text @('diff', 'HEAD')
  $status = Git-Text @('status', '--short', '--untracked-files=all')
  return "$diff`n`ngit status (read untracked files yourself):`n$status"
}

# Splits a leading target option off the remaining arguments and checks its value.
function Read-Target([string[]]$r) {
  $target = @(); $used = 0
  if ($r.Count -ge 1 -and $r[0] -eq '--uncommitted') { $target = @('--uncommitted'); $used = 1 }
  elseif ($r.Count -ge 1 -and $r[0] -cin @('--commit', '--base')) {
    if ($r.Count -lt 2) { throw "$($r[0]) needs a value" }
    & git -C $Root rev-parse --verify --quiet "$($r[1])^{commit}" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$($r[0]): '$($r[1])' is not a commit in $Root" }
    $target = @($r[0], $r[1]); $used = 2
  }
  elseif ($r.Count -ge 1 -and $r[0].StartsWith('--')) { throw "unknown option '$($r[0])'" }
  return @{ Target = $target; Rest = @($r | Select-Object -Skip $used) }
}

function Target-Text([string[]]$t) {
  if ($t.Count -ge 2 -and $t[0] -eq '--commit') { return "the commit shown by ``git show $($t[1])``" }
  if ($t.Count -ge 2 -and $t[0] -eq '--base') { return "the branch diff shown by ``git diff $($t[1])...HEAD``" }
  return 'the uncommitted changes shown by `git diff HEAD` and `git status` (including untracked new files)'
}

$Check = @(); if ($env:SIDEKICKS_SKIP_GIT_CHECK -eq '1') { $Check = @('--skip-git-repo-check') }

# Read-only run with findings.schema.json output.
function Start-Structured([string]$Dir, [string]$Prompt) {
  if ($Agent -eq 'agy') { Start-AgyJob $Dir 'read' $Schema $Prompt }
  else { Start-CodexJob $Dir (@('exec', '-C', $Root) + $Check + $ModelArgs + @('-s', (Sandbox 'read'), '--json', '--output-schema', $Schema)) (Guard 'read' $Prompt) }
}

if ($Cmd -in @('run', 'status')) { Clear-Landed | ForEach-Object { [Console]::Error.WriteLine($_) } }
# One line each: "ok|info|warn|missing <id>: <text>". Exits 1 when something is missing.
function Say([string]$Level, [string]$Id, [string]$What) {
  Write-Output "${Level} ${Id}: $What"
  if ($Level -eq 'missing') { $script:Bad = $true }
}

# The output of a native command as one text, and whether it succeeded; its error output never stops the script.
function Probe([string]$File, [string[]]$ProbeArgs) {
  $ErrorActionPreference = 'Continue'
  try { $lines = @(& $File @ProbeArgs 2>&1 | ForEach-Object { "$_" }); $ok = $LASTEXITCODE -eq 0 } catch { $lines = @("$_"); $ok = $false }
  return @{ Ok = $ok; Text = ($lines -join "`n"); Last = "$($lines | Select-Object -Last 1)" }
}

# How much of each agent's limits is used, read the way the ai-limits plugin does it: lists of @{ Used; Mins }.
function Read-CodexLimits {
  $src = (Get-Command codex).Source
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  if ($env:OS -eq 'Windows_NT' -and $src -match '\.(cmd|bat)$') { $psi.FileName = 'cmd.exe'; $psi.Arguments = "/c `"`"$src`" -s read-only -a never app-server`"" }
  else { $psi.FileName = $src; $psi.Arguments = '-s read-only -a never app-server' }
  $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  try {
    $p.BeginErrorReadLine()
    # The app server drops a request on end of input, so the input stays open until the answer is there.
    # A server that has already answered and gone makes the write fail; its answer is still read.
    try {
      foreach ($l in @('{"id":1,"method":"initialize","params":{"clientInfo":{"name":"sidekicks","version":"1"}}}', '{"method":"initialized","params":{}}', '{"id":2,"method":"account/rateLimits/read","params":{}}')) { $p.StandardInput.WriteLine($l) }
      $p.StandardInput.Flush()
    } catch { }
    $next = $p.StandardOutput.ReadLineAsync()
    $until = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $until) {
      if (-not $next.Wait(200)) { continue }
      $line = $next.Result
      if ($null -eq $line) { break }
      $next = $p.StandardOutput.ReadLineAsync()
      try { $msg = $line | ConvertFrom-Json } catch { continue }
      if ($msg.id -ne 2) { continue }
      return @(@($msg.result.rateLimits.primary, $msg.result.rateLimits.secondary) | Where-Object { $_ -and $null -ne $_.usedPercent } |
        ForEach-Object { @{ Used = [int][math]::Round([double]$_.usedPercent, [MidpointRounding]::AwayFromZero); Mins = [int]$_.windowDurationMins } })
    }
  } catch { } finally { try { $p.Kill() } catch { } }
  return @()
}
function Read-AgyLimits {   # only the Gemini group counts; the other models have a group of their own
  Set-AgySignin
  try { $lines = @('' | & agy -p /usage --output-format json 2>$null) } catch { return @() }
  [array]::Reverse($lines)
  foreach ($line in $lines) {
    try { $j = $line | ConvertFrom-Json } catch { continue }
    $g = @($j.command.data.groups) | Where-Object { $_.name -match '^(?i)gemini' } | Select-Object -First 1
    if (-not $g) { continue }
    return @(@($g.buckets) | Where-Object { $null -ne $_.remaining_fraction } | ForEach-Object {
      $mins = switch ($_.window) { '5h' { 300 } 'weekly' { 10080 } default { 0 } }
      @{ Used = [int][math]::Round(100 - [double]$_.remaining_fraction * 100, [MidpointRounding]::AwayFromZero); Mins = $mins } })
  }
  return @()
}
function Invoke-Limits {   # a reading is kept for 2 minutes: Codex takes a few seconds to answer
  foreach ($a in @('codex', 'agy')) {
    if (-not (Get-Command $a -ErrorAction SilentlyContinue)) { continue }
    $cache = Join-Path $Runs ".limits-$a"
    $r = @()
    if ((Test-Path $cache) -and ((Get-Date) - [System.IO.File]::GetLastWriteTime($cache)).TotalSeconds -lt 120) {
      $r = @([System.IO.File]::ReadAllLines($cache) | Where-Object { $_ } | ForEach-Object { $u, $m = $_ -split ' '; @{ Used = [int]$u; Mins = [int]$m } })
    }
    if (-not $r.Count) {
      $r = if ($a -eq 'codex') { @(Read-CodexLimits) } else { @(Read-AgyLimits) }
      if ($r.Count) {
        if (-not (Test-Path $Runs)) { New-Item -ItemType Directory -Path $Runs | Out-Null }
        [System.IO.File]::WriteAllText($cache, ((@($r | ForEach-Object { "$($_.Used) $($_.Mins)" }) -join "`n") + "`n"), $Utf8)
      }
    }
    if (-not $r.Count) { Write-Output "${a}: no reading (not signed in, or too slow)"; continue }
    $five = $r | Where-Object { $_.Mins -eq 300 } | Select-Object -First 1
    $week = $r | Where-Object { $_.Mins -eq 10080 } | Select-Object -First 1
    $line = "${a}:"
    if ($five) { $line += " 5h=$($five.Used)%" }
    if ($week) { $line += " week=$($week.Used)%" }
    if (@($five, $week) | Where-Object { $_ -and $_.Used -gt 90 }) { $line += ' HIGH' }
    Write-Output $line
  }
}

function Invoke-Doctor {
  $codex = [bool](Get-Command codex -ErrorAction SilentlyContinue)
  $agy = [bool](Get-Command agy -ErrorAction SilentlyContinue)
  if (Get-Command git -ErrorAction SilentlyContinue) { Say ok git (Probe git @('--version')).Last } else { Say missing git 'git is not installed' }
  if ($Unsafe) { Say info sandbox 'off (SIDEKICKS_SANDBOX): the agents run with your full access' }
  if (-not $codex -and -not $agy) { Say missing agent 'neither codex nor agy is on PATH; install Codex with: npm install -g @openai/codex' }
  if ($codex) {
    $v = (Probe codex @('--version')).Last
    $help = (Probe codex @('exec', '--help')).Text
    $lack = @(@('--json', '--output-schema', '--sandbox', 'resume') | Where-Object { -not $help.Contains($_) })
    if ($lack.Count) { Say missing codex-flags "$v lacks: $($lack -join ' ') (update Codex)" } else { Say ok codex $v }
    if ((Probe codex @('login', 'status')).Ok) { Say ok codex-login 'signed in' }
    else { Say missing codex-login 'not signed in; run in your own terminal: codex login' }
  } elseif ($agy) {
    if ($env:SIDEKICKS_AGENT -eq 'agy') { Say info codex 'not installed (agy is the default agent)' }
    else { Say warn default-agent 'codex is not installed but is the default agent; set SIDEKICKS_AGENT=agy or install it' }
  }
  if ($agy) {
    $v = (Probe agy @('--version')).Last
    $help = (Probe agy @('--help')).Text
    $want = @('--input-format', '--output-format', '--json-schema', '--conversation', '--settings', '--add-dir', '--mode')
    if (-not $Unsafe -and (Test-AgyShell)) { $want += '--sandbox' }
    $lack = @($want | Where-Object { -not $help.Contains($_) })
    if ($lack.Count) { Say missing agy-flags "agy $v lacks: $($lack -join ' ') (update agy)" } else { Say ok agy "agy $v (sign-in not checked: agy models)" }
  } elseif ($codex) { Say info agy 'not installed (optional)' }
}

try { switch ($Cmd) {
  'run' {
    $sb = Sandbox $Rest[0]; $task = Text $Rest[1]; Test-Name $Name
    if ($Worktree -and $Rest[0] -ne 'write') { throw '-Worktree is for write runs' }
    $old = Join-Path $Runs $Name
    if ((Test-Path (Join-Path $old 'wt')) -and -not (Test-Busy $old)) { throw "run '$Name' has a worktree that was not landed; land or clean it first, or resume it" }
    $d = RunDir $Name
    Remove-Item (Join-Path $d 'base') -ErrorAction SilentlyContinue
    if ($Worktree) { New-Worktree $d }
    if ($Agent -eq 'agy') { Start-AgyJob $d $Rest[0] '' $task }
    else { Start-CodexJob $d (@('exec', '-C', $script:Work) + $Check + $ModelArgs + @('-s', $sb, '--json')) (Guard $Rest[0] $task) }
  }
  'resume' {
    $sb = Sandbox $Rest[0]; $task = Text $Rest[1]
    $sessionFile = Join-Path (Join-Path $Runs $Name) 'session'
    if (-not (Test-Path $sessionFile)) { throw "no session recorded for '$Name' (still running, or it never started; see: sidekicks.ps1 status $Name)" }
    $d = RunDir $Name; $sid = $script:Sid
    # A worktree run goes on in its worktree; one removed for having no changes is made again from HEAD.
    if (Read-Line (Join-Path $d 'base')) { New-Worktree $d }
    if ($Agent -eq 'agy') { Start-AgyJob $d $Rest[0] '' $task $sid }
    else { Start-CodexJob $d (@('exec', 'resume', $sid) + $Check + $ModelArgs + @('-c', "sandbox_mode=$sb", '--json')) (Guard $Rest[0] $task) }
  }
  'audit' {
    $focus = Text $Rest[0]; $d = RunDir $Name
    $p = "Code review (read-only). $focus`nReport each finding with a concrete scenario and file:line. Mark anything you are not sure of as confidence=possible."
    Start-Structured $d $p
  }
  'challenge' {
    $parsed = Read-Target @($Rest | Where-Object { $_ })
    $tgt = Target-Text $parsed.Target
    $diff = ''
    if ($Agent -eq 'agy') { $diff = Changes $parsed.Target; $tgt = 'the change included at the end of this message' }
    $focus = if ($parsed.Rest.Count -ge 1) { "Priority focus: $(Text $parsed.Rest[0]). Weight this, but still report any other significant problem you can defend." } else { '' }
    $p = @"
Adversarial code review (read-only). Under review: $tgt. Read the surrounding code where needed.
The goal is not to approve the change but to try to show it is wrong: broken invariants, missing guards, unhandled error paths,
and assumptions that stop holding under retries, concurrent operations, partially completed operations and bad input.
Question the chosen approach itself too: was there a simpler or safer way?
$focus
Report only findings that matter; no style, naming or unsupported suspicion. Prefer one strong finding over several weak ones.
In each finding's scenario field give, in order: what breaks, why this code path is reachable, the likely impact, and a concrete change that reduces the risk.
Do not invent files, lines or behavior; mark a finding that rests on inference as confidence=possible. If the change is sound, say so
plainly in summary and leave findings empty. Write summary as a short ship / do-not-ship assessment.
"@
    if ($diff) { $p = "$p`n`nChange under review:`n$diff" }
    $d = RunDir $Name
    Start-Structured $d $p
  }
  'review' {
    $parsed = Read-Target @($Rest | Where-Object { $_ })
    $extra = if ($parsed.Rest.Count -ge 1) { Text $parsed.Rest[0] } else { '' }
    if ($Agent -eq 'agy') {
      $diff = Changes $parsed.Target
      $d = RunDir $Name
      Start-AgyJob $d 'read' '' "Code review of the change below. Read the surrounding code where needed. List real problems, most severe first, each with file:line and a concrete scenario. $extra`n`n$diff"
      break
    }
    $reviewArgs = @('review')
    if ($Model) { $reviewArgs += @('-c', "model=$Model") }
    if ($Effort) { $reviewArgs += @('-c', "model_reasoning_effort=$Effort") }
    # codex review takes a target option or instructions, never both: with instructions the target goes into the text.
    # codex review has no -s option. With a target flag there is no prompt to carry the read-only rule.
    if ($Unsafe) { $reviewArgs += @('-c', 'sandbox_mode=danger-full-access') }
    if ($extra) { $reviewArgs += Guard 'read' "$extra`n`nReview $(Target-Text $parsed.Target)." }
    elseif ($parsed.Target.Count) { $reviewArgs += $parsed.Target }
    else { $reviewArgs += '--uncommitted' }
    $d = RunDir $Name
    [System.IO.File]::WriteAllText((Join-Path $d 'review-args.json'), (ConvertTo-Json -InputObject @($reviewArgs)), $Utf8)
    [System.IO.File]::WriteAllText((Join-Path $d 'agent'), 'codex', $Utf8)
    Start-Process -FilePath $Shell @Hidden -WorkingDirectory $Root -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Worker`"", '-Dir', "`"$d`"", '-Review'
    ) | Out-Null
    Wait-Launched $d
    Write-Output "started: $d ($Label, output $(Join-Path $d 'review.md'))"
  }
  'doctor' { $script:Bad = $false; Invoke-Doctor; if ($script:Bad) { exit 1 } }
  'limits' { Invoke-Limits }
  'sweep' { Clear-Landed }
  'wait' {
    $d = Join-Path $Runs $Name
    if (-not $Name -or -not (Test-Path $d)) { throw "no run named '$Name'" }
    $done = Join-Path $d 'done'
    $gone = 0
    while (-not (Test-Path $done)) {
      if (-not (Test-Alive $d)) {
        $gone++; Start-Sleep -Seconds 1
        # While the name is locked a cancel may still be about to write done.
        if (-not (Test-Path $done) -and (-not (Test-Path (Join-Path $Runs ".lock-$Name")) -or $gone -ge 5)) { throw "$($Name): the job process ended without writing done; see $d" }
      }
      Start-Sleep -Seconds 3
    }
    Start-Sleep -Milliseconds 200
    "$Name finished: $([System.IO.File]::ReadAllText($done).Trim())"
  }
  'status' {
    $pattern = if ($Name) { $Name } else { '*' }
    $found = @(Get-ChildItem -Path $Runs -Directory -Filter $pattern -ErrorAction SilentlyContinue | Where-Object { -not $_.Name.StartsWith('.') })
    if ($Name -and -not $found.Count) { throw "no run named '$Name'" }
    $found | ForEach-Object {
      $done = Join-Path $_.FullName 'done'
      $alive = Test-Alive $_.FullName
      $state = if (Test-Path $done) { [System.IO.File]::ReadAllText($done).Trim() } elseif ($alive) { 'running' } else { "dead (ended without a result; see $($_.FullName))" }
      '{0,-28} {1}  [{2}]' -f $_.Name, $state, (Get-About $_.FullName)
      if ($Name) { Get-Details $_.FullName }
    }
  }
  'cancel' { Stop-Run (Find-Run $Name) }
  { $_ -in @('diff', 'land') } {
    $d = Find-Run $Name
    if (-not (Test-Path (Join-Path $d 'wt')) -or -not (Read-Line (Join-Path $d 'base'))) { throw "run '$Name' has no worktree (run it with -Worktree; a landed or empty one is already removed)" }
    Use-Lock $Name
    if (Test-Busy $d) { throw "run '$Name' is still running" }
    if ($Cmd -eq 'land' -and (Test-Landed $d)) {
      Remove-Worktree $d
      Remove-Item (Join-Path $d 'base') -ErrorAction SilentlyContinue
      Unlock-Name
      "landed: $Name (its commits were already in $Root; worktree removed)"
      break
    }
    $patch = Write-Patch $d
    $has = (Get-Item $patch).Length -gt 0
    if ($Cmd -eq 'diff') {
      if ($has) { & git -C $Root apply --stat $patch; "patch: $patch" } else { 'no changes' }
      Unlock-Name
      break
    }
    if ($has) {
      # git apply changes nothing unless every part applies; if it does not, the changes are merged three-way.
      & git -C $Root apply --whitespace=nowarn $patch 2>$null
      if ($LASTEXITCODE -ne 0) {
        $kept = "nothing was changed. Worktree kept: $(Join-Path $d 'wt'), patch: $patch"
        $merged = Merge-Worktree $d
        if ($merged -eq 1) { throw "the changes conflict with the project in: $((Read-Line (Join-Path $d 'conflicts')) -replace "`n", ' '); $kept" }
        if ($merged -eq 0) { & git -C $Root apply --whitespace=nowarn (Join-Path $d 'merge.patch') }
        if ($merged -ne 0 -or $LASTEXITCODE -ne 0) { throw "the changes could not be merged into $Root; $kept" }
        "merged with the project's own changes"
      }
      & git -C $Root apply --stat $patch
    }
    Remove-Worktree $d
    Remove-Item (Join-Path $d 'base') -ErrorAction SilentlyContinue
    Unlock-Name
    "landed: $Name (changes are uncommitted in $Root; worktree removed)"
  }
  'tail' {
    $d = Find-Run $Name
    $lines = if ($Rest.Count -ge 1 -and $Rest[0]) { $Rest[0] } else { '15' }
    if ($lines -notmatch '^[0-9]+$') { throw 'lines must be a number' }
    $f = Get-ChildItem -Path $d -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^events\d+\.jsonl$' -or $_.Name -eq 'review.md' } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
    if (-not $f) { throw "run '$Name' has written no events yet" }
    $done = Join-Path $d 'done'
    $state = if (Test-Path $done) { Read-Line $done } elseif (Test-Alive $d) { 'running' } else { 'dead' }
    "state: $state"
    "last write to $($f.Name): $(Format-Span ([long]([DateTime]::UtcNow - $f.LastWriteTimeUtc).TotalSeconds)) ago"
    Get-Content -LiteralPath $f.FullName -Tail ([int]$lines) | ForEach-Object { if ($_.Length -gt 300) { $_.Substring(0, 300) } else { $_ } }
  }
  'clean' {
    # Started with -File, PowerShell does not bind an argument beginning with -- to a named position.
    if (-not $Name -and $Rest) { $Name = $Rest[0] }
    # Deleting through a link would reach outside the project.
    if (Test-Link $Runs) { throw "$Runs is a link; delete runs there by hand" }
    if ($Name -eq '--all') {
      Get-ChildItem -Path $Runs -Directory -ErrorAction SilentlyContinue | Where-Object { -not $_.Name.StartsWith('.') } | ForEach-Object {
        if (-not (Test-Ours $_.FullName)) { "kept (not a run folder): $($_.Name)" }
        elseif (-not (Lock-Name $_.Name)) { "kept (in use): $($_.Name)" }
        else {
          if (Test-Busy $_.FullName) { "kept (running): $($_.Name)" } else { Remove-Run $_.FullName }
          Unlock-Name
        }
      }
    }
    else {
      $d = Find-Run $Name
      if (-not (Test-Ours $d)) { throw "$d is not a run folder; left alone" }
      Use-Lock $Name
      if (Test-Busy $d) { throw "run '$Name' is still running; cancel it first" }
      Remove-Run $d
      Unlock-Name
    }
  }
  default { Get-Content $PSCommandPath -TotalCount 23 }
} }
finally {
  Unlock-Name
  if ($script:Pending) { [System.IO.File]::WriteAllText((Join-Path $script:Pending 'done'), "exit=1 error=not-started`n", $Utf8) }
}
