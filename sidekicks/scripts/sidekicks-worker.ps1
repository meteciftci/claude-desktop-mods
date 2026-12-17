# Background worker for sidekicks.ps1. Do not call directly. Works on PowerShell 7 and Windows PowerShell 5.1.
param([string]$Dir, [int]$N = 0, [switch]$Review, [switch]$Agy, [switch]$Structured, [string]$Root, [string]$Work)
$Utf8 = New-Object System.Text.UTF8Encoding $false
# Keep non-ASCII text intact through pipes to and from codex.
$OutputEncoding = $Utf8
try { [Console]::InputEncoding = $Utf8; [Console]::OutputEncoding = $Utf8 } catch { }

# Files are read and written through .NET so both PowerShell versions use UTF-8 without a BOM.
function ReadText([string]$p) { [System.IO.File]::ReadAllText($p, $Utf8) }
function WriteText([string]$p, [string]$t) { [System.IO.File]::WriteAllText($p, $t, $Utf8) }
function ReadArgs([string]$p) { $j = ReadText $p | ConvertFrom-Json; @($j | ForEach-Object { [string]$_ }) }

# At the end of a job a worktree that holds no change is removed; returns what became of it for the done line.
function Tidy {
  $wt = Join-Path $Dir 'wt'
  if (-not $Root -or -not (Test-Path $wt)) { return '' }
  Set-Location $Root
  $changes = (& git -C $wt status --porcelain 2>$null) -join ''
  $head = & git -C $wt rev-parse HEAD 2>$null
  $basePath = Join-Path $Dir 'base'
  $base = if (Test-Path $basePath) { (ReadText $basePath).Trim() } else { '' }
  if (-not $changes -and $head -and $head -eq $base) {
    & git -C $Root worktree remove --force $wt 2>&1 | Out-Null
    if (Test-Path $wt) { Remove-Item -LiteralPath $wt -Recurse -Force -ErrorAction SilentlyContinue }
    & git -C $Root worktree prune 2>&1 | Out-Null
    return ' worktree=removed(no-changes)'
  }
  return " worktree=$wt"
}

WriteText (Join-Path $Dir 'pid') "$PID"
WriteText (Join-Path $Dir 'pidticks') "$((Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks)"

if ($Review) {
  $codexArgs = ReadArgs (Join-Path $Dir 'review-args.json')
  $out = Join-Path $Dir 'review.md'
  $lines = & codex @codexArgs 2> (Join-Path $Dir 'review.err')
  $code = $LASTEXITCODE
  WriteText $out (@($lines) -join "`n")
  WriteText (Join-Path $Dir 'done') "exit=$code out=$out$(Tidy)`n"
  return
}

$codexArgs = ReadArgs (Join-Path $Dir "args$N.json")
if ($Work) { Set-Location $Work }
$out = Join-Path $Dir "out$N.md"
$ev = Join-Path $Dir "events$N.jsonl"
$err = Join-Path $Dir "err$N.log"

# agy exits 0 and reports SUCCESS even when a tool was denied or nothing was produced, so the result event is checked here.
if ($Agy) {
  $lines = ReadText (Join-Path $Dir "prompt$N.jsonl") | & agy @codexArgs 2> $err
  $code = $LASTEXITCODE
  WriteText $ev (@($lines) -join "`n")
  $res = $null
  foreach ($line in @($lines)) {
    try { $e = $line | ConvertFrom-Json } catch { continue }
    if ($e.event -eq 'result') { $res = $e.result }
  }
  $text = ''
  if ($res) {
    if (-not $Structured) { $text = [string]$res.response }
    elseif ($res.structured_output) { $text = ConvertTo-Json -Depth 10 -InputObject $res.structured_output }
    if ($res.conversation_id) { WriteText (Join-Path $Dir 'session') $res.conversation_id }
  }
  WriteText $out $text
  if ($code -eq 0 -and (-not $res -or $res.status -ne 'SUCCESS' -or -not $text)) { $code = 1 }
  $denied = @($res.denied_actions | ForEach-Object { $_.display_name } | Where-Object { $_ } | Sort-Object -Unique) -join ','
  $note = if ($denied) { " denied=$denied" } else { '' }
  WriteText (Join-Path $Dir 'done') "exit=$code out=$out$note$(Tidy)`n"
  return
}

$lines = ReadText (Join-Path $Dir "prompt$N.txt") | & codex @codexArgs -o $out - 2> $err
$code = $LASTEXITCODE
WriteText $ev (@($lines) -join "`n")
$m = [regex]::Match((ReadText $ev), '"thread_id":"([^"]+)"')
if ($m.Success) { WriteText (Join-Path $Dir 'session') $m.Groups[1].Value }
# Codex can exit 0 although its credits or usage limit ran out; its error log says so, and the run is then reported as failed (75).
# A model that stays at capacity ends the run with an error event as its last line (Codex tries five times first); say so.
$note = ''
if ($code -eq 0 -and (Test-Path $err) -and ((ReadText $err) -match '(?i)usage limit|out of credits|credits? (have |has )?(run out|exhausted)|rate limit')) { $code = 75; $note = ' error=limit' }
elseif ($code -ne 0 -and $code -ne 130) { $last = @($lines | Where-Object { $_ })[-1]; if ($last -match '"type":"error"' -and $last -match '(?i)at capacity') { $note = ' error=capacity' } }
WriteText (Join-Path $Dir 'done') "exit=$code out=$out$note$(Tidy)`n"
