# DeskHub data service: collects PC stats, coding agents, media, Claude usage and calendar,
# serves them at http://localhost:47821/api/state, runs the island's and dashboard's actions,
# and relays Claude Code permission prompts (see perm-hook.ps1).
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$www = Join-Path $root 'www'
. (Join-Path $root 'lib.ps1')
Import-Native 'native'
Add-Type -AssemblyName Microsoft.VisualBasic
# media.cs compiled against the Windows SDK; without it there is simply no now-playing info
$hasMedia = $true; try { Add-Type -Path (Join-Path $root 'bin\media.dll') } catch { $hasMedia = $false }

$listener = New-Object Net.HttpListener
$listener.Prefixes.Add('http://localhost:47821/')
try { $listener.Start() } catch { exit 0 }   # already running

$cpuCounter = New-Object Diagnostics.PerformanceCounter('Processor Information', '% Processor Utility', '_Total')
[void]$cpuCounter.NextValue()
$computer = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
$meta = @{}          # pid -> @{ kind; parent; hwnd } (command lines never change, so look up once)
$prevCpu = @{}; $prevAt = Get-Date
$cal = @{ at = [datetime]::MinValue; events = @(); error = $null }
$state = $null; $stateAt = [datetime]::MinValue
$perms = New-Object Collections.ArrayList   # pending Claude Code permission prompts
$nextPerm = 1
$focus = $null                              # @{ endsAt; minutes } while a focus timer runs
$usage = @{ at = [datetime]::MinValue; offsets = @{}; seen = New-Object 'Collections.Generic.HashSet[string]'; items = New-Object Collections.ArrayList }

# Claude token use over the last 24 h, read from new bytes of the transcripts once a minute
function Update-Usage {
  if (((Get-Date) - $usage.at).TotalSeconds -lt 60) { return }
  $usage.at = Get-Date
  $since = (Get-Date).AddHours(-24)
  foreach ($f in Get-ChildItem "$HOME\.claude\projects" -Recurse -Filter *.jsonl -File -ErrorAction SilentlyContinue | Where-Object LastWriteTime -gt $since) {
    $off = [long]$usage.offsets[$f.FullName]
    if ($f.Length -le $off) { continue }
    # line by line: some transcripts are hundreds of MB
    $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
    try {
      [void]$fs.Seek($off, 'Begin'); $r = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
      while ($null -ne ($line = $r.ReadLine())) {
        if (-not $line.Contains('"usage":{"input_tokens"')) { continue }   # cheap check first; most lines are tool output
        $u = Measure-UsageLine $line   # a half-written last line is read again next time; the request id keeps it from counting twice
        if ($u -and $u.at -gt $since -and $usage.seen.Add($u.id)) { [void]$usage.items.Add(@{ at = $u.at; tokens = $u.tokens; file = $f.FullName }) }
      }
      $usage.offsets[$f.FullName] = [Math]::Max($off, $f.Length - 4096)
    } finally { $fs.Dispose() }
  }
  foreach ($i in @($usage.items)) { if ($i.at -lt $since) { $usage.items.Remove($i) } }
}
# totals change only when new lines are read (once a minute), so they are added up then, not on every update
function Get-Usage {
  Update-Usage
  if ($usage.sumAt -eq $usage.at) { return $usage.sum }
  $usage.sumAt = $usage.at
  $today = (Get-Date).Date; $five = (Get-Date).AddHours(-5)
  $tt = 0L; $tn = 0; $ft = 0L; $fn = 0; $byFile = @{}
  foreach ($x in $usage.items) {
    if ($x.at -ge $today) { $tt += $x.tokens; $tn++ }
    if ($x.at -ge $five) { $ft += $x.tokens; $fn++ }
    $byFile[$x.file] = [long]$byFile[$x.file] + $x.tokens
  }
  $usage.byFile = $byFile
  $usage.sum = @{ todayTokens = $tt; todayReplies = $tn; fiveHourTokens = $ft; fiveHourReplies = $fn }
  return $usage.sum
}

# what you last typed in each Claude session, from Claude Code's prompt history (read on from where it was left)
$hist = @{ off = -1L; last = @{} }
function Update-Prompts {
  $f = "$HOME\.claude\history.jsonl"
  if (-not (Test-Path $f)) { return }
  $len = (Get-Item $f).Length
  if ($hist.off -lt 0) { $hist.off = [Math]::Max(0, $len - 2MB) }
  if ($len -le $hist.off) { return }
  $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite')
  try {
    [void]$fs.Seek($hist.off, 'Begin'); $buf = New-Object byte[] ($len - $hist.off); $n = $fs.Read($buf, 0, $buf.Length)
    $end = [Array]::LastIndexOf($buf, [byte]10, $n - 1)
    if ($end -lt 0) { return }   # no whole line yet
    $hist.off += $end + 1
    foreach ($line in [Text.Encoding]::UTF8.GetString($buf, 0, $end) -split "`n") {
      if (-not $line.Contains('"sessionId"')) { continue }
      try { $j = $line | ConvertFrom-Json } catch { continue }
      $first = ("$($j.display)" -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
      if (-not $first -or $first.Trim().StartsWith('/')) { continue }   # slash commands are not a task
      $first = $first.Trim(); if ($first.Length -gt 160) { $first = $first.Substring(0, 159) + '…' }
      $hist.last[$j.sessionId] = @{ text = $first; at = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$j.timestamp).LocalDateTime.ToString('o') }
    }
  } finally { $fs.Dispose() }
}
# what a busy Claude session is doing, from the end of its transcript (re-read only when it grew)
function Get-SessionActivity($m, [string]$sid) {
  if (-not $m.tr -or -not (Test-Path $m.tr)) { $m.tr = (Get-ChildItem "$HOME\.claude\projects\*\$sid.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1).FullName }
  if (-not $m.tr) { return $null }
  $len = (Get-Item $m.tr).Length
  if ($len -ne $m.trLen -and (-not $m.trAt -or ((Get-Date) - $m.trAt).TotalSeconds -ge 3)) {   # reading costs ~0.2 s, so at most every 3 s
    $m.trLen = $len; $m.trAt = Get-Date
    $fs = [IO.File]::Open($m.tr, 'Open', 'Read', 'ReadWrite')
    try { [void]$fs.Seek([Math]::Max(0, $len - 1MB), 'Begin'); $tail = (New-Object IO.StreamReader($fs)).ReadToEnd(); $m.activity = Read-LastActivity $tail; $m.summary = Read-LastText $tail; $m.detail = Read-SessionDetail $tail 10 }
    finally { $fs.Dispose() }
  }
  return $m.activity
}

function Get-Notes {
  if (-not $hasMedia) { return @() }
  $script:notes = @([DeskNotes]::Get() | Where-Object { -not (Test-SystemNote $_.AppId $_.App) } | Sort-Object At -Descending | Select-Object -First 20)
  return @($script:notes | ForEach-Object { @{ id = $_.Id; app = $_.App; appId = $_.AppId; title = $_.Title; body = $_.Body; at = $_.At.ToString('o'); icon = [bool][DeskNotes]::Icon($_.AppId) } })
}

# --- microphone in use: apps with an active recording stream on any mic ---
# (Windows on this PC stopped logging camera use, so there is no camera indicator)
$priv = @{ at = [datetime]::MinValue; val = @{ mic = @(); cam = @() } }
function Get-Privacy {
  if (((Get-Date) - $priv.at).TotalSeconds -lt 2) { return $priv.val }
  $priv.at = Get-Date
  $names = foreach ($id in [DeskNative]::MicUsers()) {
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($p) { $d = try { $p.MainModule.FileVersionInfo.FileDescription } catch { $null }; if ($d) { $d } else { $p.ProcessName } }
  }
  $priv.val = @{ mic = @($names | Select-Object -Unique); cam = @() }
  return $priv.val
}
# --- next meeting from the calendar: from 60 min before until 10 min after it starts ---
function Get-Meeting($calendar) {
  $now = Get-Date
  $next = @($calendar.events) | Where-Object { $_ -and -not $_.allDay } |
    Where-Object { $st = [datetime]$_.start; $st -gt $now.AddMinutes(-10) -and $st -lt $now.AddMinutes(60) } | Select-Object -First 1
  if ($next) { return @{ title = $next.title; start = $next.start; join = $next.join } } else { return $null }
}

# --- downloads in progress: browsers write to a temporary file until done; size and speed, no total is known ---
$dlPrev = @{}
function Get-Downloads {
  $dir = Join-Path $HOME 'Downloads'; $now = Get-Date; $seen = @{}
  $list = foreach ($fi in Get-ChildItem $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.crdownload', '.part', '.partial', '.download' }) {
    $seen[$fi.FullName] = $true
    $prev = $dlPrev[$fi.FullName]; $speed = 0
    if ($prev -and ($now - $prev.at).TotalSeconds -gt 0.5) { $speed = [Math]::Max(0, ($fi.Length - $prev.size) / ($now - $prev.at).TotalSeconds) }
    elseif ($prev) { $speed = $prev.speed }
    if (-not $prev -or ($now - $prev.at).TotalSeconds -gt 0.5) { $dlPrev[$fi.FullName] = @{ size = $fi.Length; at = $now; speed = $speed } }
    $name = $fi.Name -replace '\.(crdownload|part|partial|download)$', ''
    if ($name -match '^Unconfirmed \d+') { $name = 'download' }
    @{ name = $name; mb = [Math]::Round($fi.Length / 1MB, 1); mbps = [Math]::Round($speed / 1MB, 1) }
  }
  foreach ($k in @($dlPrev.Keys)) { if (-not $seen[$k]) { $dlPrev.Remove($k) } }
  return @($list)
}

# --- network: is there a link, and how long does a ping take (async, read on the next state) ---
$net = @{ task = $null; ms = $null; fails = 0; at = [datetime]::MinValue }
function Get-Network {
  if ($net.task -and $net.task.IsCompleted) {
    $r = if (-not $net.task.IsFaulted) { $net.task.Result }
    if ($r -and $r.Status -eq 'Success') { $net.ms = [int]$r.RoundtripTime; $net.fails = 0 } else { $net.fails++; $net.ms = $null }
    $net.task = $null
  }
  if (-not $net.task -and ((Get-Date) - $net.at).TotalSeconds -ge 5) {
    $net.at = Get-Date; $net.task = (New-Object Net.NetworkInformation.Ping).SendPingAsync('1.1.1.1', 2000)
    $net.avail = [Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()   # ~10 ms, so checked with the ping, not every update
  }
  $up = $net.avail -and $net.fails -lt 2
  return @{ up = $up; ms = $net.ms }
}

# --- Bluetooth battery levels: a 3 s query, so it runs on its own thread every 10 minutes ---
$bt = @{ job = $null; ps = $null; at = [datetime]::MinValue; list = @() }
function Get-BtBattery {
  if ($bt.job -and $bt.job.IsCompleted) {
    try { $bt.list = @($bt.ps.EndInvoke($bt.job) | ForEach-Object { @{ name = $_.name; pct = $_.pct } }) } catch {}
    $bt.ps.Dispose(); $bt.job = $null
  }
  if (-not $bt.job -and ((Get-Date) - $bt.at).TotalMinutes -ge 10) {
    $bt.at = Get-Date
    $bt.ps = [PowerShell]::Create().AddScript({
      Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like 'BTH*' } | ForEach-Object {
        $v = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName '{104EA319-6EE2-4701-BD47-8DDBF425BBE5} 2' -ErrorAction SilentlyContinue).Data
        if ($null -ne $v -and "$v" -ne '') { [pscustomobject]@{ name = ($_.FriendlyName -replace '\s*(Hands-Free( AG)?|Avrcp Transport|Stereo)\s*$', ''); pct = [int]$v } }
      }
    })
    $bt.job = $bt.ps.BeginInvoke()
  }
  return @($bt.list)
}

# --- long builds and tests in your terminals: announced with pass/fail when they end ---
$builds = @{ running = @{}; done = New-Object Collections.ArrayList; at = [datetime]::MinValue; ignore = @{} }
function Get-Builds {
  $now = Get-Date
  if (($now - $builds.at).TotalSeconds -ge 5) {
    $builds.at = $now
    # a quick name check first; the slow command-line lookup only for processes not seen before
    $new = Get-Process -Name node, python, docker, cargo, go, dotnet, java, pytest, bun -ErrorAction SilentlyContinue |
      Where-Object { -not ($builds.running.ContainsKey($_.Id) -or $builds.ignore.ContainsKey($_.Id)) }
    $procs = foreach ($n in $new) { Get-CimInstance Win32_Process -Filter "ProcessId=$($n.Id)" -ErrorAction SilentlyContinue }
    foreach ($c in $procs) {
      $id = [int]$c.ProcessId
      if ($builds.running.ContainsKey($id) -or $builds.ignore.ContainsKey($id)) { continue }
      $label = Get-BuildLabel $c.CommandLine
      # commands Claude runs for itself are already on its own pill
      $par = Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$c.ParentProcessId)" -ErrorAction SilentlyContinue
      $gp = if ($par) { Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$par.ParentProcessId)" -ErrorAction SilentlyContinue }
      if (-not $label -or (@($par, $gp) | Where-Object { $_ -and $_.Name -match '^(claude|node)\.exe$' -and $_.CommandLine -match 'claude' })) { $builds.ignore[$id] = $true; continue }
      try { $p = [Diagnostics.Process]::GetProcessById($id); $null = $p.Handle } catch { continue }   # hold a handle so the exit code can be read later
      $builds.running[$id] = @{ label = $label; proc = $p; start = $c.CreationDate }
    }
  }
  foreach ($id in @($builds.running.Keys)) {
    $b = $builds.running[$id]
    if (-not $b.proc.HasExited) { continue }
    $secs = [int]($now - $b.start).TotalSeconds
    if ($secs -ge 20) { [void]$builds.done.Add(@{ label = $b.label; ok = ($b.proc.ExitCode -eq 0); secs = $secs; at = $now.ToString('o') }) }
    $b.proc.Dispose(); $builds.running.Remove($id)
  }
  foreach ($d in @($builds.done)) { if (($now - [datetime]$d.at).TotalSeconds -gt 60) { $builds.done.Remove($d) } }
  if ($builds.ignore.Count -gt 500) { $builds.ignore.Clear() }
  return @{ running = @($builds.running.Values | ForEach-Object { @{ label = $_.label; secs = [int]($now - $_.start).TotalSeconds } }); done = @($builds.done) }
}

# --- git state of each agent's project, refreshed every 30 s ---
$gitCache = @{}
function Get-GitInfo([string]$cwd, [int]$ttl = 30) {
  if (-not $cwd -or -not (Test-Path $cwd)) { return $null }
  $c = $gitCache[$cwd]
  if ($c -and ((Get-Date) - $c.at).TotalSeconds -lt $ttl) { return $c.info }
  $info = $null
  try {
    $out = @(& git -C $cwd status --porcelain=v1 -b 2>$null)
    if ($LASTEXITCODE -eq 0 -and $out.Count) {
      $branch = if ($out[0] -match '^## (No commits yet on )?([^.\s]+)') { $Matches[2] }
      $info = @{ branch = $branch; changed = $out.Count - 1 }
    }
  } catch {}
  $gitCache[$cwd] = @{ at = Get-Date; info = $info }
  return $info
}

# --- recent projects for "new session": the folders your Claude sessions ran in, newest first ---
$projects = @{ at = [datetime]::MinValue; list = @() }
function Get-Projects {
  if (((Get-Date) - $projects.at).TotalMinutes -lt 5) { return $projects.list }
  $projects.at = Get-Date
  $seen = @{}
  $projects.list = @(foreach ($d in Get-ChildItem "$HOME\.claude\projects" -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending) {
    $newest = Get-ChildItem $d.FullName -Filter *.jsonl -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $newest) { continue }
    $cwd = $null
    try { foreach ($ln in Get-Content $newest.FullName -TotalCount 20) { if ($ln -match '"cwd":"((?:[^"\\]|\\.)*)"') { $cwd = $Matches[1] -replace '\\\\', '\'; break } } } catch {}
    if (-not $cwd -or $seen[$cwd] -or (Split-Path -Leaf $cwd).StartsWith('.') -or -not (Test-Path $cwd)) { continue }   # skip tool work folders like .work
    $seen[$cwd] = $true
    @{ name = Split-Path -Leaf $cwd; path = $cwd; repo = Get-GitRepo $cwd }
    if ($seen.Count -ge 6) { break }
  })
  return $projects.list
}
$artColors = @{}
function Get-ArtColor($key) {
  if (-not $key) { return $null }
  if (-not $artColors.ContainsKey($key)) { $bytes = [DeskMedia]::Art($key); $artColors[$key] = if ($bytes) { Get-AccentColor $bytes } }
  return $artColors[$key]
}function Get-Media {
  if (-not $hasMedia) { return $null }
  $x = [DeskMedia]::Get()
  if (-not $x) { return $null }
  return @{ app = $x.App; title = $x.Title; artist = $x.Artist; playing = $x.Playing
            position = [Math]::Round($x.Position, 1); duration = [Math]::Round($x.Duration, 1); art = $x.Key; color = (Get-ArtColor $x.Key); album = $x.Album; at = (Get-Date).ToString('o') }
}

function Read-Config {
  $f = Join-Path $root 'config.json'
  if (Test-Path $f) { try { return Get-Content $f -Raw | ConvertFrom-Json } catch {} }
  return [pscustomobject]@{ icsUrl = ''; city = ''; lat = $null; lon = $null }
}

function Read-ClaudeSession([string]$file) {
  try { return Get-Content $file -Raw | ConvertFrom-Json } catch { return $null }
}

# The window an agent lives in: the nearest ancestor with a window (terminal, IDE),
# else a window whose title shows the session's name (background sessions viewed in a terminal).
function Find-AgentWindow([int]$id, [string]$title) {
  $cur = $id
  for ($i = 0; $i -lt 6; $i++) {
    $c = Get-CimInstance Win32_Process -Filter "ProcessId=$cur" -ErrorAction SilentlyContinue
    if (-not $c) { break }
    $p = Get-Process -Id $cur -ErrorAction SilentlyContinue
    if ($p -and $p.MainWindowHandle -ne 0 -and $c.Name -ne 'explorer.exe') { return [long]$p.MainWindowHandle }
    $cur = [int]$c.ParentProcessId
  }
  if ($title) {
    $w = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -like "*$title*" } | Select-Object -First 1
    if ($w) { return [long]$w.MainWindowHandle }
  }
  return 0
}

# open Antigravity CLI conversations: each holds a lock file in presence\ while open
function Get-AgyTranscripts {
  $dir = "$HOME\.gemini\antigravity-cli"
  $ids = foreach ($f in Get-ChildItem "$dir\presence" -Filter '*.lock' -ErrorAction SilentlyContinue) {
    try { $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'None'); $fs.Dispose() } catch { $f.BaseName }   # can't open it alone: someone holds it
  }
  @($ids | ForEach-Object { Get-Item "$dir\brain\$_\.system_generated\logs\transcript.jsonl" -ErrorAction SilentlyContinue } | Where-Object { $_ } | Sort-Object CreationTime)
}
# Codex session logs written since the oldest running Codex started (only those days' folders)
function Get-CodexTranscripts([datetime]$since) {
  $files = for ($day = $since.Date; $day -le (Get-Date).Date; $day = $day.AddDays(1)) {
    Get-ChildItem "$HOME\.codex\sessions\$($day.ToString('yyyy\\MM\\dd'))" -Filter 'rollout-*.jsonl' -ErrorAction SilentlyContinue
  }
  @($files | Where-Object { $_.LastWriteTime -ge $since } | Sort-Object CreationTime)
}
# re-reads a non-Claude transcript when it changes (at most every 3 s), and every 30 s anyway for its timeouts
function Update-OtherDetail($m) {
  $f = Get-Item $m.tr -ErrorAction SilentlyContinue; if (-not $f) { return }
  $age = if ($m.trAt) { ((Get-Date) - $m.trAt).TotalSeconds } else { 999 }
  if (($f.Length -eq $m.trLen -and $age -lt 30) -or $age -lt 3) { return }
  $m.trLen = $f.Length; $m.trAt = Get-Date
  $fs = [IO.File]::Open($m.tr, 'Open', 'Read', 'ReadWrite')
  try { [void]$fs.Seek([Math]::Max(0, $f.Length - 1MB), 'Begin'); $tail = (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Dispose() }
  $m.detail = if ($m.kind -eq 'Codex') { Read-CodexDetail $tail 10 } else { Read-AgyDetail $tail 10 }
  $m.activity = $m.detail.activity; $m.summary = $m.detail.summary
  # Antigravity keeps the folder in its prompt history, not the transcript
  if ($m.kind -eq 'Antigravity' -and -not $m.detail.cwd -and $m.tr -match '\\brain\\([^\\]+)\\') {
    $id = $Matches[1]
    $h = Get-Content "$HOME\.gemini\antigravity-cli\history.jsonl" -Tail 200 -ErrorAction SilentlyContinue | Where-Object { $_.Contains($id) } | Select-Object -Last 1
    if ($h) { try { $m.detail.cwd = ($h | ConvertFrom-Json).workspace } catch {} }
  }
}

function Get-Agents {
  $now = Get-Date
  $dt = ($now - $script:prevAt).TotalSeconds; $script:prevAt = $now
  $procs = Get-Process -Name claude, node, codex, t3, antigravity, agy -ErrorAction SilentlyContinue
  Update-Prompts
  $alive = @{}
  foreach ($p in $procs) {
    $alive[$p.Id] = $p
    if (-not $meta.ContainsKey($p.Id)) {
      $c = Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)" -ErrorAction SilentlyContinue
      $kind = if ($c) { Get-AgentKind $c.Name $c.ExecutablePath $c.CommandLine }
      $meta[$p.Id] = @{ kind = $kind; name = $p.ProcessName; parent = $(if ($c) { [int]$c.ParentProcessId }); hwnd = 0; hwndAt = [datetime]::MinValue }
    }
  }
  foreach ($id in @($meta.Keys)) { if (-not $alive.ContainsKey($id)) { $meta.Remove($id) } }

  # match Antigravity CLI and Codex sessions to their transcripts
  # shortcut: with several open at once they are paired by start order, which can mix two up; exact pairing would need each process's open files
  $top = @($alive.Keys | Where-Object { $meta[$_].kind -and -not ($meta[$_].parent -and $meta.ContainsKey($meta[$_].parent) -and $meta[$meta[$_].parent].kind -eq $meta[$_].kind) })
  foreach ($k in 'Antigravity', 'Codex') {
    $ps = @($top | Where-Object { $meta[$_].kind -eq $k -and ($k -eq 'Codex' -or $meta[$_].name -eq 'agy') } | ForEach-Object { $alive[$_] } | Sort-Object StartTime)
    if (-not $ps.Count) { continue }
    $trs = if ($k -eq 'Codex') { Get-CodexTranscripts $ps[0].StartTime } else { Get-AgyTranscripts }
    for ($i = 0; $i -lt $ps.Count; $i++) {
      $m = $meta[$ps[$i].Id]; $want = if ($i -lt $trs.Count) { $trs[$i].FullName }
      if ($m.tr -ne $want) { $m.tr = $want; $m.trLen = -1; $m.trAt = $null; $m.detail = $null; $m.activity = $null; $m.summary = $null }
    }
  }

  $cpuNow = @{}
  $list = foreach ($id in $alive.Keys) {
    $m = $meta[$id]
    if (-not $m.kind) { continue }
    # a wrapper and the agent it launches (node -> codex.exe) count once
    if ($meta.ContainsKey($m.parent) -and $meta[$m.parent].kind -eq $m.kind) { continue }
    $p = $alive[$id]
    $t = $p.TotalProcessorTime.TotalSeconds; $cpuNow[$id] = $t
    $cpu = if ($prevCpu.ContainsKey($id) -and $dt -gt 0) { [Math]::Round(($t - $prevCpu[$id]) / $dt * 100, 1) } else { 0 }
    $project = $null; $title = $null; $busy = $cpu -gt 5; $j = $null   # CPU is the only sign of work for agents without a status file; idle CLIs sit at ~2%
    # Claude Code publishes each session's folder, title and busy/idle state here
    $sf = "$HOME\.claude\sessions\$id.json"
    if ($m.kind -eq 'Claude Code' -and (Test-Path $sf)) {
      $j = Read-ClaudeSession $sf
      if ($j) {
        if ($j.cwd) { $project = Split-Path -Leaf $j.cwd }
        if ($j.name -and $j.name -notmatch '^([0-9a-f]{8}|user-\d+)$') { $title = $j.name }   # skip placeholder names
        if ($j.status) { $busy = $j.status -eq 'busy' }
      }
    }
    # Antigravity CLI and Codex: what they're doing comes from their transcripts
    $cwd = if ($j) { $j.cwd } else { $null }
    if ($m.kind -ne 'Claude Code' -and $m.tr) {
      Update-OtherDetail $m
      if ($m.detail) {
        if ($null -ne $m.detail.busy) { $busy = $m.detail.busy -or $cpu -gt 5 }
        if ($m.detail.cwd) { $cwd = $m.detail.cwd; $project = Split-Path -Leaf $cwd }
      }
    }
    if (-not $m.hwnd -and ($now - $m.hwndAt).TotalSeconds -gt 15) { $m.hwnd = Find-AgentWindow $id $title; $m.hwndAt = $now }
    if ($j -and $j.sessionId) { [void](Get-SessionActivity $m $j.sessionId) }
    $pr = if ($j -and $j.sessionId) { $hist.last[$j.sessionId] }
    $activity = if ($busy) { $m.activity }
    # waiting for you: it worked for a while and stopped; cleared when it's busy again or you bring its window up
    if ($busy) { if (-not $m.busySince) { $m.busySince = $now }; $m.waiting = $false }
    else {
      if ($m.busySince -and ($now - $m.busySince).TotalSeconds -ge 10) { $m.waiting = $true }
      $m.busySince = $null
      if ($m.waiting -and $m.hwnd -and [DeskNative]::Foreground() -eq $m.hwnd) { $m.waiting = $false }
    }
    [pscustomobject]@{
      id = $id; kind = $m.kind; project = $project; title = $title; cpu = $cpu; hwnd = $m.hwnd
      activity = $activity; waiting = [bool]($m.waiting -or $m.detail.approval); approval = $m.detail.approval; summary = $(if (-not $busy) { $m.summary } else { $null })
      git = $(if ($cwd) { Get-GitInfo $cwd $(if ($busy -or $m.waiting) { 30 } else { 300 }) } else { $null })   # idle ones rarely change: with many sessions, git would run all the time
      # details for the dashboard
      cwd = $cwd; workSince = $(if ($m.busySince) { $m.busySince.ToString('o') } else { $null })
      task = $(if ($pr) { $pr.text } else { $m.detail.task }); taskAt = $(if ($pr) { $pr.at } else { $m.detail.taskAt }); steps = @($m.detail.steps); model = $m.detail.model; context = [long]$m.detail.context
      tokens = $(if ($m.kind -ne 'Claude Code') { [long]$m.detail.tokens } elseif ($m.tr -and $usage.byFile) { [long]$usage.byFile[$m.tr] } else { 0 })
      lastAt = $(if ($m.tr -and (Test-Path $m.tr)) { (Get-Item $m.tr).LastWriteTime.ToString('o') } else { $null })
      status = $(if ($busy) { 'working' } else { 'idle' })
      since = $p.StartTime.ToString('o')
    }
  }
  $script:prevCpu = $cpuNow
  return @($list | Sort-Object since)
}

# GPU numbers from one nvidia-smi left running in loop mode: starting it for every update cost ~70 ms
$gpuArgs = '--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits -lms 1000'
Get-CimInstance Win32_Process -Filter "Name='nvidia-smi.exe'" | Where-Object { $_.CommandLine -like "*$gpuArgs*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }   # left over from a previous run
$gpu = @{ proc = $null; task = $null; val = $null; triedAt = [datetime]::MinValue }
function Get-Gpu {
  if (-not $gpu.proc -or $gpu.proc.HasExited) {
    if (((Get-Date) - $gpu.triedAt).TotalSeconds -lt 30) { return $gpu.val }   # no NVIDIA tools: don't retry every update
    $gpu.triedAt = Get-Date; $gpu.task = $null
    $psi = New-Object Diagnostics.ProcessStartInfo 'nvidia-smi', $gpuArgs
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.CreateNoWindow = $true
    try { $gpu.proc = [Diagnostics.Process]::Start($psi) } catch { $gpu.proc = $null; return $null }
  }
  # take every line printed since last time, keep the newest
  while ($true) {
    if (-not $gpu.task) { $gpu.task = $gpu.proc.StandardOutput.ReadLineAsync() }
    if (-not $gpu.task.IsCompleted) { break }
    $line = $gpu.task.Result; $gpu.task = $null
    if ($null -eq $line) { break }
    $v = $line -split ',\s*'
    if ($v.Count -ge 4) { $gpu.val = @{ util = [int]$v[0]; temp = [int]$v[1]; memUsed = [int]$v[2]; memTotal = [int]$v[3] } }
  }
  return $gpu.val
}

function Get-Calendar($cfg) {
  if (-not $cfg.icsUrl) { return @{ configured = $false; events = @() } }
  if (((Get-Date) - $cal.at).TotalMinutes -ge 10) {
    $cal.at = Get-Date
    try {
      $ics = (Invoke-WebRequest -Uri $cfg.icsUrl -UseBasicParsing -TimeoutSec 10).Content
      if ($ics -is [byte[]]) { $ics = [Text.Encoding]::UTF8.GetString($ics) }
      $cal.events = @(Read-Ics $ics (Get-Date).Date (Get-Date).Date.AddDays(31) | ForEach-Object {
        @{ start = $_.start.ToString('o'); end = $_.end.ToString('o'); allDay = $_.allDay; title = $_.title; join = $_.join } })
      $cal.error = $null
    } catch { $cal.error = 'Could not load the calendar link' }
  }
  return @{ configured = $true; events = $cal.events; error = $cal.error }
}

function Get-PendingPerms {
  $now = Get-Date
  # forget answered or abandoned prompts after 5 minutes
  foreach ($p in @($perms)) { if (($now - $p.at).TotalMinutes -gt 5) { $perms.Remove($p) } }
  return @($perms | Where-Object { -not $_.decision -and ($now - $_.at).TotalSeconds -lt 60 } |
    ForEach-Object { @{ id = $_.id; tool = $_.tool; detail = $_.detail; title = $_.title; project = $_.project; at = $_.at.ToString('o'); questions = $_.questions; plan = $_.plan } })
}

function Get-State {
  $cfg = Read-Config
  $total = $computer.TotalPhysicalMemory; $free = $computer.AvailablePhysicalMemory
  if ($script:focus -and (Get-Date) -gt $script:focus.endsAt.AddMinutes(1)) { $script:focus = $null }
  return @{
    time = (Get-Date).ToString('o')
    cpu = [Math]::Min(100, [Math]::Round($cpuCounter.NextValue()))
    ram = @{ usedGB = [Math]::Round(($total - $free) / 1GB, 1); totalGB = [Math]::Round($total / 1GB); pct = [Math]::Round(($total - $free) * 100 / $total) }
    gpu = Get-Gpu
    media = Get-Media
    privacy = Get-Privacy
    downloads = @(Get-Downloads)
    network = Get-Network
    bluetooth = @(Get-BtBattery)
    builds = Get-Builds
    projects = @(Get-Projects | ForEach-Object { $_.name })
    projectPaths = @(Get-Projects | ForEach-Object { "$($_.path)" })   # the island opens these in VS Code or Explorer
    projectRepos = @(Get-Projects | ForEach-Object { "$($_.repo)" })
    notifications = @(Get-Notes)
    usage = Get-Usage
    volume = [DeskNative]::GetVolume()
    agents = @(Get-Agents)
    permissions = @(Get-PendingPerms)
    focus = if ($script:focus) { @{ endsAt = $script:focus.endsAt.ToString('o'); minutes = $script:focus.minutes } } else { $null }
    calendar = ($calState = Get-Calendar $cfg)
    meeting = Get-Meeting $calState
    location = @{ city = $cfg.city; lat = $cfg.lat; lon = $cfg.lon }
  }
}

function New-Perm($req) {
  $body = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json
  $title = $null; $project = if ($body.cwd) { Split-Path -Leaf $body.cwd }
  foreach ($f in Get-ChildItem "$HOME\.claude\sessions\*.json" -ErrorAction SilentlyContinue) {
    $j = Read-ClaudeSession $f.FullName
    if ($j -and $j.sessionId -eq $body.session) { if ($j.name -notmatch '^([0-9a-f]{8}|user-\d+)$') { $title = $j.name }; break }
  }
  $max = if ($body.plan) { 6000 } else { 300 }   # a plan is read in full
  $detail = "$($body.detail)"; if ($detail.Length -gt $max) { $detail = $detail.Substring(0, $max) + '…' }
  $qs = $null; if ($body.tool -eq 'AskUserQuestion') { $qs = @($body.questions | Select-Object -First 4 | ForEach-Object { @{ question = "$($_.question)"; header = "$($_.header)"; multi = [bool]$_.multi; options = @($_.options | Select-Object -First 6 | ForEach-Object { "$_" }) } }) }
  # Claude Code can fire the hook again for a prompt still on screen: reuse that card, so every waiting hook gets the one answer
  $same = $perms | Where-Object { -not $_.decision -and $_.session -eq "$($body.session)" -and $_.tool -eq "$($body.tool)" -and $_.detail -eq $detail } | Select-Object -First 1
  if ($same) { $same.at = Get-Date; return @{ id = $same.id } }
  $p = @{ id = $script:nextPerm; session = "$($body.session)"; tool = "$($body.tool)"; detail = $detail; title = $title; project = $project; at = Get-Date; decision = $null; questions = $qs; answers = $null; plan = [bool]$body.plan }
  $script:nextPerm++
  [void]$perms.Add($p)
  $script:stateAt = [datetime]::MinValue   # show it on the next poll
  return @{ id = $p.id }
}

$types = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript'; '.css' = 'text/css'; '.svg' = 'image/svg+xml'; '.json' = 'application/json' }
while ($listener.IsListening) {
  Step-Trim
  $ctx = $listener.GetContext()
  $req = $ctx.Request; $res = $ctx.Response
  try {
    $path = $req.Url.AbsolutePath; $q = $req.QueryString; $out = $null
    $origin = $req.Headers['Origin']
    if ($path.StartsWith('/api/') -and $req.HttpMethod -eq 'POST' -and $origin -and $origin -ne 'http://localhost:47821') {
      # a web page you visit must never press DeskHub's buttons (above all, approve a permission)
      $res.StatusCode = 403; $out = @{ error = 'forbidden' }
    } elseif ($path -eq '/api/state') {
      if (((Get-Date) - $stateAt).TotalMilliseconds -gt 1200) { $state = Get-State | ConvertTo-Json -Depth 6 -Compress; $stateAt = Get-Date }
      $out = $state
    } elseif ($req.HttpMethod -ne 'POST' -and $path -notin '/api/permission', '/api/art', '/api/appicon' -and $path.StartsWith('/api/')) {
      $res.StatusCode = 405; $out = @{ error = 'use POST' }
    } elseif ($path -eq '/api/appicon') {
      $icon = if ($hasMedia) { [DeskNotes]::Icon($q['app']) }
      if ($icon) { $bytes = $icon; $res.ContentType = 'image/png' } else { $res.StatusCode = 404; $bytes = [byte[]]@() }
      $res.Headers.Add('Cache-Control', 'max-age=86400')
      $res.OutputStream.Write($bytes, 0, $bytes.Length); continue
    } elseif ($path -eq '/api/newsession') {
      $pr = @(Get-Projects); $i = -1
      $ok = [int]::TryParse($q['i'], [ref]$i) -and $i -ge 0 -and $i -lt $pr.Count -and (-not $q['repo'] -or $pr[$i].repo -eq $q['repo'])   # the list may have changed since the island read it
      $task = (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd().Trim()   # optional: the first thing to ask
      if ($ok -and $task) { Start-Process wt.exe -ArgumentList @('-d', "`"$($pr[$i].path)`"", 'powershell', '-NoLogo', '-NoExit', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', (Get-ClaudeCommand $task)) }
      elseif ($ok) { Start-Process wt.exe -ArgumentList @('-d', "`"$($pr[$i].path)`"", 'cmd', '/k', 'claude') }
      $out = @{ ok = $ok }
    } elseif ($path -eq '/api/openapp') {      # only an app id taken from a notification we listed, never one from the request
      $n = @($script:notes) | Where-Object { [string]$_.Id -eq $q['id'] } | Select-Object -First 1
      $ok = [bool]($n -and $n.AppId -match '^[\w.\-]+(![\w.\-]+)?$')
      if ($ok) { Start-Process explorer.exe "shell:AppsFolder\$($n.AppId)" }
      $out = @{ ok = $ok }
    } elseif ($path -eq '/api/art') {      $art = if ($hasMedia) { [DeskMedia]::Art($q['k']) }
      if ($art) { $bytes = $art; $res.ContentType = $(if ($art[0] -eq 0x89) { 'image/png' } else { 'image/jpeg' }) }
      else { $res.StatusCode = 404; $bytes = [byte[]]@() }
      $res.Headers.Add('Cache-Control', 'max-age=3600')
      $res.OutputStream.Write($bytes, 0, $bytes.Length); continue
    } elseif ($path -eq '/api/media') {
      $key = $q['key']
      # the shown app first (YouTube in Chrome too); media keys if it doesn't answer
      $ok = $hasMedia -and [DeskMedia]::Control($key)
      if (-not $ok) { $vk = @{ play = 0xB3; next = 0xB0; prev = 0xB1 }[$key]; if ($vk) { [DeskNative]::MediaKey([byte]$vk); $ok = $true } }
      $stateAt = [datetime]::MinValue; $out = @{ ok = $ok }
    } elseif ($path -eq '/api/volume') {
      [DeskNative]::SetVolume([int]$q['v']); $stateAt = [datetime]::MinValue; $out = @{ ok = $true }
    } elseif ($path -eq '/api/convo') {
      # one session's chat, re-read only when its transcript grew
      $m = $meta[[int]$q['id']]
      if ($m -and $m.tr -and (Test-Path $m.tr)) {
        $len = (Get-Item $m.tr).Length
        if ($len -ne $m.convoLen) {
          $fs = [IO.File]::Open($m.tr, 'Open', 'Read', 'ReadWrite')
          try { [void]$fs.Seek([Math]::Max(0, $len - 768KB), 'Begin'); $tx = (New-Object IO.StreamReader($fs)).ReadToEnd(); $m.convo = if ($m.kind -eq 'Claude Code') { @(Read-Conversation $tx 40) } else { @(Read-OtherConversation $tx $m.kind 40) }; $m.convoLen = $len } finally { $fs.Dispose() }
        }
        $out = @{ ok = $true; lines = @($m.convo) }
      } else { $out = @{ ok = $false; lines = @() } }
    } elseif ($path -eq '/api/focus') {
      $a = @(Get-Agents) | Where-Object { $_.id -eq [int]$q['id'] }
      $out = @{ ok = [bool]($a -and $a.hwnd -and [DeskNative]::Focus($a.hwnd)) }
    } elseif ($path -eq '/api/timer') {
      $min = [int]$q['min']
      $focus = if ($min -gt 0) { @{ endsAt = (Get-Date).AddMinutes($min); minutes = $min } } else { $null }
      $stateAt = [datetime]::MinValue; $out = @{ ok = $true }
    } elseif ($path -eq '/api/permission' -and $req.HttpMethod -eq 'POST') {
      $out = New-Perm $req
    } elseif ($path -eq '/api/permission') {
      $p = $perms | Where-Object { $_.id -eq [int]$q['id'] }
      $out = @{ decision = $(if ($p) { $p.decision }); answers = $(if ($p) { $p.answers }) }
    } elseif ($path -eq '/api/decide') {
      $p = $perms | Where-Object { $_.id -eq [int]$q['id'] }
      $d = $q['d']
      if ($p -and -not $p.decision -and $d -in 'allow', 'deny', 'expire') { $p.decision = $d }
      elseif ($p -and -not $p.decision -and $d -eq 'answer' -and $p.questions) {   # the body holds the option numbers picked, one list per question
        $pick = try { (New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)).ReadToEnd() | ConvertFrom-Json } catch { $null }
        $a = Get-AskAnswers $p.questions $pick; if ($a) { $p.answers = $a; $p.decision = 'answer' } else { $p = $null }
      }
      $stateAt = [datetime]::MinValue; $out = @{ ok = [bool]$p }
    } elseif ($path.StartsWith('/api/')) {
      $res.StatusCode = 404; $out = @{ error = 'not found' }
    }

    if ($null -ne $out) {
      if ($out -isnot [string]) { $out = $out | ConvertTo-Json -Depth 6 -Compress }
      $bytes = [Text.Encoding]::UTF8.GetBytes($out); $res.ContentType = 'application/json'
    } else {
      if ($path -eq '/') { $path = '/dashboard.html' }
      $file = [IO.Path]::GetFullPath((Join-Path $www $path.TrimStart('/')))
      # only files inside www/ are served
      if (-not $file.StartsWith($www + '\', 'OrdinalIgnoreCase') -or -not (Test-Path $file -PathType Leaf)) { $res.StatusCode = 404; $bytes = [byte[]]@() }
      else { $bytes = [IO.File]::ReadAllBytes($file); $res.ContentType = $types[[IO.Path]::GetExtension($file)] }
    }
    $res.Headers.Add('Cache-Control', 'no-store')
    $res.OutputStream.Write($bytes, 0, $bytes.Length)
  } catch { Add-Content (Join-Path $env:TEMP 'deskhub-server.log') "$(Get-Date -f s) $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; try { $res.StatusCode = 500 } catch {} }
  finally { $res.Close() }
}
