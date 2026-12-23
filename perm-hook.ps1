# Claude Code PermissionRequest hook: shows the request on the DeskHub island and dashboard
# and answers with your Allow/Deny. If DeskHub isn't running or nobody answers within 55 s,
# it prints nothing and Claude Code asks you in the terminal as usual.
$ErrorActionPreference = 'Stop'
$api = 'http://localhost:47821/api'
try {
  $in = [Console]::In.ReadToEnd() | ConvertFrom-Json
  $ti = $in.tool_input
  # a multiple-choice question from Claude: send the questions, so the island can show them as buttons
  $qs = if ($in.tool_name -eq 'AskUserQuestion') { @($ti.questions | ForEach-Object { @{ question = "$($_.question)"; header = "$($_.header)"; multi = [bool]$_.multiSelect; options = @($_.options | ForEach-Object { "$($_.label)" }) } }) }
  $plan = $in.tool_name -eq 'ExitPlanMode' -and $ti.plan   # Claude's plan, shown as text with Approve / Keep planning
  $detail = if ($plan) { "$($ti.plan)" } elseif ($qs) { ($qs | ForEach-Object { $_.question }) -join ' ' } elseif ($ti.command) { $ti.command } elseif ($ti.file_path) { $ti.file_path } elseif ($ti.url) { $ti.url } else { $ti | ConvertTo-Json -Compress -Depth 3 }
  $body = @{ tool = $in.tool_name; detail = "$detail"; session = $in.session_id; cwd = $in.cwd; questions = $qs; plan = [bool]$plan } | ConvertTo-Json -Compress -Depth 5
  $id = (Invoke-RestMethod -Method Post -Uri "$api/permission" -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 2).id
  $deadline = (Get-Date).AddSeconds(55)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 400
    $r = Invoke-RestMethod -Uri "$api/permission?id=$id" -TimeoutSec 2; $d = $r.decision
    if ($d -eq 'answer' -and $r.answers) { $ti | Add-Member -NotePropertyName answers -NotePropertyValue $r.answers -Force; $out = @{ behavior = 'allow'; updatedInput = $ti } }
    elseif ($d -eq 'allow') { $out = @{ behavior = 'allow' } }
    elseif ($d -eq 'deny') { $out = @{ behavior = 'deny'; message = $(if ($plan) { 'The user wants to keep planning. Ask what they want changed in the plan.' } else { 'Denied from DeskHub' }) } }
    elseif ($d) { exit 0 }
    if ($out) {
      @{ hookSpecificOutput = @{ hookEventName = 'PermissionRequest'; decision = $out } } | ConvertTo-Json -Compress -Depth 12
      exit 0
    }
  }
  Invoke-RestMethod -Method Post -Uri "$api/decide?id=$id&d=expire" -TimeoutSec 2 | Out-Null
} catch {}
exit 0
