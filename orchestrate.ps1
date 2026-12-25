# Lets one agent run the others: see and read the agent sessions DeskHub knows, type a prompt into one,
# or start background workers (Claude Code, Gemini CLI, Codex or Antigravity) and collect what they did.
#   orchestrate.ps1 list
#   orchestrate.ps1 read <session id> [lines]
#   orchestrate.ps1 send <session id> <prompt>
#   orchestrate.ps1 start <claude|gemini|codex|agy> <task> [folder]
#   orchestrate.ps1 status
#   orchestrate.ps1 result <job id>
#   orchestrate.ps1 note <short update>
#   orchestrate.ps1 orchestrator <project folder> [sessions]
param([Parameter(Position = 0)][string]$Cmd = 'help', [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Rest)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$api = 'http://localhost:47821/api'
$jobs = Join-Path $env:LOCALAPPDATA 'DeskHub\jobs'; [void](New-Item -ItemType Directory $jobs -Force)

function Get-Api([string]$path, [bool]$post) {
  $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
  try { $s = if ($post) { $wc.UploadString("$api/$path", 'POST', '') } else { $wc.DownloadString("$api/$path") } }
  catch { throw "DeskHub isn't answering on localhost:47821. Start DeskHub, then try again." }
  $s | ConvertFrom-Json
}
function Get-Sessions { @((Get-Api 'state' $false).agents | Where-Object { $_ }) }
# each worker runs headless in its folder and may edit files there, but asks before anything else
function Get-WorkerCommand([string]$agent) {
  switch ($agent) {
    'claude' { 'claude -p $t --permission-mode acceptEdits' }
    'gemini' { 'gemini -p $t --approval-mode auto_edit' }
    'codex'  { 'codex exec --full-auto $t' }
    'agy'    { 'agy -p $t --mode accept-edits' }
    default  { throw "Unknown agent '$agent'. Use claude, gemini, codex or agy." }
  }
}
function Get-JobState($j) {
  $done = Join-Path $jobs "$($j.id).exit"
  if (Test-Path $done) { "done (exit $((Get-Content $done -Raw).Trim()))" }
  elseif (Get-Process -Id $j.pid -ErrorAction SilentlyContinue) { 'running' } else { 'stopped' }
}

# which orchestrator is calling: each runs in its own folder under orchestrator\ (the first in the folder itself)
# shortcut: an orchestrator that cd's elsewhere first counts as the first one; fine while they stay in their folder
$here = (Get-Location).Path.TrimEnd('\'); $orch = if ((Split-Path $here) -eq (Join-Path $env:LOCALAPPDATA 'DeskHub\orchestrator')) { Split-Path -Leaf $here } else { '' }
switch ($Cmd.ToLower()) {
  'list' {
    $all = Get-Sessions
    if (-not $all.Count) { 'No agent sessions are running.'; break }
    foreach ($a in $all) {
      $state = if ($a.status -eq 'working') { 'working' } elseif ($a.waiting) { 'waiting' } else { 'ready' }
      $what = if ($a.title) { $a.title } else { $a.task }
      '{0,-7} {1,-12} {2,-8} {3,-20} {4}' -f $a.id, $a.kind, $state, $a.project, $what
    }
  }
  'read' {
    if (-not $Rest) { throw 'Usage: read <session id> [lines]' }
    $r = Get-Api "convo?id=$([int]$Rest[0])" $true
    if (-not $r.ok) { 'There is no conversation to read for that session. Only Claude Code sessions can be read so far.'; break }
    $n = if ($Rest.Count -gt 1) { [int]$Rest[1] } else { 12 }
    foreach ($l in @($r.lines) | Select-Object -Last $n) { "[$($l.who)] $($l.text)"; '' }
  }
  'send' {
    if ($Rest.Count -lt 2) { throw 'Usage: send <session id> <prompt>' }
    $a = Get-Sessions | Where-Object { $_.id -eq [int]$Rest[0] }
    if (-not $a) { throw "No session $($Rest[0]). Run list to see them." }
    $text = (($Rest | Select-Object -Skip 1) -join ' ') -replace '\s*[\r\n]+\s*', ' '   # one line: Enter in its terminal would send it early
    # typing into another console means leaving this one, so a short helper process does it
    $env:DH_DLL = Join-Path $PSScriptRoot 'bin\native.dll'; $env:DH_PID = "$($a.id)"; $env:DH_TEXT = $text; $env:DH_VK = '13'
    $p = Start-Process powershell.exe -WindowStyle Hidden -Wait -PassThru -ArgumentList '-NoProfile -NonInteractive -Command "[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($env:DH_DLL)); if ([DeskConsole]::Send([int]$env:DH_PID, $env:DH_TEXT, [int]$env:DH_VK)) { exit 0 }; exit 1"'
    if ($p.ExitCode -eq 0) { "Sent to session $($a.id) ($($a.kind), $($a.project)). Use read $($a.id) to see its answer." }
    else { throw "Couldn't type into session $($a.id). It may run without a terminal (in an app), so it can't take prompts this way." }
  }
  'start' {
    if ($Rest.Count -lt 2) { throw 'Usage: start <claude|gemini|codex|agy> <task> [folder]' }
    $agent = $Rest[0].ToLower(); $cmdText = Get-WorkerCommand $agent
    if (-not (Get-Command $agent -ErrorAction SilentlyContinue)) { throw "$agent isn't installed on this PC." }
    $dir = if ($Rest.Count -gt 2) { (Resolve-Path -LiteralPath $Rest[2]).Path } else { (Get-Location).Path }
    $id = (Get-Date -Format 'MMdd-HHmmss') + "-$agent"
    $base = Join-Path $jobs $id
    [IO.File]::WriteAllText("$base.task.txt", $Rest[1])   # the task goes by file: quotes in it can't break a command line
    $q = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $runner = @(
      "Set-Location -LiteralPath $(& $q $dir)"
      "`$t = [IO.File]::ReadAllText($(& $q "$base.task.txt"))"
      "& { $cmdText } 2>&1 | Out-File -LiteralPath $(& $q "$base.txt") -Encoding utf8"
      "Set-Content -LiteralPath $(& $q "$base.exit") `$LASTEXITCODE"
    ) -join "`r`n"
    [IO.File]::WriteAllText("$base.ps1", $runner)
    $p = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$base.ps1`""
    ConvertTo-Json @{ id = $id; agent = $agent; dir = $dir; task = $Rest[1]; pid = $p.Id; started = (Get-Date).ToString('o') } | Set-Content "$base.json" -Encoding UTF8
    "Started job $id ($agent in $dir). Check it with: status, then result $id"
  }
  'status' {
    $all = @(Get-ChildItem $jobs -Filter *.json | Sort-Object LastWriteTime -Descending | Select-Object -First 20 | ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json })
    if (-not $all.Count) { 'No jobs yet.'; break }
    foreach ($j in $all) {
      $task = "$($j.task)" -replace '\s+', ' '; if ($task.Length -gt 60) { $task = $task.Substring(0, 59) + '...' }
      '{0,-22} {1,-15} {2,-6} {3}' -f $j.id, (Get-JobState $j), "$([int]((Get-Date) - [datetime]$j.started).TotalMinutes)m", $task
    }
  }
  'result' {
    if (-not $Rest) { throw 'Usage: result <job id>' }
    $id = $Rest[0] -replace '[^\w-]', ''   # a job id only: never a path
    $f = Join-Path $jobs "$id.json"; if (-not (Test-Path $f)) { throw "No job $id. Run status to see them." }
    $j = Get-Content $f -Raw | ConvertFrom-Json
    "Job $id - $($j.agent) in $($j.dir) - $(Get-JobState $j)"; ''
    $out = Join-Path $jobs "$id.txt"; if (Test-Path $out) { Get-Content $out -Raw -Encoding UTF8 } else { '(no output yet)' }
  }
  'note' {
    # a short update the island shows in the orchestrator pill
    $text = (($Rest -join ' ') -replace '\s+', ' ').Trim(); if (-not $text) { throw 'Usage: note <short update>' }
    if ($text.Length -gt 90) { $text = $text.Substring(0, 89) + '...' }   # fits the island pill whole
    $f = Join-Path $env:LOCALAPPDATA 'DeskHub\orch-notes.json'
    $notes = @(try { Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }) | Where-Object { $_ }
    $notes = @($notes) + [pscustomobject]@{ at = (Get-Date).ToString('o'); text = $text; orch = $orch } | Select-Object -Last 30
    [IO.File]::WriteAllText($f, (ConvertTo-Json @($notes) -Depth 3), (New-Object Text.UTF8Encoding $false))
    'Shown on the island.'
  }
  'orchestrator' {
    # ask DeskHub for another orchestrator, for one project; the island starts it in T3 and shows it as a tab
    $dir = "$($Rest | Select-Object -First 1)"
    if (-not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) { throw 'Usage: orchestrator <project folder> [sessions]' }
    $model = 'claude'   # Claude only for now
    $q = Join-Path $env:LOCALAPPDATA 'DeskHub\orch-requests'; [void](New-Item -ItemType Directory $q -Force)
    $r = [pscustomobject]@{ project = (Resolve-Path -LiteralPath $dir).ProviderPath; model = $model; sessions = [bool]($Rest -contains 'sessions'); by = $orch }
    [IO.File]::WriteAllText((Join-Path $q "$([guid]::NewGuid().ToString('N')).json"), (ConvertTo-Json $r), (New-Object Text.UTF8Encoding $false))
    "Asked DeskHub to start an orchestrator for $($r.project) on $model$(if ($r.sessions) { ', watching its sessions' }). It shows up as a new tab."
  }  default {
    'orchestrate.ps1 note <short update>                   show an update in the island pill'
    'orchestrate.ps1 orchestrator <folder> [sessions]      start another orchestrator for a project'
    'orchestrate.ps1 list                                 agent sessions running now'
    'orchestrate.ps1 read <session id> [lines]             its recent conversation'
    'orchestrate.ps1 send <session id> <prompt>            type a prompt into it'
    'orchestrate.ps1 start <claude|gemini|codex|agy> <task> [folder]   start a background worker'
    'orchestrate.ps1 status                                jobs and whether they are done'
    'orchestrate.ps1 result <job id>                       what a job printed'
  }
}
