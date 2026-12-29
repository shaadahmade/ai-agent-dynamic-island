# Self-test for lib.ps1. Run: powershell -File test.ps1
. (Join-Path $PSScriptRoot 'lib.ps1')
$fail = 0
function Check($name, $ok) { if ($ok) { "ok   $name" } else { "FAIL $name"; $script:fail++ } }

$cli = 'C:\Users\User\AppData\Roaming\npm\node_modules\@anthropic-ai\claude-code\bin\claude.exe'
Check 'claude CLI session'   ((Get-AgentKind 'claude.exe' $cli "$cli --session-id abc") -eq 'Claude Code')
Check 'claude daemon skipped' ($null -eq (Get-AgentKind 'claude.exe' $cli "$cli daemon run --origin x"))
Check 'claude pty host skipped' ($null -eq (Get-AgentKind 'claude.exe' $cli "$cli --bg-pty-host \\.\pipe\x"))
Check 'desktop app skipped'  ($null -eq (Get-AgentKind 'claude.exe' 'C:\Users\U\AppData\Local\AnthropicClaude\app-1\claude.exe' 'claude.exe'))
Check 'codex via node'       ((Get-AgentKind 'node.exe' 'node.exe' 'node C:\npm\node_modules\@openai\codex\bin\codex.js') -eq 'Codex')
Check 'gemini via node'      ((Get-AgentKind 'node.exe' 'node.exe' 'node C:\npm\node_modules\@google\gemini-cli\dist\index.js') -eq 'Gemini CLI')
Check 'random node skipped'  ($null -eq (Get-AgentKind 'node.exe' 'node.exe' 'node server.js'))
Check 't3 service skipped'   ($null -eq (Get-AgentKind 't3.exe' 'C:\t3.exe' 'C:\t3.exe __service-launcher --base-dir x'))
Check 't3 serve skipped'     ($null -eq (Get-AgentKind 't3.exe' 'C:\t3.exe' 'C:\t3.exe serve'))
$ag = 'C:\Users\U\AppData\Local\Programs\Antigravity\Antigravity.exe'
Check 'antigravity window'   ((Get-AgentKind 'Antigravity.exe' $ag "`"$ag`"") -eq 'Antigravity')
Check 'antigravity helper skipped' ($null -eq (Get-AgentKind 'Antigravity.exe' $ag "`"$ag`" --type=renderer"))
Check 'antigravity cli'      ((Get-AgentKind 'agy.exe' 'C:\Users\U\AppData\Local\agy\bin\agy.exe' '"C:\Users\U\AppData\Local\agy\bin\agy.exe"') -eq 'Antigravity')
Check 't3 app counted'       ((Get-AgentKind 't3.exe' 'C:\t3.exe' 'C:\t3.exe') -eq 'T3 Code')


$ics = @"
BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261218T043000Z
SUMMARY:Supplier call\, Acme
END:VEVENT
BEGIN:VEVENT
DTSTART;VALUE=DATE:20261220
SUMMARY:Long
  folded title
END:VEVENT
BEGIN:VEVENT
DTSTART;TZID=Asia/Kolkata:20270301T100000
SUMMARY:Out of range
END:VEVENT
END:VCALENDAR
"@
$ev = Read-Ics $ics ([datetime]'2026-12-17') ([datetime]'2027-01-17')
Check 'ics count'            ($ev.Count -eq 2)
Check 'ics utc to local'     ($ev[0].start -eq [datetime]::SpecifyKind([datetime]'2026-12-18 04:30', 'Utc').ToLocalTime())
Check 'ics escaped comma'    ($ev[0].title -eq 'Supplier call, Acme')
Check 'ics all-day + folded' ($ev[1].allDay -and $ev[1].title -eq 'Long folded title')

Check 'activity edit'        ((Get-ActivityText 'Edit' ([pscustomobject]@{ file_path = 'C:\p\server.py' })) -eq 'Editing server.py')
Check 'activity shell desc'  ((Get-ActivityText 'PowerShell' ([pscustomobject]@{ command = 'x'; description = 'Run tests' })) -eq 'Running: Run tests')
Check 'activity mcp'         ((Get-ActivityText 'mcp__claude_ai_Gmail__search_threads' ([pscustomobject]@{})) -eq 'Using search threads')
Check 'activity truncated'   ((Get-ActivityText 'Bash' ([pscustomobject]@{ command = 'x' * 100 })).Length -eq 48)
$t1 = '{"type":"assistant","message":{"content":[{"type":"text","text":"hi"},{"type":"tool_use","name":"Read","input":{"file_path":"C:\\a\\b.txt"}}]}}'
$t2 = '{"type":"user","message":{"content":[{"type":"tool_result"}]}}'
Check 'last activity tool'   ((Read-LastActivity ("cut-off line`n" + $t1 + "`n{""type"":""mode""}")) -eq 'Reading b.txt')
Check 'last activity result' ((Read-LastActivity ($t1 + "`n" + $t2)) -eq 'Thinking')
$u = '{"type":"assistant","requestId":"req_1","message":{"usage":{"input_tokens":4,"cache_creation_input_tokens":263,"cache_read_input_tokens":311251,"output_tokens":3727}},"timestamp":"2026-12-17T12:05:51.788Z"}'
$m = Measure-UsageLine $u
Check 'usage tokens'         ($m.id -eq 'req_1' -and $m.tokens -eq 3994 -and $m.at.Date -eq [datetime]'2026-12-17')
Check 'usage other line'     ($null -eq (Measure-UsageLine '{"type":"user","requestId":"req_1"}'))

Check 'system note'          (Test-SystemNote 'Windows.SystemToast.SecurityAndMaintenance' 'Security and Maintenance')
Check 'app note'             (-not (Test-SystemNote '5319275A.WhatsAppDesktop_cv1g1gvanyjgm!App' 'WhatsApp'))
$ics2 = "BEGIN:VEVENT`nDTSTART:20300101T100000`nSUMMARY:Standup`nLOCATION:https://meet.google.com/abc-defg-hij`nEND:VEVENT"
$ev = @(Read-Ics $ics2 ([datetime]'2030-01-01') ([datetime]'2030-01-02'))
Check 'ics join link'        ($ev[0].join -eq 'https://meet.google.com/abc-defg-hij')
# repeats: weekly on some days, an exception date, a moved occurrence, an end date; daily with a count
$ics3 = @"
BEGIN:VEVENT
UID:w1
DTSTART;TZID=Asia/Kolkata:20261217T210000
RRULE:FREQ=WEEKLY;WKST=SU;UNTIL=20270105T000000Z;BYDAY=TH,SU,TU,SA
EXDATE;TZID=Asia/Kolkata:20261222T210000
SUMMARY:Standup
END:VEVENT
BEGIN:VEVENT
UID:w1
RECURRENCE-ID;TZID=Asia/Kolkata:20261224T210000
DTSTART;TZID=Asia/Kolkata:20261224T220000
SUMMARY:Standup (moved)
END:VEVENT
BEGIN:VEVENT
UID:d1
DTSTART:20261218T090000
RRULE:FREQ=DAILY;INTERVAL=2;COUNT=3
SUMMARY:Pills
END:VEVENT
"@
$ev = @(Read-Ics $ics3 ([datetime]'2026-12-18') ([datetime]'2027-01-31'))
$su = @($ev | Where-Object title -eq 'Standup' | ForEach-Object { $_.start.ToString('MMdd') }) -join ','
Check 'ics weekly repeat'    ($su -eq '1219,1220,1226,1227,1229,1231,0102,0103')
Check 'ics moved occurrence' (@($ev | Where-Object title -eq 'Standup (moved)').Count -eq 1 -and ($ev | Where-Object title -eq 'Standup (moved)').start.Hour -eq 22)
$ev = @(Read-Ics "BEGIN:VEVENT`nDTSTART:20300101T100000`nDTEND:20300101T111500`nSUMMARY:A`nEND:VEVENT`nBEGIN:VEVENT`nDTSTART:20300102T100000`nDURATION:PT45M`nSUMMARY:B`nEND:VEVENT`n" ([datetime]'2030-01-01') ([datetime]'2030-01-03'))
Check 'ics end from DTEND'   (($ev[0].end - $ev[0].start).TotalMinutes -eq 75)
Check 'ics end from DURATION' (($ev[1].end - $ev[1].start).TotalMinutes -eq 45)
$ev = @(Read-Ics $ics3 ([datetime]'2026-12-18') ([datetime]'2027-01-31'))
Check 'ics daily count'      ((@($ev | Where-Object title -eq 'Pills' | ForEach-Object { $_.start.ToString('MMdd') }) -join ',') -eq '1218,1220,1222')
$scr = { param($x, $y, $main) @{ Primary = $main; Bounds = @{ X = $x; Y = $y; Width = 1920; Height = 1080 } } }
$j = Get-Join @((& $scr 0 0 $true), (& $scr (-1920) 0 $false)); Check 'join: second screen on the left' ($j.X -eq 0 -and $j.Half -eq 1920 -and $j.Other.X -eq -1920)
$j = Get-Join @((& $scr 0 0 $true), (& $scr 1920 0 $false)); Check 'join: second screen on the right' ($j.X -eq 1920 -and $j.Other.X -eq 1920)
$j = Get-Join @(, (& $scr 0 0 $true)); Check 'join: one screen'      ($j.X -eq 960 -and $j.Half -eq 960 -and -not $j.Other)
$j = Get-Join @((& $scr 0 0 $true), (& $scr (-1920) 300 $false)); Check 'join: not level' ($j.X -eq 960 -and -not $j.Other)
$j = Get-Join @(@{ Primary = $true; Zoom = 1; Bounds = (& $scr 0 0 $true).Bounds }, @{ Primary = $false; Zoom = 0.8; Bounds = (& $scr 1920 0 $false).Bounds }); Check 'join: not at another scale' ($j.X -eq 960 -and -not $j.Other)
Check 'fit: size for the screen' ((Get-AutoScale 1920 1080) -eq 1 -and (Get-AutoScale 1536 864) -eq 0.8 -and (Get-AutoScale 1280 720) -eq 0.75 -and (Get-AutoScale 2560 1440) -eq 1.33 -and (Get-AutoScale 3840 2160) -eq 1.5 -and (Get-AutoScale 3440 1440) -eq 1.33)
Import-Native 'native'; Add-Type -AssemblyName System.Windows.Forms; $zoom = $null
$a = (Get-Screens | ForEach-Object { $b = $_.Bounds; "$($b.X),$($b.Y),$($b.Width),$($b.Height),$($_.Primary)" } | Sort-Object) -join ';'
Check 'fit: screens as Windows lists them' ($a -eq (([Windows.Forms.Screen]::AllScreens | ForEach-Object { $b = $_.Bounds; "$($b.X),$($b.Y),$($b.Width),$($b.Height),$($_.Primary)" } | Sort-Object) -join ';'))
Check 'fit: a new scale is noticed' (-not (Test-Rescaled @(@{ Primary = $true; Zoom = 1 })) -and -not (Test-Rescaled @(@{ Primary = $true; Zoom = 1 })) -and (Test-Rescaled @(@{ Primary = $true; Zoom = 1.25 })))
Check 'bars: shown on the desktop' ((Test-BarShown 0 $false $false $false) -eq $true)
Check 'bars: hidden when maximised' ((Test-BarShown 1 $true $false $false) -eq $false -and (Test-BarShown 1 $false $false $true) -eq $false)
Check 'bars: edge brings them back' ((Test-BarShown 1 $false $true $true) -eq $true -and (Test-BarShown 1 $true $false $true) -eq $true)
Check 'bars: never over fullscreen' ((Test-BarShown 2 $true $true $true) -eq $false)
Check 'dock: language label' ((Get-LanguageLabel 0x4009) -eq "ENG`nIN" -and (Get-LanguageLabel 0x409) -eq "ENG`nUS" -and -not (Get-LanguageLabel 0))
Check 'dock: volume icon'    ((Get-VolumeGlyph 0) -eq [string][char]0xE74F -and (Get-VolumeGlyph 100) -eq [string][char]0xE995)
Check 'dock: other app in front' ((Get-DockTarget @(11, 12) 99) -eq 11)
Check 'dock: minimise the only one' ((Get-DockTarget @(11) 11) -eq 0)
Check 'dock: next window'    ((Get-DockTarget @(11, 12, 13) 11) -eq 13)
$pinBlob = [Text.Encoding]::Unicode.GetBytes("`0B.lnk`0Some.App_8wekyb3d8bbwe!App`0") + [byte[]]@(7) + [Text.Encoding]::Unicode.GetBytes("`0A.lnk`0Some.App_8wekyb3d8bbwe!App")
Check 'dock: pin order'      ((@(Get-PinOrder $pinBlob @('A.lnk', 'B.lnk', 'Gone.lnk')) -join ',') -eq 'B.lnk,Some.App_8wekyb3d8bbwe!App,A.lnk')
# Antigravity CLI transcript: a request, a command, a reply
$now = (Get-Date).ToUniversalTime()
$agy = @(
  (@{ step_index = 0; source = 'USER_EXPLICIT'; type = 'USER_INPUT'; status = 'DONE'; created_at = $now.AddMinutes(-3).ToString('o'); content = "<USER_REQUEST>`nfix the build`n</USER_REQUEST>`n<ADDITIONAL_METADATA>x</ADDITIONAL_METADATA>" } | ConvertTo-Json -Compress),
  (@{ step_index = 1; source = 'MODEL'; type = 'RUN_COMMAND'; status = 'DONE'; created_at = $now.AddMinutes(-2).ToString('o'); command_line = 'npm run build' } | ConvertTo-Json -Compress),
  (@{ step_index = 2; source = 'MODEL'; type = 'CHECKPOINT'; status = 'DONE'; created_at = $now.AddMinutes(-2).ToString('o') } | ConvertTo-Json -Compress),
  (@{ step_index = 3; source = 'MODEL'; type = 'PLANNER_RESPONSE'; status = 'DONE'; created_at = $now.AddMinutes(-1).ToString('o'); model = 'gemini-4-hydrogen-high'; input_tokens = 14000; cache_read_tokens = 2000; output_tokens = 40; content = "**Fixed** the build.`nMore" } | ConvertTo-Json -Compress)
) -join "`n"
$ad = Read-AgyDetail $agy
Check 'agy task'             ($ad.task -eq 'fix the build')
Check 'agy step'             ($ad.steps.Count -eq 1 -and $ad.steps[0].text -eq 'Running npm run build')
Check 'agy model, context'   ($ad.model -eq 'gemini-4-hydrogen-high' -and $ad.context -eq 16000)
Check 'agy summary, idle'    ($ad.summary -eq 'Fixed the build.' -and $ad.busy -eq $false)
$ad = Read-AgyDetail ($agy -split "`n" | Select-Object -First 2 | Out-String)
Check 'agy busy mid-turn'    ($ad.busy -eq $true -and $ad.activity -eq 'Running npm run build')
# Codex rollout: a request, a shell call, a patch, then done
$cx = @(
  '{"timestamp":"TS","type":"session_meta","payload":{"id":"a","cwd":"C:\\code\\hello-app"}}',
  '{"timestamp":"TS","type":"turn_context","payload":{"cwd":"C:\\code\\hello-app","model":"gpt-6-codex"}}',
  '{"timestamp":"TS","type":"event_msg","payload":{"type":"task_started"}}',
  '{"timestamp":"TS","type":"event_msg","payload":{"type":"user_message","message":"add a login test"}}',
  '{"timestamp":"TS","type":"response_item","payload":{"type":"function_call","name":"shell","arguments":"{\"command\":[\"bash\",\"-lc\",\"npm test\"]}"}}',
  '{"timestamp":"TS","type":"response_item","payload":{"type":"custom_tool_call","name":"apply_patch","input":"*** Begin Patch\n*** Add File: src/login.test.ts\n"}}',
  '{"timestamp":"TS","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":9000,"output_tokens":300}}}}'
)
$cx = @($cx | ForEach-Object { $_.Replace('TS', $now.ToString('o')) })   # placeholder: in a list, + binds looser than the comma
$cd = Read-CodexDetail ($cx -join "`n")
Check 'codex task, cwd, model' ($cd.task -eq 'add a login test' -and $cd.cwd -eq 'C:\code\hello-app' -and $cd.model -eq 'gpt-6-codex')
Check 'codex steps'          ($cd.steps.Count -eq 2 -and $cd.steps[0].text -eq 'Editing login.test.ts' -and $cd.steps[1].text -eq 'Running npm test')
Check 'codex busy, context'  ($cd.busy -eq $true -and $cd.activity -eq 'Editing login.test.ts' -and $cd.context -eq 9000 -and $cd.tokens -eq 9300)
$cd = Read-CodexDetail (($cx + '{"timestamp":"x","type":"event_msg","payload":{"type":"agent_message","message":"Added the test."}}', '{"type":"event_msg","payload":{"type":"task_complete"}}') -join "`n")
Check 'codex done'           ($cd.busy -eq $false -and $cd.summary -eq 'Added the test.')
$lt = '{"type":"assistant","message":{"content":[{"type":"text","text":"## **Fixed** the login bug\nThen more text"}]}}'
Check 'last text'            ((Read-LastText ("x`n" + $lt + "`n" + '{"type":"user","message":{}}')) -eq 'Fixed the login bug')
Check 'build npm'            ((Get-BuildLabel '"C:\node.exe" "C:\npm-cli.js" run build') -eq 'npm build')
Check 'build pytest'         ((Get-BuildLabel 'python.exe -m pytest tests') -eq 'pytest')
Check 'build docker'         ((Get-BuildLabel 'docker build -t app .') -eq 'docker build')
Check 'not a build'          ($null -eq (Get-BuildLabel 'node server.js'))
Add-Type -AssemblyName System.Drawing
$bm = New-Object Drawing.Bitmap 8, 8; $gr = [Drawing.Graphics]::FromImage($bm); $gr.Clear([Drawing.Color]::FromArgb(200, 40, 40)); $gr.Dispose()
$ms = New-Object IO.MemoryStream; $bm.Save($ms, [Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
Check 'accent colour'        ((Get-AccentColor $ms.ToArray()) -eq '#E62E2E')
Check 'accent grey is none'  ($null -eq (Get-AccentColor (& { $b2 = New-Object Drawing.Bitmap 8, 8; $g2 = [Drawing.Graphics]::FromImage($b2); $g2.Clear([Drawing.Color]::Gray); $g2.Dispose(); $m2 = New-Object IO.MemoryStream; $b2.Save($m2, [Drawing.Imaging.ImageFormat]::Png); , $m2.ToArray() })))
# session detail: newest steps first, typed prompt (not tool results or commands), model and context
$tl = @(
  'cut half line"}'
  '{"type":"user","message":{"role":"user","content":"Fix the login bug\nand add a test"},"timestamp":"2026-12-18T01:00:00Z"}'
  '{"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"tool_use","name":"Read","input":{"file_path":"C:\\a\\login.ts"}}],"usage":{"input_tokens":10,"cache_creation_input_tokens":20,"cache_read_input_tokens":1000,"output_tokens":5}},"timestamp":"2026-12-18T01:00:05Z"}'
  '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"x"}]},"timestamp":"2026-12-18T01:00:06Z"}'
  '{"type":"user","message":{"role":"user","content":"<command-name>/clear</command-name>"},"timestamp":"2026-12-18T01:00:07Z"}'
  '{"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"tool_use","name":"Edit","input":{"file_path":"C:\\a\\login.ts"}}],"usage":{"input_tokens":1,"cache_creation_input_tokens":2,"cache_read_input_tokens":2000,"output_tokens":5}},"timestamp":"2026-12-18T01:00:09Z"}'
) -join "`n"
$sd = Read-SessionDetail $tl
Check 'detail task' $sd.task 'Fix the login bug'
Check 'detail steps' (($sd.steps | ForEach-Object text) -join '|') 'Editing login.ts|Reading login.ts'
Check 'detail model' $sd.model 'claude-opus-5-5'
Check 'detail context' $sd.context 2003
Import-Native 'dock'
# ask box
Check 'sum'            ((Get-Sum '12*3.5') -eq '42' -and (Get-Sum '7/2') -eq '3.5' -and (Get-Sum '(2+3)*4=') -eq '20' -and (Get-Sum '15% of 200') -eq '30' -and (Get-Sum '3 x 4') -eq '12')
Check 'game template'  ((Get-GameTemplate $null).output -eq 'Speakers (USB Audio Device)' -and (Get-GameTemplate ([pscustomobject]@{ screen = 'extend' })).screen -eq 'extend' -and (Get-GameTemplate ([pscustomobject]@{ screen = 'extend' })).refresh -eq 180)
$devs = 'a|0|Speakers (Realtek(R) Audio)', 'b|1|Headphones (USB Audio Device)', 'c|0|Speakers (USB Audio Device)'
Check 'find device'    ((Find-Device $devs 'Speakers (USB Audio Device)') -eq 'c' -and (Find-Device $devs 'usb') -eq 'b' -and $null -eq (Find-Device $devs 'HDMI') -and $null -eq (Find-Device $devs ' '))
Check 'big sum'        (((Get-Sum '99999*99999') -replace '\D') -eq '9999800001' -and ((Get-Sum '1,500+1') -replace '\D') -eq '1501')
Check 'not a sum'      ($null -eq (Get-Sum '2026') -and $null -eq (Get-Sum 'chrome') -and $null -eq (Get-Sum '1/0') -and $null -eq (Get-Sum '-5') -and $null -eq (Get-Sum "len('a')+1"))
$apps = 'Notepad', 'Google Chrome', 'Chrome Remote Desktop', 'PyCharm' | ForEach-Object { @{ name = $_ } }
Check 'app order'      (((Find-Apps $apps 'chrome' | ForEach-Object { $_.name }) -join ',') -eq 'Chrome Remote Desktop,Google Chrome')
Check 'app odd text'   (@(Find-Apps $apps 'c++ (').Count -eq 0)
Check 'file query'     ((Get-FileQuery "x' OR 1=1 --") -notmatch "x'" -and (Get-FileQuery 'tax report') -match 'tax\*.*AND.*report\*' -and $null -eq (Get-FileQuery "'`";"))
# whatever is typed reaches Claude as one piece of text and never runs
function claude { "$($args.Count)|$($args[0])" }
$run = { param($t) & ([scriptblock]::Create([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String((Get-ClaudeCommand $t))))) }
Check 'claude task'    ((& $run "fix it's `$(1+1); `"now`" & go") -eq "1|fix it's `$(1+1); 'now' & go")
Check 'claude quotes'  ((& $run "a$([char]0x2019); 1+1 #") -eq "1|a$([char]0x2019); 1+1 #" -and (& $run '--help') -eq '1| --help')
# lyrics
$q = Get-SongQuery @{ app = 'Spotify'; title = 'Yellow - Remastered 2011'; artist = 'Coldplay' }
Check 'song spotify'   ($q.title -eq 'Yellow' -and $q.artist -eq 'Coldplay')
$q = Get-SongQuery @{ app = 'Chrome'; title = 'Queen - Bohemian Rhapsody (Official Video Remastered)'; artist = 'Queen Official' }
Check 'song youtube'   ($q.title -eq 'Bohemian Rhapsody' -and $q.artist -eq 'Queen')
Check 'private video'  ($null -eq (Get-SongQuery @{ app = 'Chrome'; title = 'Acme - Q3 review call'; artist = 'Me' }) -and $null -eq (Get-SongQuery @{ app = 'Edge'; title = 'Official visit plan'; artist = 'Me' }))
$lr = @(ConvertFrom-Lrc "[ar:X]`n[00:12.50] one`n[01:02.00][00:20.00] two")
Check 'lrc'            ($lr.Count -eq 3 -and $lr[0].t -eq 12.5 -and $lr[1].text -eq 'two' -and $lr[2].t -eq 62)
# a background job with a single result must still hand over a list
$ast = [Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\island-more.ps1", [ref]$null, [ref]$null)
foreach ($n in 'Start-Back', 'Receive-Back') { . ([scriptblock]::Create($ast.Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true).Extent.Text)) }
$pool = [RunspaceFactory]::CreateRunspacePool(1, 1); $pool.Open(); $script:jobs = New-Object Collections.ArrayList; $script:got = $null
Start-Back { param($a) "$a song" } 'one' { param($r) $script:got = $r[0] }
[void]$script:jobs[0].job.AsyncWaitHandle.WaitOne(10000); Receive-Back; $pool.Close()
Check 'single result'  ($script:got -eq 'one song')

# a pill that left and came back must be able to leave again
Add-Type -AssemblyName PresentationFramework
. ([scriptblock]::Create([Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\island.ps1", [ref]$null, [ref]$null).Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Sync-Row' }, $true).Extent.Text))
. ([scriptblock]::Create([Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\island.ps1", [ref]$null, [ref]$null).Find({ param($x) $x -is [Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Set-PillScale' }, $true).Extent.Text))
$fps = 60; $bar = New-Object Windows.Controls.StackPanel; $pill = @{ Border = (New-Object Windows.Controls.Border); leaving = $true; lastSize = '1 x 1' }; $pill.Border.Tag = $pill; $pill.Border.RenderTransform = New-Object Windows.Media.ScaleTransform(1, 1)
Sync-Row $bar @($pill); $back = -not $pill.leaving; Sync-Row $bar @()
Check 'pill leaves twice' ($back -and $pill.leaving)
# Gmail: a whole conversation with a made-up server
Import-Native 'native'
$h1 = "From: =?UTF-8?B?UmF2aQ==?= <ravi@acme.example>`r`nSubject: =?utf-8?Q?RFQ_SS_316_=E2=82?=`r`n =?utf-8?Q?=B9?= UID 99 {5}`r`n`r`n"; $h2 = "Subject: Lunch?`r`nFrom: `"Shah, Mina`" <mina@acme.example>`r`n`r`n"
$talk = "* OK ready`r`na1 OK in`r`n* 2 EXISTS`r`na2 OK [READ-ONLY]`r`n* SEARCH 3 7 8`r`na3 OK`r`n* 1 FETCH (X-GM-THRID 255 UID 7 INTERNALDATE `"19-Dec-2026 04:30:00 +0000`" BODY[HEADER.FIELDS (FROM SUBJECT)] {$($h1.Length)}`r`n$h1)`r`n* 2 FETCH (X-GM-THRID 4096 UID 8 INTERNALDATE `" 9-Dec-2026 10:00:00 +0530`" BODY[HEADER.FIELDS (FROM SUBJECT)] {$($h2.Length)}`r`n$h2)`r`na4 OK`r`n* BYE`r`na5 OK`r`n"
$said = New-Object IO.MemoryStream
$ml = [DeskMail]::Unread([IO.MemoryStream][Text.Encoding]::ASCII.GetBytes($talk), $said, 'me@x.example', 'abcd "efgh', 2); $said = [Text.Encoding]::ASCII.GetString($said.ToArray())
Check 'mail parsed'    ($ml.Count -eq 2 -and $ml[0].From -eq 'Ravi' -and $ml[0].Subject -eq "RFQ SS 316 $([char]0x20B9) UID 99 {5}" -and $ml[0].Id -eq '7' -and $ml[0].Thread -eq 'ff' -and $ml[0].Quote -and $ml[0].At.ToUniversalTime().Hour -eq 4)
Check 'mail plain'     ($ml[1].From -eq 'Shah, Mina' -and $ml[1].Thread -eq '1000' -and -not $ml[1].Quote -and $ml[1].At.ToUniversalTime().Day -eq 9)
Check 'mail read-only' ($said -match 'a2 EXAMINE INBOX' -and $said -match 'BODY\.PEEK' -and $said -notmatch 'SELECT|STORE' -and $said -match 'UID FETCH 7,8 ' -and $said.Contains('"abcd\"efgh"'))
$no = try { [void][DeskMail]::Unread([IO.MemoryStream][Text.Encoding]::ASCII.GetBytes("* OK`r`na1 NO [AUTHENTICATIONFAILED] Invalid`r`n"), (New-Object IO.MemoryStream), 'a', 'b', 2); '' } catch { $_.Exception.InnerException.GetType().Name }
Check 'mail refused'   ($no -eq 'UnauthorizedAccessException')
Check 'quote words'    ([DeskMail]::IsQuote('Re: Enquiry for flanges') -and [DeskMail]::IsQuote('Request for QUOTATION') -and -not [DeskMail]::IsQuote('Unquoted text'))
# Windows' panels open above their dock button, inside its screen
Check 'panel place'    ([DockPanels]::Middle(451, 384, 0, 1920) -eq 451 -and [DockPanels]::Middle(-100, 858, -1920, 0) -eq -437 -and [DockPanels]::Middle(50, 384, 0, 1920) -eq 200)
# GitHub
$gd = @'
{"viewer":{"repositories":{"nodes":[
 {"nameWithOwner":"a/old","defaultBranchRef":{"name":"main","target":{"oid":"1","statusCheckRollup":{"state":"FAILURE","contexts":{"nodes":[{"name":"node","conclusion":"FAILURE","completedAt":"2026-11-06T20:04:48Z"}]}}}}},
 {"nameWithOwner":"a/empty","defaultBranchRef":null},
 {"nameWithOwner":"a/ok","defaultBranchRef":{"name":"main","target":{"oid":"2","statusCheckRollup":{"state":"SUCCESS","contexts":{"nodes":[]}}}}},
 {"nameWithOwner":"a/new","defaultBranchRef":{"name":"dev","target":{"oid":"3","statusCheckRollup":{"state":"FAILURE","contexts":{"nodes":[{"name":"lint","conclusion":"SUCCESS","completedAt":"2026-12-18T10:00:00Z"},{"context":"deploy","state":"ERROR","createdAt":"2026-12-18T09:00:00Z"}]}}}}}]}},
 "asked":{"nodes":[{"number":5,"title":"T","url":"https://github.com/a/b/pull/5","createdAt":"2026-12-01T00:00:00Z","author":null,"repository":{"nameWithOwner":"a/b"}}]},
 "mine":{"nodes":[
 {"number":1,"title":"ready","url":"u1","updatedAt":"2026-12-01T00:00:00Z","isDraft":false,"reviewDecision":null,"mergeable":"MERGEABLE","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"oid":"4","statusCheckRollup":{"state":"SUCCESS"}}}]}},
 {"number":2,"title":"no checks, unreviewed","url":"u2","updatedAt":"2026-12-01T00:00:00Z","isDraft":false,"reviewDecision":"REVIEW_REQUIRED","mergeable":"MERGEABLE","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"oid":"5","statusCheckRollup":null}}]}},
 {"number":3,"title":"draft","url":"u3","updatedAt":"2026-12-01T00:00:00Z","isDraft":true,"reviewDecision":null,"mergeable":"MERGEABLE","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"oid":"6","statusCheckRollup":{"state":"FAILURE"}}}]}},
 {"number":4,"title":"broken","url":"u4","updatedAt":"2026-12-01T00:00:00Z","isDraft":false,"reviewDecision":"APPROVED","mergeable":"MERGEABLE","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"oid":"7","statusCheckRollup":{"state":"FAILURE"}}}]}}]}}
'@ | ConvertFrom-Json
$gi = @(Get-GitHubItems $gd ([datetime]'2026-12-19'))
$rp = @(Get-GitHubRepos ('{"viewer":{"repositories":{"nodes":[{"nameWithOwner":"a/one","pushedAt":"2026-12-19T09:00:00Z","stargazerCount":3,"url":"https://github.com/a/one","isPrivate":true,"pullRequests":{"totalCount":2},"defaultBranchRef":{"name":"main","target":{"oid":"1","statusCheckRollup":{"state":"FAILURE"}}}},{"nameWithOwner":"a/two","pushedAt":"2026-12-18T09:00:00Z","stargazerCount":0,"url":"u2","isPrivate":false,"pullRequests":{"totalCount":0},"defaultBranchRef":{"name":"dev","target":{"oid":"2","statusCheckRollup":null}}},{"nameWithOwner":"a/empty","pushedAt":null}]}}}' | ConvertFrom-Json))
Check 'github repos' ($rp.Count -eq 2 -and $rp[0].name -eq 'one' -and $rp[0].state -eq 'failed' -and $rp[0].line -eq "private · main · failed · $([char]0x2605) 3 · 2 open PRs" -and $rp[1].line -eq 'dev' -and $rp[1].state -eq '')
$gx = @(Get-GitHubItems ('{"viewer":{"repositories":{"nodes":[]}},"asked":{"nodes":[{"number":7,"title":"r","url":"u7","createdAt":"2026-12-18T00:00:00Z","author":{"login":"bo"},"repository":{"nameWithOwner":"a/b"}}]},"mine":{"nodes":[{"number":5,"title":"clash","url":"u5","updatedAt":"2026-12-18T00:00:00Z","isDraft":false,"mergeable":"CONFLICTING","headRefName":"feat","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"oid":"1","statusCheckRollup":{"state":"PENDING"}}}]}}]},"assigned":{"nodes":[{"number":9,"title":"bug","url":"u9","updatedAt":"2026-11-01T00:00:00Z","repository":{"nameWithOwner":"a/b"}}]},"mentioned":{"nodes":[{"number":9,"title":"bug","url":"u9","updatedAt":"2026-11-01T00:00:00Z","repository":{"nameWithOwner":"a/b"}},{"number":3,"title":"hi","url":"u3","updatedAt":"2026-12-18T00:00:00Z","repository":{"nameWithOwner":"a/c"}},{"number":2,"title":"old","url":"u2","updatedAt":"2026-12-01T00:00:00Z","repository":{"nameWithOwner":"a/c"}}]}}' | ConvertFrom-Json) ([datetime]'2026-12-19'))
Check 'github conflicts, assigned, mentions' ((($gx | ForEach-Object { "$($_.kind) $($_.pr)" }) -join ',') -eq 'conflict 5,review 7,assigned ,mention ' -and $gx[0].branch -eq 'feat' -and $gx[2].text -eq 'Assigned to you: #9 bug' -and $gx[3].text -eq 'Mentioned you: #3 hi')
$nw = @(Get-RepoNews @([pscustomobject]@{ name = 'x'; stars = 1; forks = 0; issues = 2 }, [pscustomobject]@{ name = 'y'; stars = 5; forks = 1; issues = 0 }) @([pscustomobject]@{ name = 'x'; stars = 3; forks = 1; issues = 2 }, [pscustomobject]@{ name = 'y'; stars = 5; forks = 1; issues = 1 }, [pscustomobject]@{ name = 'z'; stars = 9; forks = 9; issues = 9 }))
$days = @('2026-12-19:0', '2026-12-18:2', '2026-12-17:1', '2026-12-16:0', '2026-12-15:5') | ForEach-Object { $a = $_ -split ':'; [pscustomobject]@{ date = $a[0]; contributionCount = [int]$a[1] } }
$st = Get-Streak $days ([datetime]'2026-12-19'); $st2 = Get-Streak $days ([datetime]'2026-12-18'); $st3 = Get-Streak $days ([datetime]'2026-12-21')
Check 'github streak' ($st.today -eq 0 -and $st.streak -eq 2 -and $st2.today -eq 2 -and $st2.streak -eq 2 -and $st3.streak -eq 0)
$ib = @(Get-InboxItems ('[{"id":"1","reason":"review_requested","updated_at":"2026-12-19T08:00:00Z","subject":{"title":"Add x","url":"https://api.github.com/repos/a/b/pulls/12","type":"PullRequest"},"repository":{"full_name":"a/b","private":true}},{"id":"2","reason":"mention","updated_at":"2026-12-19T08:00:00Z","subject":{"title":"v2","url":"https://api.github.com/repos/a/b/releases/5","type":"Release"},"repository":{"full_name":"a/b","private":false}},{"id":"3","reason":"x","updated_at":"2026-12-19T08:00:00Z","subject":{"title":"t","url":"https://api.github.com/repos/a/b/issues/3"},"repository":{"full_name":"a/b"}}]' | ConvertFrom-Json | ForEach-Object { $_ }))
Check 'github inbox' ($ib.Count -eq 3 -and $ib[0].url -eq 'https://github.com/a/b/pull/12' -and $ib[0].why -eq 'review requested' -and $ib[0].private -and $ib[1].url -eq 'https://github.com/a/b' -and $ib[2].url -eq 'https://github.com/a/b/issues/3')
$rc = @(Get-GitHubRepos ('{"viewer":{"repositories":{"nodes":[{"nameWithOwner":"a/one","pushedAt":"2026-12-19T09:00:00Z","url":"u","defaultBranchRef":{"name":"main","target":{"oid":"1","messageHeadline":"Fix it","author":{"name":"Al","user":{"login":"al1"}}}}},{"nameWithOwner":"a/two","pushedAt":"2026-12-19T09:00:00Z","url":"u","defaultBranchRef":{"name":"main","target":{"oid":"2","messageHeadline":"Hi","author":{"name":"Bo","user":null}}}}]}}}' | ConvertFrom-Json))
Check 'github repo commit' ($rc[0].commit -eq 'al1: Fix it' -and $rc[1].commit -eq 'Bo: Hi' -and $rc[0].full -eq 'a/one' -and -not $rc[0].private)
$cp = Get-CheckProgress ('{"contexts":{"nodes":[{"status":"COMPLETED","startedAt":"2026-12-19T09:50:00Z"},{"status":"IN_PROGRESS","startedAt":"2026-12-19T09:51:00Z"}]}}' | ConvertFrom-Json) ([datetime]'2026-12-19T10:00:00Z')
Check 'check progress counts' ($cp.done -eq 1 -and $cp.total -eq 2)
Check 'github repo news' (($nw -join '|') -eq "$([char]0x2605) 2 new stars on x|New fork of x|New issue on y")
Check 'github items'   ((($gi | ForEach-Object { "$($_.kind) $($_.repo)" }) -join ',') -eq 'failed a/new,failed a/b,review a/b,ready a/b' -and $gi[0].text -eq 'Build failed on dev: deploy' -and $gi[0].url -eq 'https://github.com/a/new/commit/3/checks' -and $gi[1].text -eq 'Checks failed: #4 broken')
$gr = @'
{"viewer":{"repositories":{"nodes":[
 {"nameWithOwner":"a/run","defaultBranchRef":{"name":"main","target":{"oid":"8","statusCheckRollup":{"state":"PENDING","contexts":{"nodes":[{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-12-19T09:50:00Z"},{"name":"test","status":"IN_PROGRESS","conclusion":null,"startedAt":"2026-12-19T09:52:00Z"}]}}}}},
 {"nameWithOwner":"a/stuck","defaultBranchRef":{"name":"main","target":{"oid":"9","statusCheckRollup":{"state":"PENDING","contexts":{"nodes":[{"name":"x","status":"QUEUED","startedAt":"2026-12-18T01:00:00Z"}]}}}}},
 {"nameWithOwner":"a/act","defaultBranchRef":{"name":"main","target":{"oid":"10","statusCheckRollup":{"state":"FAILURE","contexts":{"nodes":[{"name":"build","status":"COMPLETED","conclusion":"FAILURE","completedAt":"2026-12-19T09:00:00Z","checkSuite":{"workflowRun":{"databaseId":123}}}]}}}}}]}},
 "asked":{"nodes":[]},"mine":{"nodes":[]}}
'@ | ConvertFrom-Json
$gi = @(Get-GitHubItems $gr ([datetime]'2026-12-19T10:00:00Z'))
Check 'github running'  ((($gi | ForEach-Object { "$($_.kind) $($_.repo)" }) -join ',') -eq 'failed a/act,running a/run' -and $gi[1].text -eq 'Building on main: 1 of 2 checks done' -and $gi[0].run -eq 123 -and $gi[0].check -eq 'build' -and $gi[0].key -eq 'a/act@10')
$e = [char]27; $log = "build`tRun tests`t2026-12-19T09:00:01.1Z ##[group]Run npm test`nbuild`tRun tests`t2026-12-19T09:00:02.1Z $e[31mFAIL src/a.test.ts$e[0m`nbuild`tRun tests`t2026-12-19T09:00:03.1Z   Expected 2, received 3`nbuild`tRun tests`t2026-12-19T09:00:04.1Z ##[error]Process completed with exit code 1."
Check 'github fail reason' ((Get-FailReason $log) -eq 'FAIL src/a.test.ts · Expected 2, received 3' -and (Get-FailReason "x`ty`t2026-01-01T00:00:00Z one`nx`ty`t2026-01-01T00:00:00Z two") -eq 'one · two')
$gt = Join-Path $env:TEMP "deskhub-gittest-$PID"; $null = New-Item -ItemType Directory -Force "$gt\.git"
Set-Content "$gt\.git\config" "[remote `"origin`"]`n`turl = https://github.com/octo-org/hello-app.git`n"; $r1 = Get-GitRepo $gt
Set-Content "$gt\.git\config" "[remote `"origin`"]`n`turl = git@github.com:a/b-c.d.git`n"; $r2 = Get-GitRepo $gt; Remove-Item $gt -Recurse -Force
Check 'github repo of a folder' ($r1 -eq 'octo-org/hello-app' -and $r2 -eq 'a/b-c.d' -and -not (Get-GitRepo $env:TEMP))
$aq = @(@{ question = 'Which?'; multi = $false; options = @('A', 'B') }, @{ question = 'Extras?'; multi = $true; options = @('x', 'y', 'z') })
$aa = Get-AskAnswers $aq ('[[1],[2,0]]' | ConvertFrom-Json)
Check 'question answers' ($aa['Which?'] -eq 'B' -and $aa['Extras?'] -eq 'x, z' -and -not (Get-AskAnswers $aq ('[[0,1],[0]]' | ConvertFrom-Json)) -and -not (Get-AskAnswers $aq ('[[5],[0]]' | ConvertFrom-Json)) -and -not (Get-AskAnswers $aq ('[[0]]' | ConvertFrom-Json)) -and -not (Get-AskAnswers $aq ('[[0],[]]' | ConvertFrom-Json)))
Check 'github nothing' (@(Get-GitHubItems ('{"viewer":{"repositories":{"nodes":[]}},"asked":{"nodes":[]},"mine":{"nodes":[]}}' | ConvertFrom-Json) (Get-Date)).Count -eq 0)
# vibe mode
$vs = @{ app = 'Spotify'; title = 'Yellow'; artist = 'Coldplay'; playing = $true }
Check 'vibe on'        ((Test-Vibe $vs @(0, 0)) -and (Test-Vibe $vs @(1, 0)))
Check 'vibe off'       (-not (Test-Vibe $vs @(1, 1)) -and -not (Test-Vibe $vs @(0, 2)) -and -not (Test-Vibe @{ app = 'Spotify'; title = 'Yellow'; artist = 'Coldplay'; playing = $false } @(0, 0)) -and -not (Test-Vibe @{ app = 'Chrome'; title = 'Q3 review call'; artist = 'Me'; playing = $true } @(0, 0)))
Import-Native 'vibe'; $vc = [Vibe].GetMethod('Compile', [Reflection.BindingFlags]'NonPublic,Static')
Check 'vibe shader'    ($vc.Invoke($null, @('VS', 'vs_4_0')) -ne [IntPtr]::Zero -and $vc.Invoke($null, @('PS', 'ps_4_0')) -ne [IntPtr]::Zero)
$vt = [Vibe].GetMethod('Text', [Reflection.BindingFlags]'NonPublic,Static'); $ink = { param($s) $n = 0; foreach ($b in $vt.Invoke($null, @([string]$s, 1512, 302))) { if ($b -eq 255) { $n++ } }; $n }
Check 'vibe lyric'     ((& $ink '') -eq 0 -and (& $ink 'Hello') -gt 2000 -and (& $ink "$([char]0xA24)$([char]0xA47)$([char]0xA30)$([char]0xA47)") -gt 1000)
Check 'motion grow'   ([DockMotion]::Away(0, $true) -eq 1 -and [DockMotion]::Away(1, $true) -eq 0)
Check 'motion shrink' ([DockMotion]::Away(0, $false) -eq 0 -and [DockMotion]::Away(1, $false) -eq 1)
$gn = [DockMotion]::Strips; $gy = New-Object double[] ($gn + 1); $gl = New-Object double[] ($gn + 1); $gr = New-Object double[] ($gn + 1)
[DockMotion]::Lines($true, 0, 100, 100, 800, 600, 500, 1050, $gy, $gl, $gr); $g0 = $gy[0] -eq 100 -and $gy[$gn] -eq 700 -and $gl[$gn / 2] -eq 100 -and $gr[$gn / 2] -eq 900
[DockMotion]::Lines($true, 0.5, 100, 100, 800, 600, 500, 1050, $gy, $gl, $gr); $gm = ($gr[$gn] - $gl[$gn]) -lt ($gr[0] - $gl[0]) -and $gy[$gn] -le 1050
[DockMotion]::Lines($true, 1, 100, 100, 800, 600, 500, 1050, $gy, $gl, $gr); $g1 = @($gy | Where-Object { $_ -ne 1050 }).Count -eq 0 -and [Math]::Abs(($gl[0] + $gr[0]) / 2 - 500) -lt 0.01
Check 'genie shape'    ($g0 -and $gm -and $g1)
[DockMotion]::Lines($false, 1, 100, 100, 800, 600, 0, 0, $gy, $gl, $gr); Check 'zoom ends in place' ($gy[0] -eq 100 -and $gy[$gn] -eq 700 -and $gl[0] -eq 100 -and $gr[0] -eq 900)
$tail = @(
  'tLine","type":"assistant"}'   # a cut first line
  '{"type":"user","message":{"role":"user","content":"fix the login bug"},"timestamp":"2026-01-01T10:00:00Z"}'
  '{"type":"user","isMeta":true,"message":{"role":"user","content":"meta"}}'
  '{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued..."}}'
  '{"type":"user","message":{"role":"user","content":"<command-name>/clear</command-name>"}}'
  '{"type":"assistant","message":{"content":[{"type":"text","text":"Looking at it."},{"type":"tool_use","name":"Read","input":{"file_path":"C:\\app\\login.ts"}}]},"timestamp":"2026-01-01T10:00:05Z"}'
  '{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"lots of file text"}]}}'
  '{"type":"assistant","isSidechain":true,"message":{"content":[{"type":"text","text":"helper chatter"}]}}'
  '{"type":"assistant","message":{"content":[{"type":"text","text":"Fixed."}]}}'
) -join "`n"
$cv = @(Read-Conversation $tail 40)
Check 'conversation: prompts, replies and steps in order' (($cv | ForEach-Object { "$($_.who):$($_.text)" }) -join '|' -eq 'you:fix the login bug|claude:Looking at it.|tool:Reading login.ts|claude:Fixed.')
Check 'conversation: keeps only the newest' ((@(Read-Conversation $tail 2) | ForEach-Object text) -join '|' -eq 'Reading login.ts|Fixed.')
$w = [DeskSfx]::Make('chime'); $size = [BitConverter]::ToInt32($w, 40)
Check 'sound effects: valid wav' ([Text.Encoding]::ASCII.GetString($w, 0, 4) -eq 'RIFF' -and $size -eq $w.Length - 44 -and $size -eq 2 * [int](0.48 * 44100) -and -not [DeskSfx]::Make('nope'))
$pt = ConvertTo-PlainText "**Session 1** is done.`n`n- **1.** a ``fix```n| a | b |`n|---|---|`n| x | y |"
Check 'plain text from markdown' ($pt -eq ("Session 1 is done.`n" + [char]0x2022 + " 1. a fix`na  b`nx  y"))
# orchestrator notes: newest last, long text cut, only the last 30 kept (in a throwaway data folder)
$keep = $env:LOCALAPPDATA; $env:LOCALAPPDATA = Join-Path $env:TEMP "dh-test-$PID"; [void](New-Item -ItemType Directory "$env:LOCALAPPDATA\DeskHub" -Force)
try {
  1..31 | ForEach-Object { [void](powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'orchestrate.ps1') note "update $_") }
  [void](powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'orchestrate.ps1') note ('x' * 200))
  $n = @(Get-Content "$env:LOCALAPPDATA\DeskHub\orch-notes.json" -Raw | ConvertFrom-Json | ForEach-Object { $_ })   # PS 5.1 hands a JSON array over as one item
  Check 'orchestrator notes: newest kept, long cut' ($n.Count -eq 30 -and $n[0].text -eq 'update 3' -and $n[-1].text.Length -eq 92)
$od = Join-Path $env:LOCALAPPDATA 'DeskHub\orchestrator\o2'; [void](New-Item -ItemType Directory $od -Force)
Push-Location $od; [void](powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'orchestrate.ps1') note 'from two'); Pop-Location
$n = @(Get-Content "$env:LOCALAPPDATA\DeskHub\orch-notes.json" -Raw | ConvertFrom-Json | ForEach-Object { $_ })
Check 'orchestrator notes: tagged by orchestrator folder' ($n[-1].text -eq 'from two' -and $n[-1].orch -eq 'o2' -and $n[-2].orch -eq '')
Push-Location $od; [void](powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'orchestrate.ps1') orchestrator $env:TEMP sessions); Pop-Location
$rq = @(Get-ChildItem "$env:LOCALAPPDATA\DeskHub\orch-requests" -Filter *.json | ForEach-Object { Get-Content $_.FullName -Raw | ConvertFrom-Json })
[void](powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'orchestrate.ps1') orchestrator 'C:\no\such\folder' 2>&1); $bad = $LASTEXITCODE
Check 'orchestrator asks DeskHub for another' ($rq.Count -eq 1 -and $rq[0].model -eq 'claude' -and $rq[0].sessions -and $rq[0].by -eq 'o2' -and $rq[0].project -eq (Resolve-Path $env:TEMP).ProviderPath -and $bad -ne 0)
$agyTx = '{"type":"USER_INPUT","created_at":"2026-01-01T00:00:00Z","content":"<USER_REQUEST>\nfix it\n</USER_REQUEST>"}' + "`n" + '{"type":"RUN_COMMAND","created_at":"2026-01-01T00:00:01Z","command_line":"npm test"}' + "`n" + '{"type":"PLANNER_RESPONSE","created_at":"2026-01-01T00:00:02Z","content":"Done."}'
$cv = @(Read-OtherConversation $agyTx 'Antigravity')
Check 'Antigravity chat: you, tool, reply' ($cv.Count -eq 3 -and $cv[0].who -eq 'you' -and $cv[0].text -eq 'fix it' -and $cv[1].who -eq 'tool' -and $cv[2].who -eq 'agent' -and $cv[2].text -eq 'Done.')
$cxTx = '{"timestamp":"t0","type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"You are Codex"}]}}' + "`n" + '{"timestamp":"t0","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>x</environment_context>"}]}}' + "`n" + '{"timestamp":"t1","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"hello"}]}}' + "`n" + '{"timestamp":"t2","type":"response_item","payload":{"type":"function_call","name":"shell","arguments":"{\"command\":[\"bash\",\"-lc\",\"ls\"]}"}}' + "`n" + '{"timestamp":"t3","type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Hi there"}]}}'
$cv = @(Read-OtherConversation $cxTx 'Codex')
Check 'Codex chat: you, tool, reply' ($cv.Count -eq 3 -and $cv[0].text -eq 'hello' -and $cv[1].who -eq 'tool' -and $cv[1].text -match 'ls' -and $cv[2].text -eq 'Hi there')
Check 'Codex helper daemon is not a session' (-not (Get-AgentKind 'codex.exe' 'C:\x\codex.exe' 'codex.exe app-server daemon pid-update-loop') -and (Get-AgentKind 'codex.exe' 'C:\x\codex.exe' 'codex.exe') -eq 'Codex')
$cd = Read-CodexDetail $cxTx
Check 'Codex card: task and reply from messages' ($cd.task -eq 'hello' -and $cd.summary -eq 'Hi there')
$ad = Read-AgyDetail '{"type":"RUN_COMMAND","status":"WAITING","created_at":"2026-01-01T00:00:00Z","command_line":"npm test"}'
Check 'Antigravity approval: what it wants to run' ($ad.approval -match 'npm test' -and -not $ad.busy)
$ad = Read-AgyDetail '{"type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-01-01T00:00:00Z","content":"ok"}'
Check 'Antigravity: no approval when done' (-not $ad.approval)
} finally { Remove-Item $env:LOCALAPPDATA -Recurse -Force -ErrorAction SilentlyContinue; $env:LOCALAPPDATA = $keep }
# the pill's markdown: drawn from island.ps1's own functions
Add-Type -AssemblyName PresentationFramework
$brush = { param($h) New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($h)) }; $muted = & $brush '#99FFFFFF'
$isl = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'island.ps1')); $ma = $isl.IndexOf('$mdText = '); Invoke-Expression $isl.Substring($ma, $isl.IndexOf('function New-ChatLine') - $ma)
$mdv = New-Markdown "## Head`nSee [docs](https://example.com) and **b**`n- item`n| A | B |`n|---|---|`n| 1 | 2 |"
Check 'markdown: heading, link, list, table' ($mdv.Children.Count -eq 4 -and $mdv.Children[0].FontWeight -eq 'SemiBold' -and @($mdv.Children[1].Inlines | Where-Object { $_ -is [Windows.Documents.Hyperlink] }).Count -eq 1 -and $mdv.Children[3].Child.RowDefinitions.Count -eq 2)
$mdv = New-Markdown "open [x](file:///C:/Windows/notepad.exe)"
Check 'markdown: local links are not clickable' (@($mdv.Children[0].Inlines | Where-Object { $_ -is [Windows.Documents.Hyperlink] }).Count -eq 0)
if ($fail) { "$fail failed"; exit 1 } else { 'all passed' }
