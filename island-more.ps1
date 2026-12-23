# The island's ask box, morning summary, drop shelf, lyrics, sound bars and look. Loaded by island.ps1, whose pills and helpers it uses.
$dataDir = Join-Path $env:LOCALAPPDATA 'DeskHub'; [void](New-Item -ItemType Directory -Force $dataDir)
function Read-Data([string]$name) { try { Get-Content (Join-Path $dataDir $name) -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch { $null } }
function Save-Data([string]$name, $value) { [IO.File]::WriteAllText((Join-Path $dataDir $name), (ConvertTo-Json $value -Depth 4)) }

# slow work (web, file search, app list) on other threads; $then gets the result on a later tick
$pool = [RunspaceFactory]::CreateRunspacePool(1, 5); $pool.ApartmentState = 'STA'; $pool.Open()
$script:jobs = New-Object Collections.ArrayList
function Start-Back([scriptblock]$work, $arg, [scriptblock]$then) {
  $ps = [PowerShell]::Create(); $ps.RunspacePool = $pool; [void]$ps.AddScript($work.ToString()).AddArgument($arg)
  [void]$script:jobs.Add(@{ ps = $ps; job = $ps.BeginInvoke(); then = $then; arg = $arg })
}
function Receive-Back {
  foreach ($j in @($script:jobs)) {
    if (-not $j.job.IsCompleted) { continue }
    $script:jobs.Remove($j); $out = @(try { $j.ps.EndInvoke($j.job) } catch { }); $j.ps.Dispose()   # @() outside: a single result must stay a list
    & $j.then $out $j.arg
  }
}

# --- look: colour, size, see-through; remembered for next time
$looks = [ordered]@{ Black = '#000000'; Graphite = '#26262A'; Midnight = '#0B1B3A'; Plum = '#2A1038'; Forest = '#0C2A1C' }
$glass = [ordered]@{ Solid = 242; Soft = 230; Glass = 215 }   # no thinner: white text must stay readable over a white wallpaper
$sizes = [ordered]@{ S = 1.1; M = 1.3; L = 1.5 }
$script:look = @{ colour = 'Black'; glass = 'Solid'; size = 'M'; lyrics = $false; vibe = $true; style = 'Bars' }
$savedLook = Read-Data 'look.json'
foreach ($k in @($look.Keys)) { if ($savedLook -and $null -ne $savedLook.$k) { $look[$k] = $savedLook.$k } }
if (-not $looks.Contains("$($look.colour)")) { $look.colour = 'Black' }; if (-not $glass.Contains("$($look.glass)")) { $look.glass = 'Solid' }; if (-not $sizes.Contains("$($look.size)")) { $look.size = 'M' }
function Set-Look {
  $c = [Windows.Media.ColorConverter]::ConvertFromString($looks[$look.colour]); $a = [byte]$glass[$look.glass]
  $pillBg.Color = [Windows.Media.Color]::FromArgb($a, $c.R, $c.G, $c.B)
  $pillHover.Color = [Windows.Media.Color]::FromArgb($a, $c.R + 24, $c.G + 24, $c.B + 26)
  if ($script:scale -ne $sizes[$look.size]) { Set-Scale $sizes[$look.size] }
  foreach ($b in $lookBtns) {
    $on = $look[$b.Tag[0]] -eq $b.Tag[1]
    if ($b.Tag[0] -eq 'colour') { $b.Content.StrokeThickness = if ($on) { 2.5 } else { 1 }; $b.Content.Stroke = if ($on) { $white } else { $grey } } else { $b.Background = if ($on) { $blue } else { $chip } }
  }
}
$lookBtns = New-Object Collections.ArrayList
$lookRow = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
foreach ($set in @('colour', $looks), @('size', $sizes), @('glass', $glass)) {
  foreach ($name in @($set[1].Keys)) {
    $b = New-Object Windows.Controls.Button -Property @{ Tag = @($set[0], $name); ToolTip = $name; Padding = '7,4'; FontSize = 11.5; FontWeight = 'Normal'; Margin = '0,0,4,0'; Background = $chip }
    if ($set[0] -eq 'colour') { $b.Padding = '3'; $b.Margin = '0,0,2,0'; $b.Background = $clear; $b.Content = New-Object Windows.Shapes.Ellipse -Property @{ Width = 20; Height = 20; Fill = (& $brush $looks[$name]) } } else { $b.Content = $name }
    [Windows.Automation.AutomationProperties]::SetName($b, "$($set[0]) $name")
    $b.Add_Click({ param($x) $look[$x.Tag[0]] = $x.Tag[1]; Set-Look; Save-Data 'look.json' $look; Update-Island })
    [void]$lookBtns.Add($b); [void]$lookRow.Children.Add($b)
  }
  $lookRow.Children[$lookRow.Children.Count - 1].Margin = '0,0,12,0'
}
# --- settings: a page of the main pill, opened with its Settings button; leaving the pill brings the usual page back
$SetBox = New-Object Windows.Controls.StackPanel -Property @{ Visibility = 'Collapsed' }
$setTop = New-Object Windows.Controls.DockPanel
$setBack = New-Object Windows.Controls.Button -Property @{ Content = 'Back'; Padding = '10,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip }; $setBack.Add_Click({ Show-Settings $false })
[Windows.Controls.DockPanel]::SetDock($setBack, 'Right'); [void]$setTop.Children.Add($setBack); [void]$setTop.Children.Add((New-Text 'Settings' 14 $white $true)); [void]$SetBox.Children.Add($setTop)
function Show-Settings([bool]$on) {
  if ([bool]$script:setOpen -eq $on) { return }; $script:setOpen = $on
  $HubMain.Visibility = if ($on) { 'Collapsed' } else { 'Visible' }; $SetBox.Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
  if ($on) { Sync-Settings }; Update-Island
}
function New-SetHead([string]$t) { $h = New-Text $t 12 $muted $false; $h.Margin = '0,14,0,6'; [void]$SetBox.Children.Add($h) }
# a line of text with a button at its end
function New-SetRow([string]$label, [string]$button, [scriptblock]$do) {
  $dp = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,6' }
  $b = New-Object Windows.Controls.Button -Property @{ Content = $button; Padding = '10,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; Margin = '10,0,0,0' }; $b.Add_Click($do)
  [Windows.Automation.AutomationProperties]::SetName($b, "setting $label")
  $t = New-Text $label 12.5 $white $false; [Windows.Controls.DockPanel]::SetDock($b, 'Right'); [void]$dp.Children.Add($b); [void]$dp.Children.Add($t); [void]$SetBox.Children.Add($dp)
  @{ Text = $t; Btn = $b }
}
New-SetHead 'Look'; [void]$SetBox.Children.Add($lookRow)

# --- ask box: open an app or file, do a sum, or give Claude Code a task in one of your projects
$findP = New-Pill 'find' 420 360
$findP.Title.Text = 'Ask'; $findP.Dot.Fill = $blue
$findGrid = New-Object Windows.Controls.Grid -Property @{ Margin = '0,0,0,6' }
$FindBox = New-Object Windows.Controls.TextBox -Property @{ Background = $tile; Foreground = $white; CaretBrush = $white; BorderThickness = 0; Padding = '10,8'; FontSize = 15 }
[Windows.Automation.AutomationProperties]::SetName($FindBox, 'Ask')
$findHint = New-Text 'App, file, sum or a task for Claude' 15 $muted $false; $findHint.IsHitTestVisible = $false; $findHint.Margin = '13,0,0,0'
[void]$findGrid.Children.Add($FindBox); [void]$findGrid.Children.Add($findHint)
$FindRows = New-Object Windows.Controls.StackPanel
[void]$findP.Detail.Children.Add($findGrid); [void]$findP.Detail.Children.Add($FindRows)
$script:findOpen = $false; $script:apps = @(); $script:appsAt = [datetime]::MinValue; $script:found = @(); $script:hits = @(); $script:pick = 0
function Open-Find {
  if ($script:findOpen) { Close-Find $true; return }
  Close-Reply; $f = [DeskNative]::Foreground(); if ($f -ne [long]$script:hwndIsland) { $script:backTo = $f }
  $script:findOpen = $true; $findP.force = $true; $FindBox.Text = ''; $script:found = @(); Update-Find
  if (((Get-Date) - $script:appsAt).TotalMinutes -gt 10) {   # apps get installed and removed
    $script:appsAt = Get-Date
    Start-Back { foreach ($i in (New-Object -ComObject Shell.Application).NameSpace('shell:AppsFolder').Items()) { @{ name = $i.Name; id = $i.Path } } } $null {
      param($r) if ($r.Count) { $script:apps = $r }; if ($script:findOpen) { Update-Find; Sync-Size } }
  }
  Update-Island; $script:showBeat = 0
  [IslandWin]::SetActivatable($script:hwndIsland, $true); if (-not $win.Activate()) { [void][DeskNative]::Focus([long]$script:hwndIsland) }
  [void]$FindBox.Focus(); [void][Windows.Input.Keyboard]::Focus($FindBox)
}
function Close-Find([bool]$back) {
  if (-not $script:findOpen) { return }
  $script:findOpen = $false; $findP.force = $false; $findDelay.Stop()
  [IslandWin]::SetActivatable($script:hwndIsland, $false)
  if ($back -and $script:backTo) { [void][DeskNative]::Focus($script:backTo) }
  Update-Island
}
function Update-Find {
  $t = $FindBox.Text.Trim(); $list = New-Object Collections.ArrayList
  if ($t) {
    $sum = Get-Sum $t; if ($sum) { [void]$list.Add(@{ glyph = 0xE8EF; text = "= $sum"; right = 'copy'; kind = 'copy'; arg = $sum }) }
    foreach ($a in @(Find-Apps $script:apps $t)) { [void]$list.Add(@{ glyph = 0xECAA; text = $a.name; right = 'app'; kind = 'app'; arg = $a.id }) }
    foreach ($f in $script:found) { [void]$list.Add(@{ glyph = 0xE8A5; text = (Split-Path -Leaf $f); right = (Split-Path -Leaf (Split-Path $f)); kind = 'file'; arg = $f }) }
    $i = 0; foreach ($p in @($script:state.projects | Where-Object { $_ -and -not $sum } | Select-Object -First 3)) { [void]$list.Add(@{ glyph = 0xE756; text = "Claude: $t"; right = "in $p"; kind = 'claude'; arg = $i++ }) }
  }
  $script:hits = $list; $script:pick = 0; $FindRows.Children.Clear(); $n = 0
  foreach ($h in $list) {
    $row = New-Object Windows.Controls.Border -Property @{ Background = $clear; CornerRadius = 8; Padding = '10,7'; Tag = $n++; Cursor = 'Hand'; ToolTip = $(if ($h.kind -eq 'file') { $h.arg }) }
    $dp = New-Object Windows.Controls.DockPanel
    $g = New-Text (G $h.glyph) 13 $muted $false; $g.FontFamily = $iconFont; $g.Width = 24; [void]$dp.Children.Add($g)
    $r = New-Text $h.right 11.5 $muted $false; $r.Margin = '10,0,0,0'; $r.MaxWidth = 130; [Windows.Controls.DockPanel]::SetDock($r, 'Right'); [void]$dp.Children.Add($r)
    [void]$dp.Children.Add((New-Text $h.text 13 $white $false)); $row.Child = $dp
    $row.Add_MouseMove({ param($x) if ($script:pick -ne $x.Tag) { $script:pick = $x.Tag; Show-Pick } })   # not MouseEnter: that also fires when the list appears under a still mouse
    $row.Add_MouseLeftButtonUp({ param($x) $script:pick = $x.Tag; Invoke-Find })
    [void]$FindRows.Children.Add($row)
  }
  Show-Pick
}
function Show-Pick { foreach ($r in $FindRows.Children) { $r.Background = if ($r.Tag -eq $script:pick) { $chip } else { $clear } } }
function Invoke-Find {
  if ($script:pick -ge $script:hits.Count) { return }
  $h = $script:hits[$script:pick]; $task = $FindBox.Text.Trim(); Close-Find ($h.kind -in 'copy', 'claude')   # what an app or file opens takes the keyboard itself
  try {
    switch ($h.kind) {
      'copy' { [Windows.Clipboard]::SetText($h.arg) }   # the island then says "Copied" by itself
      'app' { Start-Process explorer.exe "shell:AppsFolder\$($h.arg)" }
      'file' { Start-Process -FilePath $h.arg }
      'claude' { $c = New-Object Net.WebClient; $c.Encoding = [Text.Encoding]::UTF8; [void]$c.UploadStringTaskAsync("$api/newsession?i=$($h.arg)", 'POST', $task); Show-Notice "Starting Claude $($h.right)" '' $green 3; Update-Island }
    }
  } catch { Show-Notice "Couldn't open $($h.text)" '' $red 3; Update-Island }
}
$FindBox.Add_PreviewKeyDown({ param($x, $e)
  $e.Handled = $true
  switch ("$($e.Key)") {
    'Escape' { Close-Find $true }
    'Return' { Invoke-Find }
    'Down' { $script:pick = [Math]::Min($script:pick + 1, [Math]::Max(0, $script:hits.Count - 1)); Show-Pick }
    'Up' { $script:pick = [Math]::Max(0, $script:pick - 1); Show-Pick }
    default { $e.Handled = $false }
  }
})
# files are looked up once the typing pauses
$findDelay = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(150) }
$findDelay.Add_Tick({ $findDelay.Stop()
  # the insides of programs are left out of the results
  $sql = Get-FileQuery $FindBox.Text; if (-not $sql -or (Get-Sum $FindBox.Text)) { return }
  Start-Back { param($a) $c = New-Object Data.OleDb.OleDbConnection "Provider=Search.CollatorDSO;Extended Properties='Application=Windows'"; $c.Open(); $q = $c.CreateCommand(); $q.CommandText = $a.sql; $q.CommandTimeout = 5; $r = $q.ExecuteReader(); $n = 0; while ($n -lt 4 -and $r.Read()) { $f = "$($r[0])"; if ($f -notmatch '\\(node_modules|AppData|site-packages|__pycache__|\.[^\\]+)\\') { $f; $n++ } }; $c.Close() } @{ sql = $sql; text = $FindBox.Text } {
    param($r, $a) if ($r.Count -and $script:findOpen -and $FindBox.Text -eq $a.text) { $keep = $script:pick; $script:found = $r; Update-Find; $script:pick = $keep; Show-Pick; Sync-Size } }
})
$FindBox.Add_TextChanged({
  $findHint.Visibility = if ($FindBox.Text) { 'Collapsed' } else { 'Visible' }
  if ($script:findOpen) { $script:found = @(); Update-Find; Sync-Size; $findDelay.Stop(); $findDelay.Start() }
})
[AskKey]::Start(); $script:askSeen = 0

# --- morning summary: once a day when you first sit down; "Today" in the hub opens it any time
$dayP = New-Pill 'day' 400 260
$dayP.Dot.Fill = $amber
$DayWx = New-Text '' 12.5 $white $false
$DayRows = New-Object Windows.Controls.StackPanel
$dayX = New-Object Windows.Controls.Button -Property @{ Content = 'Got it'; Margin = '0,12,0,0'; HorizontalAlignment = 'Left'; Background = $blue }
$dayX.Add_Click({ Close-Day; Update-Island })
foreach ($e in $DayWx, $DayRows, $dayX) { [void]$dayP.Detail.Children.Add($e) }
$script:dayOpen = $false; $script:dayWas = Read-Data 'day.json'
$script:leftOver = @($script:dayWas.agents | Where-Object { $_ })   # what was running when DeskHub last stopped, usually yesterday
function Close-Day { $script:dayOpen = $false; $dayP.force = $false; $script:leftOver = @() }
function Add-DayRow([string]$left, [string]$text, $colour) {
  $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,2,0,2' }
  $l = New-Text $left 12 $colour $false; $l.Width = 84; [void]$row.Children.Add($l); [void]$row.Children.Add((New-Text $text 12.5 $white $false)); [void]$DayRows.Children.Add($row)
}
function Show-Day {
  $now = Get-Date; $s = $script:state; if (-not $s) { return }
  $script:dayOpen = $true; $dayP.force = $true; $script:dayUntil = $now.AddSeconds(90); $script:daySeen = $false
  $dayP.Title.Text = if ($now.Hour -lt 12) { 'Good morning' } elseif ($now.Hour -lt 17) { 'Good afternoon' } else { 'Good evening' }
  $dayP.Right.Text = $now.ToString('dddd d MMMM'); $DayWx.Visibility = 'Collapsed'
  Set-Mini $dayP -glyph (G 0xE706) -color $amber
  $DayRows.Children.Clear()
  if ($s.calendar.configured) {
    [void]$DayRows.Children.Add((New-Label 'Today'))
    $evs = @($s.calendar.events | Where-Object { $_ } | Where-Object { $st = [datetime]$_.start; $en = [datetime]$_.end; if ($_.allDay) { $st.Date -le $now.Date -and $en -gt $now.Date } else { $st.Date -eq $now.Date -and $en -gt $now } })
    foreach ($e in $evs | Select-Object -First 6) { Add-DayRow $(if ($e.allDay) { 'all day' } else { ([datetime]$e.start).ToString('h:mm tt') }) $e.title $muted }
    if ($evs.Count -gt 6) { Add-DayRow '' "and $($evs.Count - 6) more" $muted } elseif (-not $evs.Count) { Add-DayRow '' $(if ($s.calendar.error) { "The calendar didn't load" } else { 'No meetings left today' }) $muted }
  }
  if ($script:timers.Count) {
    [void]$DayRows.Children.Add((New-Label 'Reminders'))
    foreach ($t in @($script:timers | Sort-Object { $_.end } | Select-Object -First 4)) { Add-DayRow $t.end.ToString('h:mm tt') $t.label $amber }
  }
  $open = @($s.agents | Where-Object { $_ -and ($_.waiting -or $_.status -eq 'working') } | ForEach-Object { @{ name = (Get-Name $_); task = $_.task; state = $(if ($_.status -eq 'working') { 'working' } else { 'waiting' }) } })
  $names = @($open | ForEach-Object { $_.name }); $open += @($script:leftOver | Where-Object { $names -notcontains $_.name } | ForEach-Object { @{ name = $_.name; task = $_.task; state = 'stopped' } })
  if ($open.Count) {
    [void]$DayRows.Children.Add((New-Label 'Left unfinished'))
    foreach ($a in $open | Select-Object -First 5) { Add-DayRow $a.state "$($a.name)$(if ($a.task) { ": $($a.task)" })" $(if ($a.state -eq 'waiting') { $blue } else { $muted }) }
  }
  Start-Back {
    param($loc) $ProgressPreference = 'SilentlyContinue'; $get = { param($u) Invoke-RestMethod $u -TimeoutSec 8 -UseBasicParsing }
    $inv = [Globalization.CultureInfo]::InvariantCulture; $lat = $loc.lat; $lon = $loc.lon
    if ($null -eq $lat -and $loc.city) { $g = (& $get "https://geocoding-api.open-meteo.com/v1/search?count=1&name=$([uri]::EscapeDataString($loc.city))").results[0]; $lat = $g.latitude; $lon = $g.longitude }
    if ($null -eq $lat) { $g = & $get 'https://ipapi.co/json/'; $lat = $g.latitude; $lon = $g.longitude }   # as the dashboard does: about where the internet connection is
    & $get "https://api.open-meteo.com/v1/forecast?latitude=$(([double]$lat).ToString($inv))&longitude=$(([double]$lon).ToString($inv))&timezone=auto&forecast_days=1&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max"
  } $s.location {
    param($r) $w = $r | Select-Object -First 1; if (-not $w.current) { return }
    $DayWx.Visibility = 'Visible'; $DayWx.Text = "$([Math]::Round($w.current.temperature_2m))° $(Get-WeatherText $w.current.weather_code)  ·  high $([Math]::Round($w.daily.temperature_2m_max[0]))°  low $([Math]::Round($w.daily.temperature_2m_min[0]))°$(if ($w.daily.precipitation_probability_max[0] -ge 40) { "  ·  rain $($w.daily.precipitation_probability_max[0])%" })"
    if ($script:dayOpen) { Sync-Size }
  }
  $script:showBeat = 0
}
# remembers which sessions are at work or waiting for you; a shorter list counts only after 15 s, so a shutdown that ends them first doesn't wipe it
function Watch-Day([bool]$quiet) {
  $now = Get-Date; $today = $now.ToString('yyyy-MM-dd')
  if ($script:dayWas.date -ne $today -and $now.Hour -ge 5 -and -not $quiet -and -not $script:allHidden -and -not $script:findOpen -and [DeskNative]::IdleSeconds() -lt 5) { $script:dayWas = @{ date = $today }; Show-Day }
  $open = @($script:state.agents | Where-Object { $_ -and ($_.waiting -or $_.status -eq 'working') } | ForEach-Object { @{ name = (Get-Name $_); task = $_.task } })
  $sig = "$($script:dayWas.date)|" + (($open | ForEach-Object { "$($_.name)/$($_.task)" }) -join '|')
  if ($sig -eq $script:daySig) { $script:dayLess = $null; return }
  if ($open.Count -lt $script:dayCount) { if (-not $script:dayLess) { $script:dayLess = $now }; if (($now - $script:dayLess).TotalSeconds -lt 15) { return } }
  $script:daySig = $sig; $script:dayCount = $open.Count; $script:dayLess = $null
  Save-Data 'day.json' @{ date = $script:dayWas.date; agents = $open }
}
# reminders outlive a restart; one that came due meanwhile rings at the start
function Save-Timers { Save-Data 'reminders.json' @($script:timers | ForEach-Object { @{ label = $_.label; end = $_.end.ToString('o') } }) }
foreach ($t in @(Read-Data 'reminders.json' | ForEach-Object { $_ } | Where-Object { $_.end })) { [void]$script:timers.Add(@{ label = "$($t.label)"; end = [datetime]$t.end }) }

# the hub's way in to both
$AskBtn = New-Object Windows.Controls.Button -Property @{ Content = 'Ask'; Margin = '8,0,0,0' }; $AskBtn.Add_Click({ Open-Find })
$DayBtn = New-Object Windows.Controls.Button -Property @{ Content = 'Today'; Margin = '8,0,0,0'; HorizontalAlignment = 'Left' }; $DayBtn.Add_Click({ Show-Day; Update-Island })
[void]$hubRow.Children.Add($AskBtn); [void]$hubRow.Children.Add($DayBtn)

# --- drop shelf: drop files on the island, drag them out again later. The files stay where they are; the shelf only remembers them until DeskHub restarts
$shelfP = New-Pill 'shelf' 420 240
$shelfHead = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,6' }
$shelfX = New-Object Windows.Controls.Button -Property @{ Content = 'Clear'; Padding = '9,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; Margin = '6,0,0,0' }
$shelfX.Add_Click({ $script:shelf.Clear(); Update-Island })
$shelfAll = New-Object Windows.Controls.Border -Property @{ Background = $chip; CornerRadius = 10; Padding = '9,4'; Cursor = 'Hand'; Child = (New-Text 'Drag all' 12 $white $false) }; Enable-Drag $shelfAll
foreach ($e in $shelfX, $shelfAll) { [Windows.Controls.DockPanel]::SetDock($e, 'Right'); [void]$shelfHead.Children.Add($e) }
[void]$shelfHead.Children.Add((New-Text 'Shelf' 13 $white $true))
$ShelfRows = New-Object Windows.Controls.StackPanel
$shelfHint = New-Text 'Drag into any app or folder · double-click to open' 11.5 $muted $false; $shelfHint.Margin = '0,6,0,0'
foreach ($e in $shelfHead, $ShelfRows, $shelfHint) { [void]$shelfP.Detail.Children.Add($e) }
$script:shelf = New-Object Collections.ArrayList; $script:dragSeen = [datetime]::MinValue
function Get-FileIcon([string]$path) {
  try {
    $i = [Drawing.Icon]::ExtractAssociatedIcon($path)   # fails for folders and network files: they get a plain symbol
    try { $b = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($i.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()); $b.Freeze(); return $b } finally { $i.Dispose() }
  } catch { return $null }
}
function Add-Shelf([string[]]$paths) {
  foreach ($p in $paths) {
    if (-not $p -or @($script:shelf | Where-Object { $_.path -eq $p }).Count) { continue }
    [void]$script:shelf.Insert(0, @{ path = $p; icon = (Get-FileIcon $p) })
  }
  while ($script:shelf.Count -gt 12) { $script:shelf.RemoveAt(12) }
}
function Update-Shelf($extra, $now) {
  $dragging = ($now - $script:dragSeen).TotalSeconds -lt 1.2
  foreach ($f in @($script:shelf)) { if (-not (Test-Path -LiteralPath $f.path)) { $script:shelf.Remove($f) } }   # moved or deleted since
  if (-not $script:shelf.Count -and -not $dragging) { $script:shelfSig = ''; return }
  $n = $script:shelf.Count
  $shelfP.Dot.Fill = $blue; $shelfP.Right.Text = if ($dragging) { '' } else { 'drag out' }
  $shelfP.Title.Text = if ($dragging) { 'Drop to keep here' } elseif ($n -eq 1) { Split-Path -Leaf $script:shelf[0].path } else { "$n files" }
  $shelfP.Border.BorderBrush = if ($dragging) { $blue } else { $edge }
  Set-Mini $shelfP -glyph (G 0xE8B7) -color $blue -text "$n" -textColor $muted
  $sig = ($script:shelf | ForEach-Object { $_.path }) -join '|'
  if ($sig -ne $script:shelfSig) {
    $script:shelfSig = $sig; $ShelfRows.Children.Clear(); $shelfAll.Tag = @($script:shelf | ForEach-Object { $_.path })
    foreach ($f in $script:shelf) {
      $row = New-Object Windows.Controls.Border -Property @{ Background = $clear; CornerRadius = 8; Padding = '6,4'; Margin = '-6,0,-6,0'; Tag = $f.path; Cursor = 'Hand'; ToolTip = $f.path }
      $dp = New-Object Windows.Controls.DockPanel
      $el = if ($f.icon) { New-Object Windows.Controls.Image -Property @{ Source = $f.icon; Width = 20; Height = 20 } } else { New-Text (G 0xE8B7) 16 $muted $false }
      if (-not $f.icon) { $el.FontFamily = $iconFont; $el.Width = 20 }
      $el.Margin = '0,0,10,0'; [void]$dp.Children.Add($el)
      $x = New-Object Windows.Controls.Button -Property @{ Content = (G 0xE711); FontFamily = $iconFont; FontSize = 10; Padding = '7,5'; Tag = $f; Margin = '10,0,0,0'; ToolTip = 'Take off the shelf (the file stays)'; Background = $clear }
      $x.Add_Click({ param($b) $script:shelf.Remove($b.Tag); Update-Island })
      [Windows.Controls.DockPanel]::SetDock($x, 'Right'); [void]$dp.Children.Add($x); [void]$dp.Children.Add((New-Text (Split-Path -Leaf $f.path) 12.5 $white $false))
      $row.Child = $dp; Enable-Drag $row
      $row.Add_MouseEnter({ param($b) $b.Background = $rowHover }); $row.Add_MouseLeave({ param($b) $b.Background = $clear })
      [void]$ShelfRows.Children.Add($row)
    }
  }
  $extra.after += $shelfP
}
# Copy or a link, never Move: the app dragged from would delete its file
function Get-DropEffect($e) { if (-not $e.Data.GetDataPresent('FileDrop') -or $script:dragOut) { 'None' } elseif ($e.AllowedEffects -band [Windows.DragDropEffects]::Copy) { 'Copy' } else { 'Link' } }
$win.AllowDrop = $true
$win.Add_PreviewDragOver({ param($x, $e)
  $e.Handled = $true; $e.Effects = Get-DropEffect $e; if ($e.Effects -eq 'None') { return }
  $new = ((Get-Date) - $script:dragSeen).TotalSeconds -ge 1.2; $script:dragSeen = Get-Date; Set-Promote 'shelf' 1.2
  if ($new) { Update-Island }
})
$win.Add_PreviewDrop({ param($x, $e)
  $e.Handled = $true; $e.Effects = Get-DropEffect $e; if ($e.Effects -eq 'None') { return }
  Add-Shelf @($e.Data.GetData('FileDrop')); $script:dragSeen = [datetime]::MinValue; $script:mainKey = 'shelf'; Set-Promote 'shelf' 3; Update-Island
})

# --- lyrics and sound bars, moved on 25 times a second, only while a song plays and the island is on show
$LyricNow = New-Text '' 14 $white $true; $LyricNow.TextWrapping = 'Wrap'; $LyricNow.Height = 40; $LyricNow.TextAlignment = 'Center'; $LyricNow.ToolTip = 'Lyrics from lrclib.net'
$LyricNext = New-Text '' 12 $muted $false; $LyricNext.Height = 18; $LyricNext.TextAlignment = 'Center'; $LyricNext.Margin = '0,0,0,8'
$LyricBtn = New-Object Windows.Controls.Button -Property @{ Padding = '9,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; HorizontalAlignment = 'Center'; Margin = '0,10,0,0'; ToolTip = 'Lyrics come from lrclib.net, which is sent the song and artist name' }
$LyricBtn.Add_Click({ $look.lyrics = -not $look.lyrics; Save-Data 'look.json' $look; Update-Island })
$music.Detail.Children.Insert(2, $LyricNow); $music.Detail.Children.Insert(3, $LyricNext); # under the cover and title
$VibeBtn = New-Object Windows.Controls.Button -Property @{ Padding = '9,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; Margin = '8,10,0,0'; ToolTip = 'The song drawn on the wallpaper, in the colour of its cover' }
$VibeBtn.Add_Click({ $look.vibe = -not $look.vibe; Save-Data 'look.json' $look; Update-Island })
$songRow = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; HorizontalAlignment = 'Center' }
[void]$songRow.Children.Add($LyricBtn); [void]$songRow.Children.Add($VibeBtn); [void]$music.Detail.Children.Add($songRow)
Import-Native 'vibe'; $script:covers = @(0); $script:vibeError = ''
$styleRow = New-Object Windows.Controls.WrapPanel -Property @{ HorizontalAlignment = 'Center'; Margin = '0,8,0,0' }
foreach ($name in [Vibe]::Styles + 'Mix') {
  $b = New-Object Windows.Controls.Button -Property @{ Content = $name; Tag = $name; Padding = '7,4'; FontSize = 11.5; FontWeight = 'Normal'; Margin = '2,0,2,4'; Background = $chip }
  if ($name -eq 'Mix') { $b.ToolTip = 'A different style for each song' }
  [Windows.Automation.AutomationProperties]::SetName($b, "vibe $name")
  $b.Add_Click({ param($x) $look.style = $x.Tag; Save-Data 'look.json' $look; Update-Island }); [void]$styleRow.Children.Add($b)
}
[void]$music.Detail.Children.Add($styleRow)
if ($look.style -notin [Vibe]::Styles + 'Mix') { $look.style = 'Bars' }
function Update-Vibe($m) {
  $VibeBtn.Content = if ($look.vibe) { 'Turn vibe off' } else { 'Turn vibe on' }
  $styleRow.Visibility = if ($look.vibe) { 'Visible' } else { 'Collapsed' }
  foreach ($b in $styleRow.Children) { $b.Background = if ($b.Tag -eq $look.style) { $blue } else { $chip } }
  if ($look.vibe -and (Test-Vibe $m $script:covers) -and [Windows.SystemParameters]::ClientAreaAnimation) {   # animations turned off in Windows' accessibility settings
    $c = [Windows.Media.ColorConverter]::ConvertFromString($(if ($m.color) { $m.color } else { '#8B5CF6' }))
    [Vibe]::Show([SoundBars]::Spectrum, $c.R, $c.G, $c.B, $join.X, @($join.Main, $join.Other | Where-Object { $_ } | ForEach-Object { $_.X + $_.Width / 2 }), (Get-VibeStyle $look.style "$($m.title)$($m.artist)" ([Vibe]::Styles)))
  } else { [Vibe]::Hide() }
  if ([Vibe]::Error -ne $script:vibeError) { $script:vibeError = [Vibe]::Error; Add-Content (Join-Path $env:TEMP 'deskhub-island.log') "$(Get-Date -f s) vibe: $script:vibeError" }
}
$MainBars = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Height = 14; VerticalAlignment = 'Center'; Margin = '10,0,0,0' }
foreach ($i in 1..5) { [void]$MainBars.Children.Add((New-Bar)) }
[Windows.Controls.DockPanel]::SetDock($MainBars, 'Right'); $music.Compact.Children.Insert(2, $MainBars)
$script:songs = @{}; $script:lines = @(); $script:lineAt = -1; $script:songKey = ''
function Update-Song($m) {
  $LyricBtn.Content = if ($look.lyrics) { 'Turn lyrics off' } else { 'Show lyrics' }
  $key = if ($look.lyrics) { "$($m.app)|$($m.title)|$($m.artist)" } else { '' }
  if ($key -ne $script:songKey) {
    $script:songKey = $key; $script:lineAt = -1
    if ($script:songs.Count -gt 50) { $script:songs.Clear() }
    if ($key -and -not $script:songs.ContainsKey($key)) {
      $script:songs[$key] = @(); $q = Get-SongQuery $m
      if ($q) {
        $q.key = $key; $q.length = [double]$m.duration
        Start-Back { param($q)
          $w = New-Object Net.WebClient; $w.Encoding = [Text.Encoding]::UTF8; $w.Headers['User-Agent'] = 'DeskHub'
          $all = $w.DownloadString("https://lrclib.net/api/search?artist_name=$([uri]::EscapeDataString($q.artist))&track_name=$([uri]::EscapeDataString($q.title))") | ConvertFrom-Json
          # another recording's timing would drift, so the length must match
          $all | Where-Object { $_.syncedLyrics -and ($q.length -le 0 -or [Math]::Abs($_.duration - $q.length) -le 4) } | Sort-Object { [Math]::Abs($_.duration - $q.length) } | Select-Object -First 1 -ExpandProperty syncedLyrics
        } $q { param($r, $a) if ($r.Count) { $script:songs[$a.key] = @(ConvertFrom-Lrc "$($r[0])"); $script:lineAt = -1 } }
      }
    }
  }
  $script:lines = if ($key) { @($script:songs[$key]) } else { @() }
  $has = $script:lines.Count -gt 0
  $LyricNow.Visibility = $LyricNext.Visibility = if ($has) { 'Visible' } else { 'Collapsed' }
  if ($has) { Step-Lyric } else { $LyricNow.Text = [Vibe]::Line = '' }
  $music.Title.Text = if ($has -and $m.playing) { $LyricNow.Text } elseif ($script:artSource) { $m.title } else { "♫  $($m.title)" }
  $music.Title.Width = if ($has -and $m.playing) { 250 } else { [double]::NaN }; $music.Title.MaxWidth = if ($has) { 250 } else { 190 }   # one width, so the pill doesn't resize with every line
  $MainBars.Visibility = if ($m.playing) { 'Visible' } else { 'Collapsed' }
  if ($m.playing -and -not $script:allHidden) { [SoundBars]::Start(); if (-not $beat.IsEnabled) { $beat.Start() } } else { Stop-Beat }
  Update-Vibe $m
}
function Stop-Beat { [Vibe]::Hide(); if ($beat.IsEnabled) { $beat.Stop(); [SoundBars]::Stop() } }
function Step-Lyric {
  $m = $script:state.media; if (-not $m) { return }
  $pos = [double]$m.position; if ($m.playing) { $pos += ((Get-Date) - [datetime]$m.at).TotalSeconds }
  $i = -1; while ($i + 1 -lt $script:lines.Count -and $script:lines[$i + 1].t -le $pos + 0.15) { $i++ }
  if ($i -eq $script:lineAt -and $LyricNow.Text) { return }
  $script:lineAt = $i
  $LyricNow.Text = if ($i -ge 0 -and $script:lines[$i].text) { $script:lines[$i].text } else { [string][char]0x266A }
  [Vibe]::Line = $LyricNow.Text.Trim([char]0x266A)   # nothing on the wallpaper between verses
  $LyricNext.Text = if ($i + 1 -lt $script:lines.Count) { $script:lines[$i + 1].text } else { '' }
  if ($m.playing) { $music.Title.Text = $LyricNow.Text }
}
$beat = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(40) }
$beat.Add_Tick({
  if (-not $RowL.Tag -and -not $RowR.Tag) { return }
  if ($script:lines.Count) { Step-Lyric }
  if (-not [SoundBars]::Running) { return }   # no sound to follow: Update-Music draws its own shapes
  $v = [SoundBars]::Levels
  if ($music.bubble) { for ($i = 0; $i -lt 3; $i++) { $music.MBars.Children[$i].RenderTransform.ScaleY = 0.18 + 0.82 * $v[2 * $i] } }
  else { for ($i = 0; $i -lt 5; $i++) { $MainBars.Children[$i].RenderTransform.ScaleY = 0.18 + 0.82 * $v[$i] } }
})
# a logo from its coloured shapes, centred in a see-through square
function New-Logo([string]$square, $shapes) {
  $g = New-Object Windows.Media.DrawingGroup
  foreach ($s in @(, @('#00000000', $square)) + $shapes) { $g.Children.Add((New-Object Windows.Media.GeometryDrawing (& $brush $s[0]), $null, ([Windows.Media.Geometry]::Parse($s[1])))) }
  $i = New-Object Windows.Media.DrawingImage $g; $i.Freeze(); return $i
}
$gmailLogo = New-Logo 'M48 27H144V123H48Z' @(
  @('#4285F4', 'M58 108h14V74L52 59v43c0 3.32 2.69 6 6 6'), @('#34A853', 'M120 108h14c3.32 0 6-2.69 6-6V59l-20 15'), @('#FBBC04', 'M120 48v26l20-15v-8c0-7.42-8.47-11.65-14.4-7.2'),
  @('#EA4335', 'M72 74V48l24 18 24-18v26L96 92'), @('#C5221F', 'M52 51v8l20 15V48l-5.6-4.2c-5.94-4.45-14.4-.22-14.4 7.2'))
$githubLogo = New-Logo 'M-1 -1H17V17H-1Z' @(, @('#FFFFFF', 'M8 0c4.42 0 8 3.58 8 8a8.013 8.013 0 0 1-5.45 7.59c-.4.08-.55-.17-.55-.38 0-.27.01-1.13.01-2.2 0-.75-.25-1.23-.54-1.48 1.78-.2 3.65-.88 3.65-3.95 0-.88-.31-1.59-.82-2.15.08-.2.36-1.02-.08-2.12 0 0-.67-.22-2.2.82-.64-.18-1.32-.27-2-.27-.68 0-1.36.09-2 .27-1.53-1.03-2.2-.82-2.2-.82-.44 1.1-.16 1.92-.08 2.12-.51.56-.82 1.28-.82 2.15 0 3.06 1.86 3.75 3.64 3.95-.23.2-.44.55-.51 1.07-.46.21-1.61.55-2.33-.66-.15-.24-.6-.83-1.23-.82-.67.01-.27.38.01.53.34.19.73.9.82 1.13.16.45.68 1.31 2.69.94 0 .67.01 1.3.01 1.49 0 .21-.15.45-.55.38A7.995 7.995 0 0 1 0 8c0-4.42 3.58-8 8-8Z'))
# --- Gmail: unread inbox email from the last 7 days, quote requests first. Read-only; app passwords are encrypted for this Windows user
$mailP = New-Pill 'mail' 420 300; Set-PillPicture $mailP $gmailLogo
$MailRows = New-Object Windows.Controls.StackPanel; [void]$mailP.Detail.Children.Add($MailRows)
$mailSet = New-Object Windows.Controls.Button -Property @{ Content = 'Accounts'; Padding = '9,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; HorizontalAlignment = 'Left'; Margin = '0,10,0,0' }
$mailSet.Add_Click({ Open-MailSetup }); [void]$mailP.Detail.Children.Add($mailSet)
$script:mailAcc = @(Read-Data 'mail.json' | ForEach-Object { $_ } | Where-Object { $_.user -and $_.key })
$script:mail = @{}; $script:mailNewUntil = [datetime]::MinValue
$mailWork = { param($a)
  try { @{ error = ''; auth = $false; items = @([DeskMail]::Unread($a.user, (New-Object Net.NetworkCredential('', (ConvertTo-SecureString $a.key))).Password, 15)) } }
  catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; @{ error = $e.Message; auth = $e -is [UnauthorizedAccessException]; items = @() } }
}
function Receive-Mail($r, $a) {
  $m = $script:mail[$a.user]; if (-not $m) { return }   # removed meanwhile
  $r = $r | Select-Object -First 1; $m.busy = $false; $m.auth = [bool]$r.auth
  # shortcut: looks every 2 minutes; hold the connection open (IMAP IDLE) if that is too slow. A refused password waits longer, so Google doesn't lock the account
  $m.next = (Get-Date).AddMinutes($(if ($m.auth) { 30 } else { 2 }))
  if (-not $r -or $r.error) { return }   # offline: what was there stays
  $m.items = @($r.items)
  $new = @($m.items | Where-Object { $_.Quote -and $m.known -and -not $m.known.ContainsKey($_.Id) })
  if (-not $m.known) { $m.known = @{} }; foreach ($i in $m.items) { $m.known[$i.Id] = $true }
  if ($new.Count -and -not $script:hold) {
    $script:mailNew = "$($new[-1].From): $($new[-1].Subject)"; $script:mailNewUntil = (Get-Date).AddSeconds(8); Set-Promote 'mail' 8; [Media.SystemSounds]::Asterisk.Play()
  }
}
function Update-Mail($extra, $now) {
  foreach ($a in $script:mailAcc) {
    if (-not $script:mail[$a.user]) { $script:mail[$a.user] = @{ items = @(); next = $now; busy = $false; auth = $false; known = $null } }
    $m = $script:mail[$a.user]
    if (-not $m.busy -and $now -ge $m.next) { $m.busy = $true; Start-Back $mailWork $a { param($r, $a) Receive-Mail $r $a } }
  }
  $list = @(foreach ($a in $script:mailAcc) { foreach ($i in $script:mail[$a.user].items) { @{ user = $a.user; i = $i } } }) | Sort-Object { -not $_.i.Quote }, { -$_.i.At.Ticks }
  $list = @($list | Where-Object { $_ }); $bad = @($script:mailAcc | Where-Object { $script:mail[$_.user].auth })
  if (-not $list.Count -and -not $bad.Count) { return }
  $q = @($list | Where-Object { $_.i.Quote }).Count; $fresh = $now -lt $script:mailNewUntil
  $tone = if ($bad.Count) { $red } elseif ($q) { $amber } else { $white }
  $mailP.Title.Foreground = $tone; $mailP.Border.BorderBrush = if ($fresh) { $amber } else { $edge }
  $mailP.Title.Text = if ($fresh) { $script:mailNew } elseif ($q) { "$q quote request$(if ($q -gt 1) { 's' })" } elseif ($list.Count) { "$($list.Count) unread" } else { 'Gmail needs a new password' }
  $mailP.Right.Text = if ($fresh) { '' } elseif ($q -and $list.Count -gt $q) { "$($list.Count - $q) other" } else { '' }
  Set-Mini $mailP -pic $gmailLogo -textColor $tone -text $(if ($q) { "$q" } elseif ($list.Count) { "$($list.Count)" } else { '!' })
  if ($mailP.hover) {
    $sig = (($list | ForEach-Object { "$($_.user)$($_.i.Id)" }) -join ',') + "|$(($bad | ForEach-Object { $_.user }) -join ',')@" + $now.ToString('HH:mm')
    if ($sig -ne $script:mailSig) {
      $script:mailSig = $sig; $MailRows.Children.Clear()
      foreach ($b in $bad) { $t = New-Text "$($b.user): Gmail refused the password. Connect it again under Accounts." 12 $red $false; $t.TextWrapping = 'Wrap'; $t.Margin = '0,0,0,6'; [void]$MailRows.Children.Add($t) }
      foreach ($x in $list | Select-Object -First 8) { [void]$MailRows.Children.Add((New-MailRow $x $now)) }
      if ($list.Count -gt 8) { $t = New-Text "+ $($list.Count - 8) more" 12 $muted $false; $t.Margin = '0,6,0,0'; [void]$MailRows.Children.Add($t) }
    }
  }
  $extra.after += $mailP
}
function New-MailRow($x, $now) {
  New-LinkRow $x.i.From $(if ($x.i.Quote) { $amber } else { $white }) $x.i.Subject $(if ($x.i.Quote) { $white } else { $muted }) $(if ($script:mailAcc.Count -gt 1) { $x.user }) ($now - $x.i.At) "Open in Gmail ($($x.user))" "https://mail.google.com/mail/u/?authuser=$([uri]::EscapeDataString($x.user))#all/$($x.i.Thread)"
}
# a row of a list that opens a page
function New-LinkRow([string]$name, $nameColour, [string]$line, $lineColour, [string]$foot, [timespan]$age, [string]$tip, [string]$url) {
  $row = New-Object Windows.Controls.Border -Property @{ Background = $clear; CornerRadius = 8; Padding = '6,5'; Margin = '-6,0,-6,0'; Cursor = 'Hand'; ToolTip = $tip; Tag = $url }
  $dp = New-Object Windows.Controls.DockPanel
  $r = New-Text (Format-Span $age) 12 $muted $false; $r.VerticalAlignment = 'Top'; $r.Margin = '8,1,0,0'; [Windows.Controls.DockPanel]::SetDock($r, 'Right'); [void]$dp.Children.Add($r)
  $text = New-Object Windows.Controls.StackPanel
  [void]$text.Children.Add((New-Text $name 13 $nameColour $true)); [void]$text.Children.Add((New-Text $line 12 $lineColour $false))
  if ($foot) { $f = New-Text $foot 11 $muted $false; $f.TextWrapping = 'Wrap'; $f.MaxHeight = 30; [void]$text.Children.Add($f) }   # two lines at most
  [void]$dp.Children.Add($text); $row.Child = $dp
  $row.Add_MouseEnter({ param($b) $b.Background = $rowHover }); $row.Add_MouseLeave({ param($b) $b.Background = $clear })
  $row.Add_MouseLeftButtonUp({ param($b) Start-Process $b.Tag })
  return $row
}
# an ordinary window, as it needs typing; the password box's contents are never held as plain text here
function Open-MailSetup {
  if ($script:mailWin) { [void]$script:mailWin.Activate(); return }
  $w = $script:mailWin = New-Object Windows.Window -Property @{ Title = 'Gmail on the island'; Width = 440; SizeToContent = 'Height'; ResizeMode = 'NoResize'; WindowStartupLocation = 'CenterScreen'; Topmost = $true; Background = (& $brush '#1C1C1E'); Resources = $win.Resources; FontFamily = $win.FontFamily }
  $sp = New-Object Windows.Controls.StackPanel -Property @{ Margin = '20' }; $w.Content = $sp
  $script:mailAccs = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($script:mailAccs); Update-MailAccounts
  $help = New-Text 'Google gives each app its own 16-letter password. It needs 2-Step Verification, and company accounts may have it switched off.' 12.5 $muted $false; $help.TextWrapping = 'Wrap'
  $get = New-Object Windows.Controls.Button -Property @{ Content = 'Get an app password'; Background = $chip; HorizontalAlignment = 'Left'; Margin = '0,10,0,14' }; $get.Add_Click({ Start-Process 'https://myaccount.google.com/apppasswords' })
  $script:mailUser = New-Object Windows.Controls.TextBox; $script:mailPass = New-Object Windows.Controls.PasswordBox
  [void]$sp.Children.Add($help); [void]$sp.Children.Add($get)
  foreach ($f in @($script:mailUser, 'Gmail address'), @($script:mailPass, 'App password (not your normal password)')) {
    $f[0].Background = $tile; $f[0].Foreground = $white; $f[0].CaretBrush = $white; $f[0].BorderThickness = 0; $f[0].Padding = '10,8'; $f[0].FontSize = 14; $f[0].Margin = '0,4,0,12'
    [Windows.Automation.AutomationProperties]::SetName($f[0], $f[1]); [void]$sp.Children.Add((New-Text $f[1] 12 $white $false)); [void]$sp.Children.Add($f[0])
  }
  $script:mailSay = New-Text '' 12.5 $muted $false; $script:mailSay.TextWrapping = 'Wrap'; $script:mailSay.Margin = '0,10,0,0'
  $script:mailGo = New-Object Windows.Controls.Button -Property @{ Content = 'Connect'; Background = $blue; HorizontalAlignment = 'Left'; IsDefault = $true }; $script:mailGo.Add_Click({ Connect-Mail })
  [void]$sp.Children.Add($script:mailGo); [void]$sp.Children.Add($script:mailSay)
  $w.Add_Closed({ $script:mailWin = $null }); $w.Show(); [void]$w.Activate(); [void]$script:mailUser.Focus()
}
function Update-MailAccounts {
  $script:mailAccs.Children.Clear()
  foreach ($a in $script:mailAcc) {
    $dp = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,10' }
    $x = New-Object Windows.Controls.Button -Property @{ Content = 'Remove'; Padding = '9,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; Tag = $a.user }
    $x.Add_Click({ param($b) $u = $b.Tag; $script:mailAcc = @($script:mailAcc | Where-Object { $_.user -ne $u }); $script:mail.Remove($u); Save-Data 'mail.json' $script:mailAcc; Update-MailAccounts; Update-Island
      $script:mailSay.Foreground = $muted; $script:mailSay.Text = "Removed. You can also delete its app password on Google's page." })
    [Windows.Controls.DockPanel]::SetDock($x, 'Right'); [void]$dp.Children.Add($x); [void]$dp.Children.Add((New-Text $a.user 13 $white $true)); [void]$script:mailAccs.Children.Add($dp)
  }
}
function Connect-Mail {
  $u = $script:mailUser.Text.Trim().ToLower(); $script:mailSay.Foreground = $red
  if ($u -notmatch '^[^\s@"\\]+@[^\s@"\\]+\.[^\s@"\\]+$') { $script:mailSay.Text = 'Enter the full Gmail address.'; return }
  if (-not $script:mailPass.SecurePassword.Length) { $script:mailSay.Text = 'Enter the app password.'; return }
  $script:mailGo.IsEnabled = $false; $script:mailSay.Foreground = $muted; $script:mailSay.Text = 'Connecting…'
  Start-Back $mailWork ([pscustomobject]@{ user = $u; key = (ConvertFrom-SecureString $script:mailPass.SecurePassword) }) { param($r, $a)
    $r = $r | Select-Object -First 1
    if (-not $script:mailWin) { return }   # closed meanwhile: nothing is kept
    $script:mailGo.IsEnabled = $true
    if (-not $r -or $r.error) { $script:mailSay.Foreground = $red; $script:mailSay.Text = if ($r.auth) { 'Gmail refused this address and password. Use an app password, not your normal one.' } else { "Couldn't reach Gmail: $($r.error)" }; return }
    $script:mailAcc = @($script:mailAcc | Where-Object { $_.user -ne $a.user }) + $a; Save-Data 'mail.json' $script:mailAcc
    $script:mail[$a.user] = @{ items = @(); next = $null; busy = $false; auth = $false; known = $null }; Receive-Mail $r $a
    $script:mailUser.Text = ''; $script:mailPass.Clear(); Update-MailAccounts; Update-Island
    $script:mailSay.Foreground = $green; $script:mailSay.Text = "Connected. $(@($r.items).Count) unread from the last 7 days."
  }
}
$SetBtn = New-Object Windows.Controls.Button -Property @{ Content = 'Settings'; Margin = '8,0,0,0'; HorizontalAlignment = 'Left' }; $SetBtn.Add_Click({ Show-Settings $true }); [void]$hubRow.Children.Add($SetBtn)
New-SetHead 'Music'
$setLyrics = New-SetRow 'Lyrics' '' { $look.lyrics = -not $look.lyrics; Save-Data 'look.json' $look; Sync-Settings; Update-Island }
$setVibe = New-SetRow 'Vibe: the wallpaper moves with songs' '' { $look.vibe = -not $look.vibe; Save-Data 'look.json' $look; Sync-Settings; Update-Island }
New-SetHead 'Accounts'
$setMail = New-SetRow 'Gmail' '' { Open-MailSetup }
$setGit = New-SetRow 'GitHub' 'Set up' { Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSScriptRoot\github-setup.ps1`"" }   # installs Git and gh if needed, then signs in
New-SetHead 'Desk'
$startLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'DeskHub.lnk'
$setStart = New-SetRow 'Start DeskHub with Windows' '' {
  if (Test-Path $startLink) { Remove-Item $startLink -Force }
  else { $k = (New-Object -ComObject WScript.Shell).CreateShortcut($startLink); $k.TargetPath = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"; $k.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSScriptRoot\start.ps1`""; $k.WindowStyle = 7; $k.IconLocation = "$env:windir\System32\imageres.dll,-109"; $k.Save() }   # as setup.ps1 makes it
  Sync-Settings
}
[void](New-SetRow 'Calendar link and phone alerts' 'Edit' { Start-Process notepad.exe "`"$PSScriptRoot\config.json`"" })
[void](New-SetRow 'Dashboard screen saver' 'Windows settings' { Start-Process control.exe 'desk.cpl,,@screensaver' })
$setKey = New-Text '' 11.5 $muted $false; $setKey.Margin = '0,8,0,0'; [void]$SetBox.Children.Add($setKey)
function Sync-Settings {
  foreach ($x in @($setLyrics, $look.lyrics), @($setVibe, $look.vibe), @($setStart, (Test-Path $startLink))) { $x[0].Btn.Content = if ($x[1]) { 'On' } else { 'Off' }; $x[0].Btn.Background = if ($x[1]) { $blue } else { $chip } }
  $n = @($script:mailAcc).Count
  $setMail.Text.Text = if ($n) { "Gmail: $n account$(if ($n -gt 1) { 's' }) connected" } else { 'Gmail: not connected' }; $setMail.Btn.Content = if ($n) { 'Add or remove' } else { 'Connect' }
  $gh = Get-Command gh.exe -ErrorAction SilentlyContinue; $in = $gh -and (Test-Path (Join-Path $env:APPDATA 'GitHub CLI\hosts.yml')) -and -not $script:git.auth
  $setGit.Text.Text = if (-not $gh) { 'GitHub: needs GitHub CLI (gh)' } elseif ($in) { 'GitHub: signed in' } else { 'GitHub: not signed in' }
  $setGit.Btn.Visibility = if (-not $in) { 'Visible' } else { 'Collapsed' }
  $setKey.Text = if ([AskKey]::Name) { "Open Ask from anywhere with $([AskKey]::Name)" } else { '' }
}
# --- GitHub: failed and running builds, and pull requests waiting for you. Asked through GitHub's own tool (gh), which keeps the sign-in; it only reads.
# "Ask Claude to fix" starts Claude Code in your own copy of the repository
$hubP = New-Pill 'github' 420 300; Set-PillPicture $hubP $githubLogo
$GitRows = New-Object Windows.Controls.StackPanel; [void]$hubP.Detail.Children.Add($GitRows)
$script:git = @{ items = @(); next = Get-Date; busy = $false; auth = $false; known = $null; newUntil = [datetime]::MinValue; running = @{}; reasons = @{} }
$gitWork = { param($a)
  $gh = (Get-Command gh.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
  if (-not $gh -or -not (Test-Path (Join-Path $env:APPDATA 'GitHub CLI\hosts.yml'))) { return @{ none = $true } }   # never signed in on this PC
  $pr = 'number title url updatedAt createdAt isDraft reviewDecision mergeable headRefName author { login } repository { nameWithOwner }'
  $checks = 'statusCheckRollup { state contexts(first: 50) { nodes { ... on CheckRun { name status conclusion startedAt completedAt checkSuite { workflowRun { databaseId } } } ... on StatusContext { context state createdAt } } } }'
  $body = @{ variables = @{ asked = 'is:open is:pr archived:false draft:false review-requested:@me'; mine = 'is:open is:pr archived:false author:@me' }
    query = "query(`$asked: String!, `$mine: String!) { viewer { repositories(first: 25, orderBy: {field: PUSHED_AT, direction: DESC}, isArchived: false, affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]) { nodes { nameWithOwner defaultBranchRef { name target { ... on Commit { oid $checks } } } } } } asked: search(query: `$asked, type: ISSUE, first: 10) { nodes { ... on PullRequest { $pr } } } mine: search(query: `$mine, type: ISSUE, first: 20) { nodes { ... on PullRequest { $pr commits(last: 1) { nodes { commit { oid $checks } } } } } } }" } | ConvertTo-Json -Compress
  $i = New-Object Diagnostics.ProcessStartInfo $gh, 'api graphql --input -'; $i.UseShellExecute = $false; $i.CreateNoWindow = $true
  $i.RedirectStandardInput = $i.RedirectStandardOutput = $i.RedirectStandardError = $true; $i.StandardOutputEncoding = [Text.Encoding]::UTF8
  $p = [Diagnostics.Process]::Start($i)
  try {
    $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync(); $p.StandardInput.Write($body); $p.StandardInput.Close()
    if (-not $p.WaitForExit(40000)) { $p.Kill(); return @{} }
    $d = try { ($out.Result | ConvertFrom-Json).data } catch { }   # one locked organisation gives an error next to everyone else's answer
    @{ data = $d; auth = -not $d -and ($p.ExitCode -eq 4 -or $err.Result -match 'HTTP 401') }
  } finally { $p.Dispose() }
}
# the end of a failed build's log
$gitLog = { param($a)
  $gh = (Get-Command gh.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source; if (-not $gh) { return }
  $i = New-Object Diagnostics.ProcessStartInfo $gh, "run view $($a[1]) --repo $($a[0]) --log-failed"; $i.UseShellExecute = $false; $i.CreateNoWindow = $true
  $i.RedirectStandardOutput = $i.RedirectStandardError = $true; $i.StandardOutputEncoding = [Text.Encoding]::UTF8
  $p = [Diagnostics.Process]::Start($i)
  try { $out = $p.StandardOutput.ReadToEndAsync(); $null = $p.StandardError.ReadToEndAsync(); if (-not $p.WaitForExit(60000)) { $p.Kill(); return }; @($out.Result -split "`n" | Select-Object -Last 300) -join "`n" } finally { $p.Dispose() }
}
function Receive-GitHub($r) {
  $g = $script:git; $r = $r | Select-Object -First 1; $g.busy = $false; $g.auth = [bool]$r.auth
  $g.next = (Get-Date).AddMinutes($(if ($r.none -or $g.auth) { 30 } else { 3 }))
  if (-not $r.data) { return }   # offline: what was there stays
  $g.items = @(Get-GitHubItems $r.data (Get-Date))
  $running = @{}; foreach ($i in $g.items | Where-Object kind -eq 'running') { $running[$i.key] = $i }
  if ($running.Count) { $g.next = (Get-Date).AddSeconds(30) }   # a build is running: look again soon, to tell when it ends
  $failed = @($g.items | Where-Object kind -eq 'failed' | ForEach-Object key)
  $passed = @($g.running.Values | Where-Object { -not $running.ContainsKey($_.key) -and $failed -notcontains $_.key }); $g.running = $running
  $new = @($g.items | Where-Object { $_.kind -notin 'ready', 'running' -and $g.known -and -not $g.known.ContainsKey($_.id) })
  if (-not $g.known) { $g.known = @{} }; foreach ($i in $g.items) { $g.known[$i.id] = $true }
  if (($new.Count -or $passed.Count) -and -not $script:hold) {
    $g.new = if ($new.Count) { "$($new[0].repo.Split('/')[-1]): $($new[0].text)" } else { "$($passed[0].repo.Split('/')[-1]): build passed" }
    $g.newBad = [bool]($new.Count -and $new[0].kind -eq 'failed'); $g.newUntil = (Get-Date).AddSeconds(8); Set-Promote 'github' 8; [Media.SystemSounds]::Asterisk.Play()
  }
  # why each failed build failed, read once from its log
  foreach ($x in $g.items | Where-Object { $_.kind -eq 'failed' -and "$($_.run)" -match '^\d+$' -and $_.repo -match '^[\w.-]+/[\w.-]+$' -and -not $g.reasons.ContainsKey("$($_.run)") }) {
    $g.reasons["$($x.run)"] = ''; Start-Back $gitLog @($x.repo, "$($x.run)") { param($r, $a) $script:git.reasons[$a[1]] = Get-FailReason "$($r -join "`n")"; $script:git.sig = $null }
  }
}
# Claude Code in your copy of the repository, told where to look; it reads the log itself and does not push
function Start-Fix([int]$at, $x) {
  $where = if ($x.pr) { "pull request #$($x.pr) (branch $($x.branch)); check that branch out first" } else { "the $($x.branch) branch" }
  $task = "The GitHub check $($x.check) failed on $where of $($x.repo). See the log with: gh run view $($x.run) --repo $($x.repo) --log-failed . Find the cause, fix it, run the tests, and tell me what you changed. Do not push."
  $c = New-Object Net.WebClient; $c.Encoding = [Text.Encoding]::UTF8; [void]$c.UploadStringTaskAsync("$api/newsession?i=$at&repo=$([uri]::EscapeDataString($x.repo))", 'POST', $task)
  Show-Notice "Starting Claude to fix $($x.repo.Split('/')[-1])" '' $green 3
}
function Update-GitHub($extra, $now) {
  $g = $script:git
  if (-not $g.busy -and $now -ge $g.next) { $g.busy = $true; Start-Back $gitWork $null { param($r, $a) Receive-GitHub $r } }
  if (-not $g.items.Count -and -not $g.auth) { return }
  $bad = @($g.items | Where-Object kind -eq 'failed').Count; $run = @($g.items | Where-Object kind -eq 'running'); $wait = $g.items.Count - $bad - $run.Count; $fresh = $now -lt $g.newUntil
  $waiting = "$wait pull request$(if ($wait -ne 1) { 's' }) waiting"; $tone = if ($bad -or $g.auth) { $red } else { $white }
  $hubP.Title.Foreground = $tone; $hubP.Border.BorderBrush = if ($fresh) { if ($g.newBad) { $red } else { $blue } } else { $edge }
  $hubP.Title.Text = if ($fresh) { $g.new } elseif ($g.auth) { 'GitHub: sign in again' } elseif ($bad) { "$bad failed build$(if ($bad -gt 1) { 's' })" } elseif ($run.Count) { "$($run[0].repo.Split('/')[-1]): $($run[0].text)" } else { $waiting }
  $hubP.Right.Text = if (($bad -or $run.Count) -and $wait -and -not $fresh -and -not $g.auth) { $waiting } else { '' }
  Set-Mini $hubP -pic $githubLogo -textColor $tone -text $(if ($g.auth) { '!' } else { "$($g.items.Count)" })
  if ($hubP.hover) {
    $repos = @($script:state.projectRepos | ForEach-Object { "$_" })
    $sig = (($g.items | ForEach-Object { "$($_.id)$($_.text)" }) -join ',') + "|$($g.auth)|$repos@" + $now.ToString('HH:mm')
    if ($sig -ne $g.sig) {
      $g.sig = $sig; $GitRows.Children.Clear()
      if ($g.auth) { $t = New-Text 'GitHub no longer accepts the sign-in. Open a terminal and run: gh auth login' 12 $red $false; $t.TextWrapping = 'Wrap'; $t.Margin = '0,0,0,6'; [void]$GitRows.Children.Add($t) }
      foreach ($x in $g.items | Select-Object -First 8) {
        $row = New-LinkRow $x.repo $(if ($x.kind -eq 'failed') { $red } elseif ($x.kind -eq 'ready') { $green } elseif ($x.kind -eq 'running') { $blue } else { $amber }) $x.text $white $(if ($x.run) { $g.reasons["$($x.run)"] }) ($now - $x.at) 'Open on GitHub' $x.url
        $at = [array]::IndexOf($repos, "$($x.repo)")
        if ($x.kind -eq 'failed' -and $x.run -and $at -ge 0) {   # only with a copy of the repository on this PC
          $b = New-Object Windows.Controls.Button -Property @{ Content = 'Ask Claude to fix'; Tag = @($at, $x); Padding = '9,4'; FontSize = 11.5; FontWeight = 'Normal'; Background = $chip; HorizontalAlignment = 'Left'; Margin = '0,6,0,0' }
          $b.Add_Click({ param($s) Start-Fix $s.Tag[0] $s.Tag[1] }); [void]$row.Child.Children[1].Children.Add($b)
        }
        [void]$GitRows.Children.Add($row)
      }
      if ($g.items.Count -gt 8) { $t = New-Text "+ $($g.items.Count - 8) more" 12 $muted $false; $t.Margin = '0,6,0,0'; [void]$GitRows.Children.Add($t) }
    }
  }
  $extra.after += $hubP
}
# the usual page of the main pill in one panel, so the settings page can take its place
$HubMain = New-Object Windows.Controls.StackPanel
foreach ($c in @($hub.Detail.Children | Select-Object -Skip 1)) { $hub.Detail.Children.Remove($c); [void]$HubMain.Children.Add($c) }   # the first is the line under the top row
[void]$hub.Detail.Children.Add($HubMain); [void]$hub.Detail.Children.Add($SetBox)
$hub.Border.Add_MouseLeave({ Show-Settings $false })
Set-Look
