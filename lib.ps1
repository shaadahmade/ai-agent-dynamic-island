# Pure helpers shared by the collector and the self-test.

function Get-AgentKind([string]$name, [string]$path, [string]$cmd) {
  $n = $name.ToLower()
  # helper processes of an agent (daemon, terminal host, MCP server) are not sessions
  if ($cmd -match ' daemon run| daemon pid-update-loop|--bg-pty-host| mcp( |$)') { return $null }
  # claude.exe is also the Claude desktop app; only its CLI counts as an agent
  if ($n -eq 'claude.exe' -and $path -notmatch 'AnthropicClaude|WindowsApps') { return 'Claude Code' }
  if ($n -eq 'node.exe' -and $cmd -match '@anthropic-ai[\\/]claude-code') { return 'Claude Code' }
  if ($n -eq 'codex.exe' -or ($n -eq 'node.exe' -and $cmd -match '@openai[\\/]codex')) { return 'Codex' }
  if ($n -eq 'node.exe' -and $cmd -match '@google[\\/]gemini-cli') { return 'Gemini CLI' }
  # Antigravity is an Electron app: only its main window process, not its renderer/GPU/utility helpers
  if ($n -eq 'agy.exe' -and $cmd -notmatch ' daemon') { return 'Antigravity' }   # the Antigravity CLI
  if ($n -eq 'antigravity.exe' -and $cmd -notmatch '--type=') { return 'Antigravity' }
  if ($n -eq 't3.exe' -and $cmd -notmatch '__service-launcher| serve( |$)') { return 'T3 Code' }   # the background service runs all the time; its agents show as themselves
  return $null
}

# shortcut: TZID offsets are treated as local time, and only DAILY/WEEKLY repeats are expanded (MONTHLY/YEARLY show their first date only); use a full iCal parser if those matter
function Read-Ics([string]$text, [datetime]$from, [datetime]$to) {
  $text = $text -replace "`r?`n[ `t]", ''          # unfold continuation lines
  $blocks = @(($text -split 'BEGIN:VEVENT') | Select-Object -Skip 1)
  # single occurrences that were moved or edited come as their own event; the repeat must skip that date
  $moved = @{}
  foreach ($blk in $blocks) {
    if ($blk -match '(?m)^RECURRENCE-ID[^:\r\n]*:(\d{8})') { $rid = $Matches[1]; if ($blk -match '(?m)^UID:(.*)$') { $moved["$($Matches[1].Trim())|$rid"] = $true } }
  }
  $out = @()
  foreach ($blk in $blocks) {
    if ($blk -notmatch '(?m)^DTSTART[^:\r\n]*:(\d{8})(T(\d{6})(Z)?)?') { continue }
    $ymd = $Matches[1]; $hms = $Matches[3]; $utc = [bool]$Matches[4]
    $allDay = -not $hms
    if ($allDay) { $start = [datetime]::ParseExact($ymd, 'yyyyMMdd', $null) }
    else {
      $start = [datetime]::ParseExact($ymd + $hms, 'yyyyMMddHHmmss', $null)
      if ($utc) { $start = [datetime]::SpecifyKind($start, 'Utc').ToLocalTime() }
    }
    # how long it lasts, from DTEND or DURATION; a timed event with neither counts as 30 minutes
    $len = if ($allDay) { [TimeSpan]::FromDays(1) } else { [TimeSpan]::FromMinutes(30) }
    if ($blk -match '(?m)^DTEND[^:\r\n]*:(\d{8})(T(\d{6})(Z)?)?') {
      $endAt = if ($Matches[3]) { [datetime]::ParseExact($Matches[1] + $Matches[3], 'yyyyMMddHHmmss', $null) } else { [datetime]::ParseExact($Matches[1], 'yyyyMMdd', $null) }
      if ($Matches[4]) { $endAt = [datetime]::SpecifyKind($endAt, 'Utc').ToLocalTime() }
      if ($endAt -gt $start) { $len = $endAt - $start }
    } elseif ($blk -match '(?m)^DURATION:P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?') {
      $len = New-TimeSpan -Days (7 * [int]$Matches[1] + [int]$Matches[2]) -Hours ([int]$Matches[3]) -Minutes ([int]$Matches[4])
    }
    $title = if ($blk -match '(?m)^SUMMARY[^:\r\n]*:(.*)$') { $Matches[1].Trim() -replace '\\,', ',' -replace '\\;', ';' -replace '\\n', ' ' } else { '(no title)' }
    # a video-call link anywhere in the event (location, description, conference data)
    $join = if ($blk -match '(https://(meet\.google\.com|[\w.-]*zoom\.us|teams\.microsoft\.com|teams\.live\.com)/[^\s"<>\\]+)') { $Matches[1] }
    $starts = @($start)
    if ($blk -match '(?m)^RRULE:(.*)$' -and $Matches[1] -match 'FREQ=(DAILY|WEEKLY)') {
      $rule = @{}; foreach ($kv in ($blk | Select-String '(?m)^RRULE:(.*)$').Matches[0].Groups[1].Value.Trim() -split ';') { $p = $kv -split '=', 2; $rule[$p[0]] = $p[1] }
      $every = if ($rule.INTERVAL) { [int]$rule.INTERVAL } else { 1 }
      $last = $to
      if ($rule.UNTIL -match '^(\d{8})(T(\d{6})(Z)?)?') {
        $last = if ($Matches[3]) { [datetime]::ParseExact($Matches[1] + $Matches[3], 'yyyyMMddHHmmss', $null) } else { [datetime]::ParseExact($Matches[1], 'yyyyMMdd', $null).AddDays(1).AddTicks(-1) }
        if ($Matches[4]) { $last = [datetime]::SpecifyKind($last, 'Utc').ToLocalTime() }
        if ($last -gt $to) { $last = $to }
      }
      $codes = @{ SU = 0; MO = 1; TU = 2; WE = 3; TH = 4; FR = 5; SA = 6 }
      $days = if ($rule.BYDAY) { @($rule.BYDAY -split ',' | ForEach-Object { $codes[($_ -replace '^[+-]?\d+', '')] }) } else { @([int]$start.DayOfWeek) }
      $skip = @{}; foreach ($m in [regex]::Matches($blk, '(?m)^EXDATE[^:\r\n]*:(.*)$')) { foreach ($v in $m.Groups[1].Value -split ',') { $skip[$v.Trim().Substring(0, 8)] = $true } }
      $uid = if ($blk -match '(?m)^UID:(.*)$') { $Matches[1].Trim() }
      $week0 = $start.Date.AddDays(-[int]$start.DayOfWeek)
      $starts = @(); $n = 0
      # walk day by day from the first date: COUNT and INTERVAL both need to know every earlier occurrence
      for ($day = $start.Date; $day.Add($start.TimeOfDay) -le $last; $day = $day.AddDays(1)) {
        $hit = if ($rule.FREQ -eq 'DAILY') { (($day - $start.Date).Days % $every) -eq 0 }
               else { ([int]$day.DayOfWeek -in $days) -and ((([int](($day.AddDays(-[int]$day.DayOfWeek) - $week0).Days / 7)) % $every) -eq 0) }
        if (-not $hit) { continue }
        if ($rule['COUNT'] -and ++$n -gt [int]$rule['COUNT']) { break }   # ['COUNT'], not .COUNT: that is the table's own size when the key is missing
        $key = $day.ToString('yyyyMMdd')
        if ($skip[$key] -or $moved["$uid|$key"]) { continue }
        $starts += $day.Add($start.TimeOfDay)
      }
    }
    foreach ($s in $starts) {
      if ($s -lt $from -or $s -ge $to) { continue }
      $out += [pscustomobject]@{ start = $s; end = $s + $len; allDay = $allDay; title = $title; join = $join }
    }
  }
  return @($out | Sort-Object start)
}

# One line saying what an agent is doing, from a tool call in its transcript.
function Get-ActivityText([string]$tool, $in) {
  $leaf = if ($in.file_path) { Split-Path -Leaf $in.file_path } elseif ($in.notebook_path) { Split-Path -Leaf $in.notebook_path }
  $text = switch -Regex ($tool) {
    '^(Edit|MultiEdit|NotebookEdit)$' { "Editing $leaf"; break }
    '^Write$' { "Writing $leaf"; break }
    '^Read$' { "Reading $leaf"; break }
    '^(Bash|PowerShell)$' { if ($in.description) { "Running: $($in.description)" } else { "Running $($in.command)" }; break }
    '^Grep$' { "Searching for $($in.pattern)"; break }
    '^Glob$' { "Finding $($in.pattern)"; break }
    '^WebSearch$' { 'Searching the web'; break }
    '^WebFetch$' { "Reading $(try { ([uri]$in.url).Host } catch { 'a web page' })"; break }
    '^(Agent|Task)$' { 'Working with a helper agent'; break }
    '^Task(Create|Update|List|Get)$' { 'Updating its task list'; break }
    '^AskUserQuestion$' { 'Asking you a question'; break }
    '^mcp__([^_]+(?:_[^_]+)*)__(.+)$' { "Using $($Matches[2] -replace '_', ' ')"; break }
    default { "Using $tool" }
  }
  $text = ($text -replace '\s+', ' ').Trim()
  if ($text.Length -gt 48) { $text = $text.Substring(0, 47) + '…' }
  return $text
}

# What the agent is doing now, from the end of its transcript (JSON lines).
function Read-LastActivity([string]$tail) {
  $lines = $tail -split "`n"
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    $l = $lines[$i]
    if ($l -notmatch '^\{.*"type":"(assistant|user)"') { continue }
    try { $j = $l | ConvertFrom-Json } catch { continue }   # first line of a tail may be cut
    if ($j.type -eq 'user') { return 'Thinking' }           # tool results went back; the model is working on them
    if ($j.type -ne 'assistant') { continue }
    $parts = @($j.message.content)
    $tool = $parts | Where-Object type -eq 'tool_use' | Select-Object -Last 1
    if ($tool) { return Get-ActivityText $tool.name $tool.input }
    if ($parts | Where-Object type -eq 'text') { return 'Writing a reply' }
    return 'Thinking'
  }
  return $null
}

# Details of a Claude session from the end of its transcript, newest first, stopping early:
# what you last asked, its last few steps with times, the model and how full the context is.
# --- other agents' transcripts, read into the same shape as Read-SessionDetail, plus:
#     activity (what it's doing now), summary (its last words), busy ($true/$false, $null if unknown), cwd, tokens (today)
function Format-Step([string]$text) { $t = ($text -replace '\s+', ' ').Trim(); if ($t.Length -gt 48) { $t.Substring(0, 47) + '…' } else { $t } }
function Get-FirstLine([string]$t, [int]$max = 160) {
  $f = "$t" -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1
  if (-not $f) { return $null }
  $f = $f.Trim(); if ($f.Length -gt $max) { $f.Substring(0, $max - 1) + '…' } else { $f }
}
function Get-Leaf([string]$p) { ("$p".Trim() -split '[\\/]')[-1] }

# The end of a Claude conversation as chat lines, oldest first: @{ who = you|claude|tool; text; at }
function Read-Conversation([string]$tail, [int]$max = 40) {
  $out = New-Object Collections.ArrayList
  foreach ($l in $tail -split "`n") {
    if ($l -notmatch '^\{.*"type":"(user|assistant)"' -or $l -match '"tool_result"') { continue }   # tool output is long and not part of the chat
    try { $j = $l | ConvertFrom-Json } catch { continue }   # the first line of a tail may be cut
    if ($j.isMeta -or $j.isSidechain -or $j.isCompactSummary) { continue }   # the summary written when a long chat is compacted isn't something you typed
    $c = $j.message.content; $at = "$($j.timestamp)"
    if ($j.type -eq 'user') {
      $t = if ($c -is [string]) { $c } else { @($c | Where-Object type -eq 'text' | ForEach-Object text) -join "`n" }
      if ($t -and $t.Trim() -notmatch '^<') { [void]$out.Add(@{ who = 'you'; text = $t.Trim(); at = $at }) }   # <command-...> and reminders aren't typed by you
    } else {
      foreach ($x in @($c)) {
        if ($x.type -eq 'text' -and "$($x.text)".Trim()) { [void]$out.Add(@{ who = 'claude'; text = $x.text.Trim(); at = $at }) }
        elseif ($x.type -eq 'tool_use') { [void]$out.Add(@{ who = 'tool'; text = (Get-ActivityText $x.name $x.input); at = $at }) }
      }
    }
  }
  @($out | Select-Object -Last $max)
}
function Read-OtherConversation([string]$tail, [string]$kind, [int]$max = 40) {
  $out = New-Object Collections.ArrayList
  foreach ($l in $tail -split "`n") {
    if (-not $l.StartsWith('{')) { continue }
    try { $j = $l | ConvertFrom-Json } catch { continue }   # the first line of a tail may be cut
    if ($kind -eq 'Codex') {
      $p = $j.payload; $at = "$($j.timestamp)"; if (-not $p) { continue }
      if ($j.type -eq 'response_item' -and $p.type -eq 'message' -and $p.role -in 'user', 'assistant') {   # developer messages are its instructions
        $t = (@($p.content | ForEach-Object { $_.text }) -join "`n").Trim()
        if ($t -and -not $t.StartsWith('<')) { [void]$out.Add(@{ who = $(if ($p.role -eq 'user') { 'you' } else { 'agent' }); text = $t; at = $at }) }   # <environment_context> and the like aren't typed by you
      }
      elseif ($j.type -eq 'response_item' -and $p.type -in 'function_call', 'local_shell_call', 'custom_tool_call', 'web_search_call') { $s = (Read-CodexDetail $l 1).steps; if ($s) { [void]$out.Add(@{ who = 'tool'; text = $s[0].text; at = $at }) } }
    } else {
      $at = "$($j.created_at)"
      if ($j.type -eq 'USER_INPUT') { $c = "$($j.content)"; if ($c -match '(?s)<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>') { $c = $Matches[1] }; if ($c.Trim()) { [void]$out.Add(@{ who = 'you'; text = $c.Trim(); at = $at }) } }
      elseif ($j.type -eq 'PLANNER_RESPONSE') { if ("$($j.content)".Trim()) { [void]$out.Add(@{ who = 'agent'; text = "$($j.content)".Trim(); at = $at }) } }
      elseif ($t = Get-AgyStepText $j) { [void]$out.Add(@{ who = 'tool'; text = $t; at = $at }) }
    }
  }
  @($out | Select-Object -Last $max)
}
# an agent's markdown answer as plain text for the island: no bold marks, code ticks, table rules or bars; bullets as dots
function ConvertTo-PlainText([string]$md, [int]$max = 700) {
  $t = $md -replace '\*\*|__|`', ''
  $t = $t -replace '(?m)^[ \t]*\|?[ \t]*:?-{2,}[-:| \t]*\|?[ \t]*$', ''      # table separator rows ([ \t], not \s: \s would eat the line break)
  $t = $t -replace '(?m)^[ \t]*[-*][ \t]+', ([string][char]0x2022 + ' ')
  $t = $t -replace '(?m)^[ \t]*\|[ \t]*|[ \t]*\|[ \t]*$', '' -replace '[ \t]*\|[ \t]*', '  '
  $t = ($t -replace '(\r?\n){2,}', "`n").Trim()
  if ($t.Length -gt $max) { $t = $t.Substring(0, $max - 1) + [char]0x2026 }
  $t
}
# Antigravity CLI: brain\<conversation>\.system_generated\logs\transcript.jsonl, one step per line
# ({step_index, type, status, created_at, model, input_tokens, output_tokens, content, ...})
function Get-AgyStepText($j) {
  # a tool step's details: its first plain text field besides the bookkeeping ones
  $arg = $null
  foreach ($p in $j.PSObject.Properties) {
    if ($p.Name -in 'step_index', 'source', 'type', 'status', 'created_at', 'model' -or $p.Name -like '*token*') { continue }
    if ($p.Value -is [string] -and $p.Value.Trim()) { $arg = Get-FirstLine ($p.Value -replace '<[^>]+>', '') 80; break }
  }
  $what = switch -Regex ($j.type) {
    '^(RUN_COMMAND|SHELL_EXEC|SEND_COMMAND_INPUT)$' { "Running $arg"; break }
    '^(CODE_ACTION|FILE_CHANGE|PROPOSE_CODE|WRITE_BLOB|EDIT_NOTEBOOK)$' { "Editing $(Get-Leaf $arg)"; break }
    '^(VIEW_FILE|VIEW_FILE_OUTLINE|VIEW_CODE_ITEM|VIEW_CONTENT_CHUNK|READ_NOTEBOOK|READ_RESOURCE|READ_TERMINAL)$' { "Reading $(Get-Leaf $arg)"; break }
    '^(GREP_SEARCH|FIND|CODE_SEARCH|INTERNAL_SEARCH|FIND_ALL_REFERENCES|LIST_DIRECTORY|TOOL_SEARCH)$' { "Searching $arg"; break }
    '^SEARCH_WEB$' { 'Searching the web'; break }
    '^READ_URL_CONTENT$' { 'Reading a web page'; break }
    '^(INVOKE_SUBAGENT|BROWSER_SUBAGENT)$' { 'Working with a helper agent'; break }
    '^(BROWSER_|OPEN_BROWSER_URL|CLICK_BROWSER_PIXEL|CAPTURE_BROWSER|EXECUTE_BROWSER|LIST_BROWSER|READ_BROWSER)' { 'Using the browser'; break }
    '^(MCP_TOOL|AGENCY_TOOL_CALL)$' { "Using $arg"; break }
    '^GIT_COMMIT$' { 'Committing to git'; break }
    '^ASK_QUESTION$' { 'Asking you a question'; break }
    default { $null }   # bookkeeping (checkpoints, memory, system notes) is not shown
  }
  if ($what) { Format-Step $what }
}
function Read-AgyDetail([string]$text, [int]$maxSteps = 10) {
  $r = @{ task = $null; taskAt = $null; steps = @(); model = $null; context = 0; summary = $null; activity = $null; busy = $null; cwd = $null; tokens = 0L; approval = $null }
  $steps = New-Object Collections.ArrayList; $last = $null; $today = (Get-Date).Date
  foreach ($l in $text -split "`n") {
    if (-not $l.StartsWith('{')) { continue }
    try { $j = $l | ConvertFrom-Json } catch { continue }   # the first line of a tail may be cut
    $at = if ($j.created_at) { try { ([datetime]$j.created_at).ToLocalTime() } catch { $null } }
    if ($at -and $at -ge $today) { $r.tokens += [long]$j.input_tokens + [long]$j.output_tokens }
    $last = $j
    if ($j.type -eq 'USER_INPUT') {
      $c = "$($j.content)"; if ($c -match '(?s)<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>') { $c = $Matches[1] }
      if ($c.Trim()) { $r.task = Get-FirstLine $c; $r.taskAt = if ($at) { $at.ToString('o') } }
    } elseif ($j.type -eq 'PLANNER_RESPONSE') {
      if ($j.model) { $r.model = $j.model; $r.context = [long]$j.input_tokens + [long]$j.cache_read_tokens }
      if ("$($j.content)".Trim()) { $r.summary = Get-FirstLine ($j.content -replace '[#*`]', '') }
    } elseif ($t = Get-AgyStepText $j) {
      [void]$steps.Insert(0, @{ text = $t; at = $(if ($at) { $at.ToString('o') }) })
    }
  }
  $r.steps = @($steps | Select-Object -First $maxSteps)
  if ($last) {
    $lastAt = try { ([datetime]$last.created_at).ToLocalTime() } catch { Get-Date }
    $active = $last.status -in 'RUNNING', 'GENERATING', 'PENDING', 'QUEUED'
    # anything but a finished reply means the model still has the turn; a turn quiet for 5 minutes was dropped
    $r.busy = $active -or ($last.status -ne 'WAITING' -and $last.type -ne 'PLANNER_RESPONSE' -and ((Get-Date) - $lastAt).TotalMinutes -lt 5)
    if ($last.status -eq 'WAITING') { $r.summary = 'Waiting for your approval'; $r.approval = if ($t = Get-AgyStepText $last) { $t } else { 'Go on with the next step' } }
    if ($r.busy) { $r.activity = if ($r.steps.Count -and $last.type -ne 'USER_INPUT') { $r.steps[0].text } else { $null } }
  }
  return $r
}

# Codex: sessions\yyyy\MM\dd\rollout-*.jsonl, lines of {timestamp, type, payload}
function Get-CodexCommand($a) {
  $c = if ($a.command) { $a.command } elseif ($a.cmd) { $a.cmd } else { $null }
  if ($c -is [array]) {
    # ["bash","-lc","npm test"] or ["powershell","-Command","..."]: the script is the last part
    if ($c.Count -ge 3 -and $c[0] -match '(bash|sh|zsh|powershell|pwsh|cmd)(\.exe)?$') { $c = $c[-1] } else { $c = $c -join ' ' }
  }
  "$c"
}
function Read-CodexDetail([string]$text, [int]$maxSteps = 10) {
  $r = @{ task = $null; taskAt = $null; steps = @(); model = $null; context = 0; summary = $null; activity = $null; busy = $null; cwd = $null; tokens = 0L }
  $steps = New-Object Collections.ArrayList; $today = (Get-Date).Date
  foreach ($l in $text -split "`n") {
    if (-not $l.StartsWith('{')) { continue }
    try { $j = $l | ConvertFrom-Json } catch { continue }
    $p = $j.payload; if (-not $p) { continue }
    $at = if ($j.timestamp) { try { ([datetime]$j.timestamp).ToLocalTime() } catch { $null } }
    $atS = if ($at) { $at.ToString('o') }
    $step = $null
    switch ($j.type) {
      'session_meta' { if ($p.cwd) { $r.cwd = $p.cwd } }
      'turn_context' { if ($p.cwd) { $r.cwd = $p.cwd }; if ($p.model) { $r.model = $p.model } }
      'event_msg' {
        switch ($p.type) {
          'user_message' { $t = "$($p.message)".Trim(); if ($t -and -not $t.StartsWith('<')) { $r.task = Get-FirstLine $t; $r.taskAt = $atS } }
          'agent_message' { if ("$($p.message)".Trim()) { $r.summary = Get-FirstLine ($p.message -replace '[#*`]', '') } }
          'token_count' {
            $u = $p.info.last_token_usage
            if ($u) { $r.context = [long]$u.input_tokens; if ($at -and $at -ge $today) { $r.tokens += [long]$u.input_tokens + [long]$u.output_tokens } }
          }
          'task_started' { $r.busy = $true }
          { $_ -in 'task_complete', 'turn_aborted' } { $r.busy = $false }
        }
      }
      'response_item' {
        switch ($p.type) {
          'function_call' {
            $a = try { $p.arguments | ConvertFrom-Json } catch { $null }
            $cmd = if ($a) { Get-CodexCommand $a }
            $step = if ($cmd) { "Running $cmd" } else { "Using $($p.name -replace '_', ' ')" }
          }
          'local_shell_call' { $step = "Running $(Get-CodexCommand $p.action)" }
          'custom_tool_call' {
            $step = if ("$($p.input)" -match '\*\*\* (Update|Add|Delete) File: (.+)') { "Editing $(Get-Leaf $Matches[2])" } else { "Using $($p.name -replace '_', ' ')" }
          }
          'web_search_call' { $step = 'Searching the web' }
          'message' {
            $t = (@($p.content | ForEach-Object { $_.text }) -join ' ').Trim()
            if ($t -and -not $t.StartsWith('<')) { if ($p.role -eq 'user') { $r.task = Get-FirstLine $t; $r.taskAt = $atS } elseif ($p.role -eq 'assistant') { $r.summary = Get-FirstLine ($t -replace '[#*`]', '') } }
          }
        }
      }
    }
    if ($step) { [void]$steps.Insert(0, @{ text = Format-Step $step; at = $atS }) }
  }
  $r.steps = @($steps | Select-Object -First $maxSteps)
  if ($r.busy -and $r.steps.Count) { $r.activity = $r.steps[0].text }
  return $r
}

function Read-SessionDetail([string]$tail, [int]$maxSteps = 6) {
  $lines = $tail -split "`n"
  $steps = New-Object Collections.ArrayList; $task = $null; $taskAt = $null; $model = $null; $context = 0
  for ($i = $lines.Count - 1; $i -ge 0 -and -not ($task -and $model -and $steps.Count -ge $maxSteps); $i--) {
    $l = $lines[$i]
    if ($l -notmatch '^\{.*"type":"(assistant|user)"') { continue }
    $isUser = $Matches[1] -eq 'user'
    if ($isUser -and ($task -or $l.Contains('"tool_result"') -or $l.Contains('"isMeta":true'))) { continue }
    if (-not $isUser -and $model -and ($steps.Count -ge $maxSteps -or -not $l.Contains('"tool_use"'))) { continue }
    try { $j = $l | ConvertFrom-Json } catch { continue }   # the first line of a tail may be cut
    $at = if ($j.timestamp) { ([datetime]$j.timestamp).ToLocalTime().ToString('o') }
    if ($isUser) {
      $c = $j.message.content
      $text = if ($c -is [string]) { $c } else { (@($c) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n" }
      $text = "$text".Trim()
      if (-not $text -or $text.StartsWith('<')) { continue }   # slash commands and system notes, not something you typed
      $first = ($text -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1).Trim()
      $task = if ($first.Length -gt 160) { $first.Substring(0, 159) + '…' } else { $first }; $taskAt = $at
      continue
    }
    if (-not $model -and $j.message.model -and $j.message.model -ne '<synthetic>') {
      $model = $j.message.model; $u = $j.message.usage
      if ($u) { $context = [long]$u.input_tokens + [long]$u.cache_creation_input_tokens + [long]$u.cache_read_input_tokens }
    }
    foreach ($t in @(@($j.message.content) | Where-Object { $_.type -eq 'tool_use' })) {
      if ($steps.Count -lt $maxSteps) { [void]$steps.Add(@{ text = Get-ActivityText $t.name $t.input; at = $at }) }
    }
  }
  return @{ task = $task; taskAt = $taskAt; steps = @($steps); model = $model; context = $context }
}
# Token use of one transcript line: @{ id; tokens; at } or $null. A reply spans several lines with one request id.
function Measure-UsageLine([string]$line) {
  if ($line -notmatch '"type":"assistant"' -or $line -notmatch '"requestId":"([^"]+)"') { return $null }
  $id = $Matches[1]
  if ($line -notmatch '"usage":\{"input_tokens":(\d+),"cache_creation_input_tokens":(\d+),"cache_read_input_tokens":\d+,"output_tokens":(\d+)') { return $null }
  $tokens = [long]$Matches[1] + [long]$Matches[2] + [long]$Matches[3]   # cache reads left out: they are cheap and would swamp the count
  $at = if ($line -match '"timestamp":"([^"]+)"') { ([datetime]$Matches[1]).ToLocalTime() }
  return @{ id = $id; tokens = $tokens; at = $at }
}

# Windows' own notifications (updates, security, settings) are noise on the island.
function Test-SystemNote([string]$appId, [string]$app) {
  return $appId -match '^(Windows\.SystemToast\.|Microsoft\.Windows\.|Windows\.Defender|Microsoft\.WindowsDefender|MicrosoftWindows\.)' -or
         $app -in 'Windows Security', 'Settings', 'Windows Update', 'Security and Maintenance', 'Microsoft Store'
}

# The first line of the last thing Claude wrote, as a one-line summary of where a session stopped.
function Read-LastText([string]$tail) {
  $lines = $tail -split "`n"
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    if ($lines[$i] -notmatch '^\{.*"type":"assistant"') { continue }
    try { $j = $lines[$i] | ConvertFrom-Json } catch { continue }
    $t = @($j.message.content | Where-Object type -eq 'text' | ForEach-Object text) -join "`n"
    if (-not $t.Trim()) { continue }
    foreach ($ln in $t -split "`n") {
      $c = ($ln -replace '^\s*(#+|[-*>]|\d+\.)\s*', '' -replace '\*\*|`|__', '').Trim()
      if ($c.Length -gt 2) { if ($c.Length -gt 90) { $c = $c.Substring(0, 89) + '…' }; return $c }
    }
  }
  return $null
}

# A short label when a command line is a build, test or install worth announcing when it ends; $null otherwise.
function Get-BuildLabel([string]$cmd) {
  $c = $cmd -replace '"', ''
  if ($c -match '(?i)\b(npm|pnpm|yarn|bun)(?:-cli)?(?:\.cmd|\.js|\.cjs)?\s+(?:run\s+)?(build|test|install|ci|i|lint|typecheck)\b') { return "$($Matches[1].ToLower()) $($Matches[2].ToLower())" }
  if ($c -match '(?i)\b(pytest|vitest|jest|tsc|vite build|next build)\b') { return $Matches[1].ToLower() }
  if ($c -match '(?i)\bpython(\.exe)?\s+(-m\s+)?(pytest|unittest|pip install)\b') { return $Matches[3].ToLower() }
  if ($c -match '(?i)\bdocker(\.exe)?\s+(build|compose\s+build|compose\s+up)\b') { return "docker $($Matches[2].ToLower())" }
  if ($c -match '(?i)\b(cargo|go|dotnet|gradle|gradlew|mvn)(\.exe|\.bat)?\s+(build|test|install|package|run)\b') { return "$($Matches[1].ToLower()) $($Matches[3].ToLower())" }
  return $null
}

# A bright accent colour from album art: the average of its colourful pixels, lifted so it shows on black.
function Get-AccentColor([byte[]]$image) {
  Add-Type -AssemblyName System.Drawing
  $ms = New-Object IO.MemoryStream(, $image)
  try {
    $src = [Drawing.Bitmap]::FromStream($ms); $bmp = New-Object Drawing.Bitmap($src, 24, 24); $src.Dispose()
    $r = 0; $g = 0; $b = 0; $n = 0
    for ($x = 0; $x -lt 24; $x++) { for ($y = 0; $y -lt 24; $y++) {
      $c = $bmp.GetPixel($x, $y)
      if ($c.GetSaturation() -lt 0.25 -or $c.GetBrightness() -lt 0.15) { continue }   # greys and near-blacks say nothing about the cover
      $r += $c.R; $g += $c.G; $b += $c.B; $n++ } }
    $bmp.Dispose()
    if ($n -lt 10) { return $null }
    $r /= $n; $g /= $n; $b /= $n
    $k = 230 / [Math]::Max(1, [Math]::Max($r, [Math]::Max($g, $b)))
    return '#{0:X2}{1:X2}{2:X2}' -f [int][Math]::Min(255, $r * $k), [int][Math]::Min(255, $g * $k), [int][Math]::Min(255, $b * $k)
  } catch { return $null } finally { $ms.Dispose() }
}

# --- dock ---
# the window a click goes to: the front one, the next one if the app is already in front, or 0 = minimise its only window
function Get-DockTarget($hwnds, [long]$foreground) {
  if ($hwnds -notcontains $foreground) { return $hwnds[0] }
  if ($hwnds.Count -eq 1) { return 0 }
  return $hwnds[-1]   # the one furthest back, so repeated clicks visit them all
}
# what is pinned, in order: the taskbar's registry blob holds shortcut file names and store app ids among binary data
function Get-PinOrder([byte[]]$blob, [string[]]$links) {
  if (-not $blob) { return $links }
  $found = foreach ($o in 0, 1) {   # text can start on an odd byte
    $t = [Text.Encoding]::Unicode.GetString($blob, $o, $blob.Length - $o)
    foreach ($l in $links) { $x = $t.IndexOf($l, [StringComparison]::OrdinalIgnoreCase); if ($x -ge 0) { [pscustomobject]@{ Name = $l; At = $x } } }
    foreach ($m in [regex]::Matches($t, '[A-Za-z0-9.-]+_[a-z0-9]{13}![A-Za-z0-9._-]+')) { [pscustomobject]@{ Name = $m.Value; At = $m.Index } }
  }
  $seen = @{}
  $found | Sort-Object At | Where-Object { -not $seen[$_.Name] } | ForEach-Object { $seen[$_.Name] = $true; $_.Name }
}

# --- fitting the island and dock to the screens ---
function Get-Screens {
  foreach ($s in [IslandWin]::Screens()) { $n = [int[]]($s -split ','); @{ Primary = [bool]$n[4]; Bounds = @{ X = $n[0]; Y = $n[1]; Width = $n[2]; Height = $n[3] }; Zoom = $n[5] / $n[2] } }
}
# where the island and dock are centred, in screen pixels: the edge the main screen shares with one level beside it, else the main screen's middle
function Get-Join($screens) {
  $main = $screens | Where-Object { $_.Primary } | Select-Object -First 1; $p = $main.Bounds
  foreach ($s in $screens | Where-Object { -not $_.Primary }) {
    $o = $s.Bounds
    if ($o.Y -ne $p.Y -or $o.Height -ne $p.Height -or [Math]::Abs($s.Zoom - $main.Zoom) -gt 0.02) { continue }   # at another scale the two halves would differ in size
    if ($o.X + $o.Width -eq $p.X) { return @{ X = $p.X; Half = [Math]::Min($p.Width, $o.Width); Main = $p; Other = $o } }
    if ($p.X + $p.Width -eq $o.X) { return @{ X = $o.X; Half = [Math]::Min($p.Width, $o.Width); Main = $p; Other = $o } }
  }
  return @{ X = $p.X + $p.Width / 2; Half = $p.Width / 2; Main = $p; Other = $null }
}

# how much larger or smaller than on a 1920 x 1080 screen at 100%, for a screen of this size (in Windows' scaled units): the same share of the screen, but always readable
function Get-AutoScale([double]$width, [double]$height) { [Math]::Round([Math]::Max(0.75, [Math]::Min(1.5, [Math]::Min($width / 1920, $height / 1080))), 2) }
# two screens: the halves meet at the bezel. One screen: they stand together in its middle
function Set-Split($grid, [bool]$two) {
  foreach ($c in $grid.ColumnDefinitions) { $c.Width = if ($two) { [Windows.GridLength]::new(1, 'Star') } else { [Windows.GridLength]::Auto } }
  $grid.HorizontalAlignment = if ($two) { 'Stretch' } else { 'Center' }
}
# Windows tells a program the scale once, at its start. True when the main screen's scale is another one since: start again, or everything is blurred and misplaced
function Test-Rescaled($screens) {
  $z = ($screens | Where-Object { $_.Primary } | Select-Object -First 1).Zoom
  if ($null -eq $script:zoom) { $script:zoom = $z }
  [Math]::Abs($z - $script:zoom) -gt 0.02
}
function Restart-Self([string]$file) {
  # inside desk.ps1 the whole program restarts, so the new copy picks up a changed display scale (fixed when a program starts)
  if ($DeskHost) { $file = Join-Path $PSScriptRoot 'desk.ps1'; Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$file`""; [Environment]::Exit(0) }
  Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$file`"" }

# is a half of the island or dock on show? over a maximised window only while the mouse is at its edge or still near it, never over fullscreen
function Test-BarShown([int]$cover, [bool]$shown, [bool]$atEdge, [bool]$near) {
  if ($cover -eq 0) { return $true }
  return $cover -eq 1 -and ($atEdge -or ($shown -and $near))
}

# loads <name>.cs, compiled once into bin\ and again only when the source changes (compiling at every start costs ~0.2 s each)
function Import-Native([string]$name) {
  if ([AppDomain]::CurrentDomain.GetAssemblies() | Where-Object { $_.GetName().Name -eq "$name.dll" }) { return }   # desk.ps1 loaded it already: a second copy would clash
  $src = Join-Path $PSScriptRoot "$name.cs"; $dll = Join-Path $PSScriptRoot "bin\$name.dll"
  if (-not (Test-Path $dll) -or (Get-Item $dll).LastWriteTime -lt (Get-Item $src).LastWriteTime) {
    $tmp = "$dll.$PID"; Add-Type -Path $src -OutputAssembly $tmp -ReferencedAssemblies PresentationCore, WindowsBase; Move-Item $tmp $dll -Force   # moved in whole: the other scripts may be starting too
  }
  [void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($dll))   # from memory, so the file is never locked
}

# --- motion, shared by the island and dock ---
# memory used only while starting goes back to Windows: a minute after start, then every 30 minutes; called between animations
function Step-Trim {
  if (-not $script:trimAt) { $script:trimAt = (Get-Date).AddMinutes(1); return }
  if ((Get-Date) -lt $script:trimAt) { return }
  $script:trimAt = (Get-Date).AddMinutes(30); [DeskNative]::Trim()
}
function Initialize-Motion {
  # at the monitors' own refresh rate (WPF would cap at 60 fps)
  $script:fps = [int][Math]::Max(60, [Math]::Min(240, ([Windows.Forms.Screen]::AllScreens | ForEach-Object { [IslandWin]::RefreshRate($_.DeviceName) } | Measure-Object -Maximum).Maximum))
  $script:ease = New-Object Windows.Media.Animation.QuinticEase -Property @{ EasingMode = 'EaseOut' }   # quick start, soft landing
  $script:spring = New-Object Windows.Media.Animation.BackEase -Property @{ EasingMode = 'EaseOut'; Amplitude = 0.25 }   # goes ~3% past and settles
  $script:animUntil = [datetime]::MinValue
}
function New-Anim([double]$to, [int]$ms, $easing = $script:ease) {
  $a = New-Object Windows.Media.Animation.DoubleAnimation($to, [Windows.Duration][TimeSpan]::FromMilliseconds($ms))
  $a.EasingFunction = $easing
  [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, $script:fps)
  # the island's once-a-second update waits until this has finished, so it never stalls a frame
  $end = (Get-Date).AddMilliseconds($ms + 60); if ($end -gt $script:animUntil) { $script:animUntil = $end }
  return $a
}
# a half of the island or dock, parked out of sight until Set-BarShown slides it in; its Tag says whether it is on show
function Initialize-Bar($bar, [double]$away) { $bar.RenderTransform = New-Object Windows.Media.TranslateTransform(0, $away); $bar.Opacity = 0; $bar.Tag = $false }
function Set-BarShown($bar, [bool]$on, [double]$away) {
  if ($bar.Tag -eq $on) { return }
  $bar.Tag = $on; $bar.IsHitTestVisible = $on
  $bar.RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $(if ($on) { New-Anim 0 260 $script:spring } else { New-Anim $away 200 }))
  $bar.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim $(if ($on) { 1 } else { 0 }) $(if ($on) { 140 } else { 200 })))
}

# --- dock status icons ---
function Get-LanguageLabel([int]$id) {
  try { $c = [Globalization.CultureInfo]::GetCultureInfo($id); "$($c.ThreeLetterISOLanguageName.ToUpper())`n$((New-Object Globalization.RegionInfo $id).TwoLetterISORegionName)" } catch { $null }
}
function Get-VolumeGlyph([int]$v) { [string][char]$(if ($v -le 0) { 0xE74F } elseif ($v -lt 34) { 0xE993 } elseif ($v -lt 67) { 0xE994 } else { 0xE995 }) }

# --- ask box ---
# the PowerShell command (encoded, so nothing typed can be read as a command) that starts Claude with a first task
function Get-ClaudeCommand([string]$task) {
  $t = ($task -replace '[\r\n]+', ' ').Replace('"', "'"); if ($t.StartsWith('-')) { $t = " $t" }; if ($t.EndsWith('\')) { $t += ' ' }   # a leading dash would be an option
  [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("claude '$($t -replace "['\u2018\u2019\u201A\u201B]", '$0$0')'"))   # PowerShell takes curly quotes as quotes too
}
$sumTable = New-Object Data.DataTable
# a quick sum ("12*3.5", "15% of 200"), or nothing when the text isn't one
function Get-Sum([string]$text) {
  $t = $text.Trim().TrimEnd('=').Replace([string][char]0xD7, '*').Replace([string][char]0xF7, '/') -replace '(?<=\d),(?=\d{3})', ''
  $t = $t -replace '^\s*([\d.]+)\s*%\s*of\s*([\d.]+)\s*$', '($1/100)*$2' -replace '(?<=[\d)]\s*)x(?=\s*[\d(])', '*'
  if ($t.Length -gt 100 -or $t -notmatch '^[\d\s.+\-*/()]+$' -or $t -notmatch '\d\s*\)*\s*[-+*/]') { return }
  $t = $t -replace '(?<![\d.])(\d+)(?![\d.])', '$1.0'   # whole numbers would overflow at 2 billion
  try { $v = [double]$script:sumTable.Compute($t, ''); if (-not ([double]::IsInfinity($v) -or [double]::IsNaN($v))) { $v.ToString('#,0.######') } } catch { }
}
# --- game mode: one editable template, run from the ask box ---
$gameDefault = [ordered]@{ name = 'Game mode'; screen = 'main'; output = 'Speakers (USB Audio Device)'; input = ''; refresh = 180; close = @(); freeMemory = $true }
# the saved template over the defaults, so a file missing a setting still works
function Get-GameTemplate($saved) { $t = [ordered]@{}; foreach ($k in $gameDefault.Keys) { $t[$k] = if ($saved -and $null -ne $saved.$k) { $saved.$k } else { $gameDefault[$k] } }; $t }
# the id of the sound device with exactly that name, else the first whose name contains it; devices come as "id|on|name"
function Find-Device($devices, [string]$want) {
  $w = "$want".Trim(); if (-not $w) { return }
  $all = @($devices | Where-Object { $_ } | ForEach-Object { $id, $on, $n = "$_".Split('|', 3); @{ id = $id; name = "$n" } })
  $hit = @($all | Where-Object { $_.name -eq $w }) + @($all | Where-Object { $_.name.IndexOf($w, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
  if ($hit.Count) { $hit[0].id }
}
# app names that fit what was typed: starts with it, then a word that starts with it, then contains it
function Find-Apps($apps, [string]$text, [int]$max = 4) {
  $t = [regex]::Escape($text.Trim()); if (-not $t) { return }
  $a = New-Object Collections.ArrayList; $b = New-Object Collections.ArrayList; $c = New-Object Collections.ArrayList
  foreach ($x in $apps) { if ($x.name -match "^$t") { [void]$a.Add($x) } elseif ($x.name -match "\b$t") { [void]$b.Add($x) } elseif ($text.Length -gt 2 -and $x.name -match $t) { [void]$c.Add($x) } }
  @($a) + @($b) + @($c) | Where-Object { $_ } | Select-Object -First $max
}
# the Windows Search question for file names; null when nothing searchable is left
function Get-FileQuery([string]$text) {
  $words = @([regex]::Matches($text, '[\p{L}\p{N}_-]{2,}') | ForEach-Object { $_.Value } | Select-Object -First 5); if (-not $words.Count) { return }
  "SELECT TOP 200 System.ItemPathDisplay FROM SystemIndex WHERE SCOPE='file:$($HOME.Replace("'", "''"))' AND " + (($words | ForEach-Object { "CONTAINS(System.FileName, '`"$_*`"')" }) -join ' AND ') + ' ORDER BY System.DateModified DESC'
}

# --- lyrics ---
# artist and title to look up, or nothing when this is not clearly a song: a browser also "plays" private videos, whose names must not be sent anywhere
function Get-SongQuery($m) {
  if (-not $m -or -not $m.title -or -not $m.artist) { return }
  $artist = "$($m.artist)" -replace '\s*-\s*Topic$' -replace '\s*VEVO$'; $title = "$($m.title)"
  if ($m.app -in 'Chrome', 'Edge', 'Firefox', 'Brave', 'Opera' -or $m.app -match 'browser|brave|opera') {
    if (-not $m.album -and $m.artist -notmatch '(- Topic|VEVO)$' -and $title -notmatch '[\(\[|].*\b(official|lyrics?)\b.*(video|audio|lyrics?|visuali[sz]er)?') { return }
    if (-not $m.album -and $title -match '^(.+?)\s+[-\u2013]\s+(.+)$') { $artist = $Matches[1]; $title = $Matches[2] }
  }
  $title = ($title -replace '\s*[\(\[][^)\]]*\b(official|video|audio|lyrics?|remaster(ed)?|hd|4k|feat\.?|ft\.?)\b[^)\]]*[\)\]]' -replace '\s+-\s+.*\bremaster(ed)?\b.*$' -replace '\s*\|.*$').Trim()
  if ($title) { @{ artist = $artist.Trim(); title = $title } }
}
# "[01:02.50] words" lines as time and text, in order
function ConvertFrom-Lrc([string]$text) {
  @(foreach ($l in $text -split "`n") {
    $words = ($l -replace '\[[^\]]*\]').Trim()
    foreach ($m in [regex]::Matches($l, '\[(\d+):(\d+(?:\.\d+)?)\]')) { [pscustomobject]@{ t = 60 * [double]$m.Groups[1].Value + [double]$m.Groups[2].Value; text = $words } }
  }) | Sort-Object t
}
function Get-WeatherText([int]$code) {
  if ($code -eq 0) { 'Clear' } elseif ($code -le 2) { 'Partly cloudy' } elseif ($code -eq 3) { 'Cloudy' } elseif ($code -le 48) { 'Fog' } elseif ($code -le 57) { 'Drizzle' } elseif ($code -le 67) { 'Rain' }
  elseif ($code -le 77) { 'Snow' } elseif ($code -le 82) { 'Showers' } elseif ($code -le 86) { 'Snow showers' } else { 'Thunderstorm' }
}

# --- Claude's multiple-choice questions ---
# the answers Claude Code expects ({ question: "label" }, several labels joined with ", "), from the option numbers picked on the island
# $null when the picks don't fit the questions
function Get-AskAnswers($questions, $pick) {
  $qs = @($questions); $pk = @($pick); if (-not $qs.Count -or $pk.Count -ne $qs.Count) { return $null }
  $a = @{}
  for ($k = 0; $k -lt $qs.Count; $k++) {
    $o = @($qs[$k].options); $n = @($pk[$k] | ForEach-Object { $_ })
    if (-not $n.Count -or (-not $qs[$k].multi -and $n.Count -ne 1)) { return $null }
    foreach ($i in $n) { if ($i -isnot [int] -and $i -isnot [long] -or $i -lt 0 -or $i -ge $o.Count) { return $null } }
    $a["$($qs[$k].question)"] = (@($n | Sort-Object -Unique | ForEach-Object { $o[$_] })) -join ', '
  }
  $a
}

# --- GitHub ---
# a commit's failed checks, newest first; run: the Actions run, to read its log
function Get-FailedChecks($ck, $bad) {
  @($ck.contexts.nodes | Where-Object { $_.conclusion -in $bad -or $_.state -in $bad } | ForEach-Object { [pscustomobject]@{ name = "$($_.name)$($_.context)"; at = ([datetime]"$($_.completedAt)$($_.createdAt)").ToLocalTime(); run = $_.checkSuite.workflowRun.databaseId } } | Sort-Object at -Descending)
}
# how far a running build is; nothing when it started hours ago, as it is stuck
function Get-CheckProgress($ck, [datetime]$now) {
  $all = @($ck.contexts.nodes | Where-Object { $_ })
  $start = @($all | ForEach-Object { "$($_.startedAt)$($_.createdAt)" } | Where-Object { $_ } | ForEach-Object { ([datetime]$_).ToLocalTime() } | Sort-Object)
  if (-not $start.Count -or $start[-1] -lt $now.AddHours(-3)) { return }
  $done = @($all | Where-Object { $_.status -eq 'COMPLETED' -or ($_.context -and $_.state -notin 'PENDING', 'EXPECTED') }).Count
  @{ text = "$done of $($all.Count) check$(if ($all.Count -ne 1) { 's' }) done"; at = $start[0]; done = $done; total = $all.Count }
}
# what needs you in GitHub's answer, most urgent first: builds that failed in the last 14 days, builds running now, reviews asked of you, and your own pull requests that are stuck or ready
# key: the repository and commit, the same while a build runs and after it has failed
function Get-GitHubItems($d, [datetime]$now) {
  $bad = 'FAILURE', 'ERROR', 'TIMED_OUT', 'STARTUP_FAILURE'
  $all = @(foreach ($r in $d.viewer.repositories.nodes) {
    $c = $r.defaultBranchRef.target; $ck = $c.statusCheckRollup; $key = "$($r.nameWithOwner)@$($c.oid)"; $url = "https://github.com/$($r.nameWithOwner)/commit/$($c.oid)/checks"
    if ($ck.state -in 'PENDING', 'EXPECTED') { $g = Get-CheckProgress $ck $now; if ($g) { [pscustomobject]@{ id = "$key@running"; key = $key; kind = 'running'; repo = $r.nameWithOwner; text = "Building on $($r.defaultBranchRef.name): $($g.text)"; at = $g.at; url = $url; done = $g.done; total = $g.total } }; continue }
    if ($ck.state -notin $bad) { continue }
    $f = @(Get-FailedChecks $ck $bad)
    if ($f.Count -and $f[0].at -gt $now.AddDays(-14)) { [pscustomobject]@{ id = "$key@$($f[0].at.Ticks)"; key = $key; kind = 'failed'; repo = $r.nameWithOwner; text = "Build failed on $($r.defaultBranchRef.name): $($f[0].name)"; at = $f[0].at; url = $url; run = $f[0].run; check = $f[0].name; branch = $r.defaultBranchRef.name } }
  }
  foreach ($p in $d.asked.nodes) { if ($p.number) { [pscustomobject]@{ id = $p.url; kind = 'review'; repo = $p.repository.nameWithOwner; text = "$($p.author.login) wants your review: $($p.title)"; at = ([datetime]$p.createdAt).ToLocalTime(); url = $p.url; pr = $p.number } } }
  foreach ($p in $d.mine.nodes) {
    if (-not $p.number -or $p.isDraft) { continue }
    $c = $p.commits.nodes[0].commit; $ck = $c.statusCheckRollup; $state = $ck.state; $key = "$($p.repository.nameWithOwner)@$($c.oid)"
    if ($p.mergeable -eq 'CONFLICTING') { [pscustomobject]@{ id = "$($p.url)@conflict@$($c.oid)"; key = $key; kind = 'conflict'; repo = $p.repository.nameWithOwner; text = "Has conflicts: #$($p.number) $($p.title)"; at = ([datetime]$p.updatedAt).ToLocalTime(); url = $p.url; branch = $p.headRefName; pr = $p.number }; continue }
    if ($state -in 'PENDING', 'EXPECTED' -and ($g = Get-CheckProgress $ck $now)) { [pscustomobject]@{ id = "$($p.url)@running@$($c.oid)"; key = $key; kind = 'running'; repo = $p.repository.nameWithOwner; text = "Checks on #$($p.number): $($g.text)"; at = $g.at; url = $p.url; done = $g.done; total = $g.total }; continue }
    $kind, $why = if ($state -in $bad) { 'failed', 'Checks failed' } elseif ($p.reviewDecision -eq 'CHANGES_REQUESTED') { 'changes', 'Changes requested' } elseif ($p.mergeable -eq 'MERGEABLE' -and ($p.reviewDecision -eq 'APPROVED' -or (-not $p.reviewDecision -and $state -eq 'SUCCESS'))) { 'ready', 'Ready to merge' } else { continue }
    $f = @(Get-FailedChecks $ck $bad)
    [pscustomobject]@{ id = "$($p.url)@$kind@$($c.oid)"; key = $key; kind = $kind; repo = $p.repository.nameWithOwner; text = "${why}: #$($p.number) $($p.title)"; at = ([datetime]$p.updatedAt).ToLocalTime(); url = $p.url; run = $f[0].run; check = $f[0].name; branch = $p.headRefName; pr = $p.number }
  })
  # issues assigned to you, and anything that mentioned you this week, once each
  $seen = @{}; foreach ($x in $all) { $seen["$($x.url)"] = $true }
  $all += @(foreach ($p in @($d.assigned.nodes) + @($d.mentioned.nodes)) {
    if (-not $p.number -or $seen["$($p.url)"]) { continue }; $seen["$($p.url)"] = $true
    $at = ([datetime]$p.updatedAt).ToLocalTime(); $mine = @($d.assigned.nodes) -contains $p
    if (-not $mine -and $at -lt $now.AddDays(-7)) { continue }
    [pscustomobject]@{ id = "$($p.url)@$(if ($mine) { 'assigned' } else { 'mention' })"; kind = $(if ($mine) { 'assigned' } else { 'mention' }); repo = $p.repository.nameWithOwner; text = "$(if ($mine) { 'Assigned to you' } else { 'Mentioned you' }): #$($p.number) $($p.title)"; at = $at; url = $p.url }
  })
  foreach ($k in 'failed', 'conflict', 'running', 'review', 'changes', 'assigned', 'mention', 'ready') { $all | Where-Object kind -eq $k }
}
# your most recently pushed repositories, with how their main branch's checks went
function Get-GitHubRepos($d) {
  foreach ($r in $d.viewer.repositories.nodes) {
    if (-not $r.pushedAt) { continue }
    $s = "$($r.defaultBranchRef.target.statusCheckRollup.state)"
    $state = if ($s -in 'FAILURE', 'ERROR', 'TIMED_OUT', 'STARTUP_FAILURE') { 'failed' } elseif ($s -in 'PENDING', 'EXPECTED') { 'running' } elseif ($s -eq 'SUCCESS') { 'passing' } else { '' }
    $bits = @(if ($r.isPrivate) { 'private' }; if ($r.defaultBranchRef.name) { $r.defaultBranchRef.name }; if ($state) { $state }
      if ($r.stargazerCount) { "$([char]0x2605) $($r.stargazerCount)" }; if ($r.forkCount) { "$($r.forkCount) fork$(if ($r.forkCount -gt 1) { 's' })" }
      if ($r.issues.totalCount) { "$($r.issues.totalCount) issue$(if ($r.issues.totalCount -gt 1) { 's' })" }; if ($r.pullRequests.totalCount) { "$($r.pullRequests.totalCount) open PR$(if ($r.pullRequests.totalCount -gt 1) { 's' })" })
    $c = $r.defaultBranchRef.target; $who = if ($c.author.user.login) { $c.author.user.login } else { $c.author.name }
    [pscustomobject]@{ name = $r.nameWithOwner.Split('/')[-1]; full = $r.nameWithOwner; private = [bool]$r.isPrivate; url = $r.url; at = ([datetime]$r.pushedAt).ToLocalTime(); state = $state; stars = [int]$r.stargazerCount; forks = [int]$r.forkCount; issues = [int]$r.issues.totalCount; prs = [int]$r.pullRequests.totalCount; line = $bits -join ' · '
      commit = $(if ($c.messageHeadline) { "$(if ($who) { "${who}: " })$($c.messageHeadline)" }) }
  }
}
# contributions today and the run of days with any, from GitHub's contribution calendar ("yyyy-MM-dd" dates);
# a day without any yet today doesn't break the run
function Get-Streak($days, [datetime]$today) {
  $n = @{}; foreach ($d in $days) { $n["$($d.date)"] = [int]$d.contributionCount }
  $t = $n[$today.ToString('yyyy-MM-dd')]; $day = if ($t) { $today } else { $today.AddDays(-1) }; $run = 0
  while ($n[$day.ToString('yyyy-MM-dd')] -gt 0) { $run++; $day = $day.AddDays(-1) }
  @{ today = [int]$t; streak = $run }
}
# unread GitHub notifications, with a page you can open in the browser
function Get-InboxItems($notes) {
  foreach ($x in $notes) {
    if (-not $x.id) { continue }
    $repo = $x.repository.full_name; $u = "$($x.subject.url)"
    $url = if ($u -match '^https://api\.github\.com/repos/([\w.-]+/[\w.-]+)/(pulls|issues)/(\d+)$') { "https://github.com/$($Matches[1])/$(if ($Matches[2] -eq 'pulls') { 'pull' } else { 'issues' })/$($Matches[3])" } elseif ($repo -match '^[\w.-]+/[\w.-]+$') { "https://github.com/$repo" }
    [pscustomobject]@{ repo = $repo; private = [bool]$x.repository.private; title = $x.subject.title; why = ("$($x.reason)" -replace '_', ' '); url = $url; at = ([datetime]$x.updated_at).ToLocalTime() }
  }
}
# what grew on your repositories since the last look: stars, forks, new issues
function Get-RepoNews($old, $new) {
  $was = @{}; foreach ($r in $old) { $was[$r.name] = $r }
  foreach ($r in $new) {
    $o = $was[$r.name]; if (-not $o) { continue }   # new to the list: nothing to compare with
    if ($r.stars -gt $o.stars) { "$([char]0x2605) $(if ($r.stars - $o.stars -gt 1) { "$($r.stars - $o.stars) new stars" } else { 'New star' }) on $($r.name)" }
    if ($r.forks -gt $o.forks) { "New fork of $($r.name)" }
    if ($r.issues -gt $o.issues) { "New issue on $($r.name)" }
  }
}
# why a build failed, from the end of "gh run view --log-failed": the last line that says error or fail, and the one after it
function Get-FailReason([string]$log) {
  $lines = @(foreach ($l in $log -split "`r?`n") {
    $t = ($l -replace '^[^\t]*\t[^\t]*\t\S+Z ?' -replace "$([char]27)\[[0-9;]*[A-Za-z]").Trim()   # job, step and time first; colour codes
    if ($t -and $t -notmatch '^##\[(group|endgroup)\]|Process completed with exit code') { $t -replace '^##\[error\]' }
  })
  $hit = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match 'error|fail|exception|ERR!|assert') { $hit = $i } }
  $pick = if ($hit -ge 0) { $lines[$hit..[Math]::Min($hit + 1, $lines.Count - 1)] } else { $lines | Select-Object -Last 2 }
  (@($pick) | ForEach-Object { if ($_.Length -gt 160) { $_.Substring(0, 157) + '...' } else { $_ } }) -join ' · '
}
# the GitHub repository ("owner/name") a folder is a copy of, or nothing
function Get-GitRepo([string]$dir) {
  $cfg = Join-Path $dir '.git\config'; if (-not (Test-Path -LiteralPath $cfg)) { return }
  if ((Get-Content -LiteralPath $cfg -Raw) -match '(?m)^\s*url\s*=\s*(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([\w.-]+/[\w.-]+?)(?:\.git)?/?\s*$') { $Matches[1] }
}

# the moving wallpaper runs for a song (not for any video or call) while some of the desktop can be seen, and never beside a game or a fullscreen video
function Test-Vibe($m, [int[]]$covers) { [bool]($m.playing -and $covers -contains 0 -and $covers -notcontains 2 -and (Get-SongQuery $m)) }
