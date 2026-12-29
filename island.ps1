# DeskHub island: one main pill at the top centre of the main screen, with the others as small bubbles beside it:
# one per coding agent, the hub (pop-ups, Claude permission requests, focus timer, usage), music, and notifications.
# Hover the main pill to open it, click a bubble to make it the main pill, click the main agent pill to jump
# to its window, right-click anything to close the island.
# Over a maximised window it hides until the mouse rests at the top edge or it has news; over a fullscreen game or video it stays hidden.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $PSScriptRoot 'lib.ps1')
trap { Add-Content (Join-Path $env:TEMP 'deskhub-island.log') "$(Get-Date -f s) stopped: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; break }   # a start that fails on another PC says why
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'AboveNormal' } catch {}   # animations stay smooth while the PC is busy
Import-Native 'native'; Initialize-Motion

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="False" Background="Transparent" Topmost="True"
        ShowInTaskbar="False" ResizeMode="NoResize" Width="1400" Height="52" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="#2C2C2E"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border Background="{TemplateBinding Background}" CornerRadius="10"/>
              <Border x:Name="h" Background="White" Opacity="0" CornerRadius="10"/>
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="h" Property="Opacity" Value="0.1"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="h" Property="Opacity" Value="0.18"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
    <!-- the pills end and start at the middle, which is the bezel between the two screens -->
    <StackPanel x:Name="RowL" Orientation="Horizontal" Margin="0,8,0,0" VerticalAlignment="Top" HorizontalAlignment="Right"/>
    <StackPanel x:Name="RowR" Grid.Column="1" Orientation="Horizontal" Margin="0,8,0,0" VerticalAlignment="Top" HorizontalAlignment="Left"/>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
# the size picked under Look, for a 1920 x 1080 screen; sizes elsewhere in this file are before scaling
function Set-Scale([double]$to) { $script:size = $to; $script:placed = $null; Set-Place }
$RowL = $win.FindName('RowL'); $RowR = $win.FindName('RowR'); foreach ($r in $RowL, $RowR) { Initialize-Bar $r -60 }
# follows the screens: run at start and whenever one is added, removed, moved or set to another size
function Set-Place {
  $v = [IslandWin]::Screens() -join ';'; if (-not $v -or $v -eq $script:placed) { return }   # none for a moment while a screen is switched
  $script:placed = $v; $screens = @(Get-Screens); if (Test-Rescaled $screens) { $script:again = $true; $win.Close(); return }
  $script:join = Get-Join $screens; Set-Split $win.Content ([bool]$join.Other)
  $k = [Windows.Forms.SystemInformation]::PrimaryMonitorSize.Width / [Windows.SystemParameters]::PrimaryScreenWidth   # screen pixels per WPF unit
  $script:scale = $to = $script:size * (Get-AutoScale ($join.Main.Width / $k) ($join.Main.Height / $k))
  $win.Content.LayoutTransform = New-Object Windows.Media.ScaleTransform($to, $to)
  $win.MinHeight = 52 * $to; $win.Width = [Math]::Min(1400 * $to, 2 * $join.Half / $k); $win.Height = [Math]::Max($win.Height, $win.MinHeight)   # a panel may be open: Step-WindowHeight shrinks it later
  $win.Top = $join.Main.Y / $k; $win.Left = $join.X / $k - $win.Width / 2
  $script:dpi = $k; $script:shaped = $false
  $script:barBottom = $join.Main.Y + [int]($win.MinHeight * $k)
}
Set-Scale 1.3
# the window is kept only as tall as the pills need:
# it grows at once before a pill opens and shrinks back once nothing is moving
$script:wantHeight = $win.Height
function Set-WindowHeight([double]$h) {
  $script:wantHeight = $h
  if ($h -gt $win.Height) { $win.Height = $h }
}
# shrinking goes by the size on screen, not only by the clock: when the PC is busy an animation starts late, and the panel would be cut off
function Step-WindowHeight {
  $h = [Math]::Max($script:wantHeight, ([Math]::Max($RowL.ActualHeight, $RowR.ActualHeight) + 16) * $scale)
  if ($h -lt $win.Height - 0.5 -and (Get-Date) -gt $script:animUntil) { $win.Height = $h }
}
$win.Add_SourceInitialized({ $script:hwndIsland = (New-Object Windows.Interop.WindowInteropHelper $win).Handle; [IslandWin]::MakeToolWindow($script:hwndIsland)
  [Windows.Interop.HwndSource]::FromHwnd($script:hwndIsland).CompositionTarget.BackgroundColor = [Windows.Media.Colors]::Transparent; [IslandWin]::Glass($script:hwndIsland); Sync-Shape })
# the see-through parts of this kind of window would swallow clicks, so it is cut to the pills on show (nothing while hidden);
# it grows at once and shrinks when nothing is moving
$script:reach = 0, 0, 36; $script:shape = 0, 0, 0; $script:fit = 1
# a row that grows after the shape was cut (an opening pill still springing) is cut again, or its outer pill is clipped
foreach ($r in $RowL, $RowR) { $r.Add_SizeChanged({ if (($RowL.Tag -and $RowL.ActualWidth -gt $script:shape[0] + 0.5) -or ($RowR.Tag -and $RowR.ActualWidth -gt $script:shape[1] + 0.5)) { $script:shaped = $false; Sync-Shape } }) }
function Sync-Shape {
  if (-not $script:hwndIsland) { return }
  $want = 0, 0, 0
  foreach ($i in 0, 1) {
    $row = ($RowL, $RowR)[$i]; if (-not $row.Tag -and $row.Opacity -lt 0.01) { continue }
    $want[$i] = [Math]::Max($reach[$i], $row.ActualWidth); $want[2] = [Math]::Max($want[2], [Math]::Max($reach[2], $row.ActualHeight + 16))
  }
  if ((Get-Date) -lt $script:animUntil) { $want = foreach ($i in 0..2) { [Math]::Max($want[$i], $shape[$i]) } }
  if ("$want" -eq "$shape" -and $script:shaped) { return }
  $script:shape = $want; $script:shaped = $true; $k = $scale * $dpi; $mid = $win.Width * $dpi / 2
  if ($join.Other) { $l, $r = foreach ($i in 0, 1) { if ($want[$i]) { ($want[$i] * 1.04 + 4) * $k * $fit } else { 0 } } }   # 4%: room for the spring
  else {
    # on one screen the rows stand together in the middle, and a hidden row (over a maximised window only the one
    # with news shows) still takes its place: cut around where the shown rows really are, not around the middle
    $all = ([Math]::Max($reach[0], $RowL.ActualWidth) + [Math]::Max($reach[1], $RowR.ActualWidth)) / 2 * 1.04 + 4
    $meet = ($RowL.ActualWidth - $RowR.ActualWidth) / 2   # where the rows meet, right of the middle
    $l = $(if ($want[0]) { $all } else { 8 - $meet }) * $k * $fit; $r = $(if ($want[1]) { $all } else { $meet + 8 }) * $k * $fit
    if (-not ($want[0] -or $want[1])) { $l = $r = 0 }
  }
  [IslandWin]::Shape($script:hwndIsland, [int]($mid - $l), 0, [int]($mid + $r), [int]($want[2] * $k))
}

$brush = { param($hex) [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }
$amber = & $brush '#FF9F0A'; $green = & $brush '#30D158'; $grey = & $brush '#8E8E93'; $blue = & $brush '#0A84FF'
$muted = & $brush '#99FFFFFF'; $rowHover = & $brush '#1AFFFFFF'; $pillBg = New-Object Windows.Media.SolidColorBrush; $pillHover = New-Object Windows.Media.SolidColorBrush   # coloured by Set-Look
# the pill outline: brighter along the top edge, like light catching glass
$edge = New-Object Windows.Media.LinearGradientBrush((& $brush '#38FFFFFF').Color, (& $brush '#0AFFFFFF').Color, 90)
$tile = & $brush '#2C2C2E'; $chip = & $brush '#1FFFFFFF'
$white = [Windows.Media.Brushes]::White; $clear = [Windows.Media.Brushes]::Transparent
$iconFont = 'Segoe Fluent Icons, Segoe MDL2 Assets'
$api = 'http://localhost:47821/api'

function Set-Fade($el, [double]$to) { $el.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim $to 160)) }
function Format-Span([TimeSpan]$s) {
  if ($s.TotalDays -ge 2) { '{0}d' -f [int][Math]::Floor($s.TotalDays) } elseif ($s.TotalHours -ge 1) { '{0}h {1}m' -f [int][Math]::Floor($s.TotalHours), $s.Minutes } elseif ($s.TotalMinutes -ge 1) { '{0}m' -f [int][Math]::Floor($s.TotalMinutes) } else { '{0}s' -f [int]$s.TotalSeconds }
}
function Format-Tokens([double]$n) { if ($n -ge 1e6) { '{0:0.0}M' -f ($n / 1e6) } elseif ($n -ge 1e3) { '{0:0}k' -f ($n / 1e3) } else { "$n" } }
function Format-Clock([double]$sec) { '{0}:{1:00}' -f [int][Math]::Floor($sec / 60), [int]([Math]::Floor($sec) % 60) }
function New-Text([string]$text, [double]$size, $fg, [bool]$bold) {
  $t = New-Object Windows.Controls.TextBlock -Property @{ Text = $text; FontSize = $size; Foreground = $fg; TextTrimming = 'CharacterEllipsis'; VerticalAlignment = 'Center' }
  [Windows.Documents.Typography]::SetNumeralAlignment($t, 'Tabular')   # timers and clocks don't jiggle as digits change
  if ($bold) { $t.FontWeight = 'SemiBold' }
  return $t
}
function New-IconButton([string]$glyph, $tag, [string]$tip) {
  New-Object Windows.Controls.Button -Property @{ Content = $glyph; Tag = $tag; ToolTip = $tip; FontFamily = $iconFont; FontWeight = 'Normal'; Padding = '10,8'; Background = $clear }
}
function Send-Api([string]$path, [string]$body = '') {
  # fire and forget, on its own client so it never collides with the state request
  try { [void](New-Object Net.WebClient).UploadStringTaskAsync("$api/$path", 'POST', $body) } catch {}
}
function New-Label([string]$text) { $t = New-Text $text.ToUpper() 10.5 $muted $true; $t.Margin = '0,10,0,4'; return $t }
function Format-Model([string]$m) {
  if ($m -match 'claude-([a-z]+)-(\d+)-(\d+)') { return "$((Get-Culture).TextInfo.ToTitleCase($Matches[1])) $($Matches[2]).$($Matches[3])" }
  if ($m -match '^gpt') { return ($m -replace '^gpt', 'GPT') }
  (Get-Culture).TextInfo.ToTitleCase(($m -replace '-', ' '))   # gemini-4-hydrogen-high -> Gemini 4 Hydrogen High
}
function Get-Name($a) { if ($a.title) { $a.title } elseif ($a.project) { "$($a.kind) · $($a.project)" } else { $a.kind } }

# --- pills: a compact line (dot or picture, title, right text), a detail panel shown on hover,
# and a mini line shown when the pill is a bubble beside the main one ---
function New-Bar { New-Object Windows.Shapes.Rectangle -Property @{ Width = 3; Height = 14; RadiusX = 1.5; RadiusY = 1.5; Fill = $green; Margin = '1.5,0,1.5,0'; RenderTransformOrigin = '0.5,1'; RenderTransform = (New-Object Windows.Media.ScaleTransform(1, 0.3)) } }   # scaled, not resized: no new layout 25 times a second
function New-Pill([string]$key, [double]$detailWidth, [double]$titleMax) {
  $b = New-Object Windows.Controls.Border -Property @{ Background = $pillBg; CornerRadius = 18; BorderBrush = $edge; BorderThickness = 1; ClipToBounds = $true; Width = 0; Height = 36; VerticalAlignment = 'Top'; Margin = '4,0,4,0' }
  $b.RenderTransformOrigin = '0.5,0.5'; $b.RenderTransform = New-Object Windows.Media.ScaleTransform(1, 1)
  $g = New-Object Windows.Controls.Grid
  $c = New-Object Windows.Controls.DockPanel -Property @{ Height = 34; VerticalAlignment = 'Top'; HorizontalAlignment = 'Left'; Margin = '13,0,13,0'; Background = $clear }
  $dot = New-Object Windows.Shapes.Ellipse -Property @{ Width = 8; Height = 8; Fill = $grey; VerticalAlignment = 'Center'; Margin = '0,0,8,0' }
  $pic = New-Object Windows.Controls.Border -Property @{ Width = 20; Height = 20; CornerRadius = 5; Margin = '0,0,8,0'; VerticalAlignment = 'Center'; Visibility = 'Collapsed' }
  $right = New-Text '' 12.5 $muted $false; $right.Margin = '10,0,0,0'
  $title = New-Text '' 12.5 $white $true; $title.MaxWidth = $titleMax
  [void]$c.Children.Add($dot); [void]$c.Children.Add($pic)
  [Windows.Controls.DockPanel]::SetDock($right, 'Right'); [void]$c.Children.Add($right); [void]$c.Children.Add($title)
  # mini line: [dot] [picture] [glyph] [bars] [text], each shown only when used
  $m = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Height = 34; VerticalAlignment = 'Top'; HorizontalAlignment = 'Center'; Opacity = 0; IsHitTestVisible = $false }
  $mDot = New-Object Windows.Shapes.Ellipse -Property @{ Width = 8; Height = 8; VerticalAlignment = 'Center'; Visibility = 'Collapsed' }
  $mPic = New-Object Windows.Controls.Border -Property @{ Width = 22; Height = 22; CornerRadius = 6; VerticalAlignment = 'Center'; Visibility = 'Collapsed' }
  $mGlyph = New-Text '' 13 $white $false; $mGlyph.FontFamily = $iconFont; $mGlyph.Visibility = 'Collapsed'
  $mBars = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Height = 14; VerticalAlignment = 'Center'; Visibility = 'Collapsed' }
  foreach ($i in 1..3) { [void]$mBars.Children.Add((New-Bar)) }
  $mText = New-Text '' 12 $white $true; $mText.Visibility = 'Collapsed'
  foreach ($e in $mDot, $mPic, $mGlyph, $mBars, $mText) { [void]$m.Children.Add($e) }
  $d = New-Object Windows.Controls.StackPanel -Property @{ Margin = '16,38,16,14'; Opacity = 0; Width = $detailWidth; HorizontalAlignment = 'Left'; VerticalAlignment = 'Top' }
  [void]$d.Children.Add((New-Object Windows.Controls.Border -Property @{ Height = 1; Background = $rowHover; Margin = '0,0,0,12' }))   # divider under the top line
  $d.RenderTransformOrigin = '0.5,0'; $d.RenderTransform = New-Object Windows.Media.ScaleTransform(0.94, 0.94)
  foreach ($e in $c, $m, $d) { [void]$g.Children.Add($e) }
  $b.Child = $g
  $p = @{ Key = $key; Border = $b; Compact = $c; Dot = $dot; Pic = $pic; Title = $title; Right = $right; Detail = $d; Width = $detailWidth
          Mini = $m; MDot = $mDot; MPic = $mPic; MGlyph = $mGlyph; MBars = $mBars; MText = $mText
          hover = $false; force = $false; lastSize = ''; shown = -1; bubble = $false; mode = ''; leaving = $false }
  $b.Tag = $p; $c.Tag = $p
  # a bubble becomes the main pill when clicked (tunnelling, so the agent pill's own click doesn't also fire)
  # first, so it runs even when the next handler marks the click handled; never inside an open panel, where shrinking
  # would slide the button out from under the mouse before the release and the click would be lost
  $b.Add_PreviewMouseLeftButtonDown({ param($x) if (-not $x.Tag.Detail.IsMouseOver) { Set-Press $x 0.95 } })
  $b.Add_PreviewMouseLeftButtonUp({ param($x) Set-Press $x 1 })
  $b.Add_PreviewMouseLeftButtonDown({ param($x, $e) if ($x.Tag.bubble) { $script:mainKey = $x.Tag.Key; $e.Handled = $true; Update-Island } })
  $b.Add_MouseEnter({ param($x) $x.Tag.hover = $true; $x.Background = $pillHover; Update-Island })
  $b.Add_MouseLeave({ param($x) $x.Tag.hover = $false; $x.Background = $pillBg; Set-Press $x 1; Update-Island })
  return $p
}
# pressed pills shrink a touch and spring back
function Set-Press($border, [double]$to) {
  $st = $border.RenderTransform
  foreach ($prop in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $st.BeginAnimation($prop, (New-Anim $to 160)) }
}
# a picture in place of the dot (album art, app icon); $null brings the dot back
function Set-PillPicture($p, $source) {
  if ($source) { $p.Pic.Background = New-Object Windows.Media.ImageBrush($source) -Property @{ Stretch = 'UniformToFill' }; $p.Pic.Visibility = 'Visible'; $p.Dot.Visibility = 'Collapsed' }
  else { $p.Pic.Visibility = 'Collapsed'; $p.Dot.Visibility = 'Visible' }
}
# what a bubble shows; anything left out is hidden
function Set-Mini($p, $dot = $null, $pic = $null, [string]$glyph = '', $color = $white, [bool]$bars = $false, [string]$text = '', $textColor = $white) {
  $p.MDot.Visibility = if ($dot) { 'Visible' } else { 'Collapsed' }; if ($dot) { $p.MDot.Fill = $dot }
  $p.MPic.Visibility = if ($pic) { 'Visible' } else { 'Collapsed' }
  if ($pic -and $p.MPicSource -ne $pic) { $p.MPicSource = $pic; $p.MPic.Background = New-Object Windows.Media.ImageBrush($pic) -Property @{ Stretch = 'UniformToFill' } }
  $p.MGlyph.Visibility = if ($glyph) { 'Visible' } else { 'Collapsed' }; $p.MGlyph.Text = $glyph; $p.MGlyph.Foreground = $color
  $p.MBars.Visibility = if ($bars) { 'Visible' } else { 'Collapsed' }
  $p.MText.Visibility = if ($text) { 'Visible' } else { 'Collapsed' }; $p.MText.Text = $text; $p.MText.Foreground = $textColor
  # small gaps only between the parts that are shown
  $first = $true
  foreach ($e in $p.MDot, $p.MPic, $p.MGlyph, $p.MBars, $p.MText) {
    if ($e.Visibility -eq 'Visible') { $e.Margin = if ($first) { '0' } else { '6,0,0,0' }; $first = $false }
  }
  if ($bars) { $p.MBars.Children[0].Margin = '6,0,1.5,0'; if (-not $pic -and -not $dot -and -not $glyph) { $p.MBars.Children[0].Margin = '0,0,1.5,0' } }
}
# equaliser bars when the sound itself can't be followed: a new shape each second
$barShapes = @(@(6, 12, 9), @(11, 5, 13), @(13, 9, 6), @(7, 13, 10), @(9, 7, 12))
function Step-Bars($p, [int]$tick, [bool]$playing) {
  $h = if ($playing) { $barShapes[$tick % $barShapes.Count] } else { @(4, 4, 4) }
  for ($i = 0; $i -lt 3; $i++) { $p.MBars.Children[$i].RenderTransform.ScaleY = $h[$i] / 14 }
}
function Resize-Pill($p) {
  $mode = if ($p.bubble) { 'bubble' } else { 'pill' }
  if ($p.mode -ne $mode) {
    # cross-fade between the full line and the bubble line while the size animates
    $p.mode = $mode
    Set-Fade $p.Compact $(if ($p.bubble) { 0 } else { 1 }); Set-Fade $p.Mini $(if ($p.bubble) { 1 } else { 0 })
  }
  $p.Border.ToolTip = if ($p.bubble) { $p.Title.Text } else { $null }
  $open = -not $p.bubble -and ($p.hover -or $p.force)
  if ($p.bubble) {
    $p.Mini.Measure([Windows.Size]::new([double]::PositiveInfinity, 34))
    $w = [Math]::Max(36, $p.Mini.DesiredSize.Width + 22); $h = 36
  } elseif ($open) {
    $p.Detail.Measure([Windows.Size]::new($p.Width + 32, [double]::PositiveInfinity))   # DesiredSize includes the margins
    $w = $p.Width + 34; $h = $p.Detail.DesiredSize.Height + 2   # and the border
  } else {
    $p.Compact.Measure([Windows.Size]::new([double]::PositiveInfinity, 34))
    $w = [Math]::Max(44, $p.Compact.DesiredSize.Width + 4); $h = 36
  }
  # re-animating to the same size every tick is what costs CPU
  if ($p.lastSize -ne "$w x $h") {
    $p.lastSize = "$w x $h"
    $ms = if ($open) { 420 } else { 280 }; $how = if ($open) { $spring } else { $ease }
    $p.Border.BeginAnimation([Windows.FrameworkElement]::WidthProperty, (New-Anim $w $ms $how))
    $p.Border.BeginAnimation([Windows.FrameworkElement]::HeightProperty, (New-Anim $h $ms $how))
  }
  $t = if ($open) { 1 } else { 0 }
  if ($p.shown -ne $t) { $p.shown = $t; Show-Detail $p.Detail $open }
}
# the open panel's contents: in just after the pill starts growing, scaling up; out first and quickly, before it shrinks
function Show-Detail($d, [bool]$on) {
  # while it scales and fades the graphics card moves one ready picture instead of redrawing every line of text each frame
  $d.CacheMode = New-Object Windows.Media.BitmapCache $dpi
  $o = New-Anim $(if ($on) { 1 } else { 0 }) $(if ($on) { 240 } else { 110 })
  $o.Add_Completed({ $d.CacheMode = $null }.GetNewClosure())   # sharp again once still
  if ($on) { $o.BeginTime = [TimeSpan]::FromMilliseconds(70); [DeskSfx]::Play('pop') }
  $d.BeginAnimation([Windows.UIElement]::OpacityProperty, $o)
  foreach ($prop in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
    $d.RenderTransform.BeginAnimation($prop, $(if ($on) { New-Anim 1 420 $spring } else { New-Anim 0.94 200 }))
  }
}
# a pill arriving pops up from small; one leaving shrinks away
function Set-PillScale($border, [bool]$in) {
  foreach ($prop in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
    $border.RenderTransform.BeginAnimation($prop, $(if ($in) { New-Anim 1 420 $spring } else { New-Anim 0.6 220 }))
  }
}
# keeps the row's pills in order; new pills grow in from nothing and old ones shrink away, so nothing jumps
function Sync-Row($panel, $ordered) {
  foreach ($child in @($panel.Children)) {
    $p = $child.Tag
    if ($ordered -contains $p -or $p.leaving) { continue }
    $p.leaving = $true; $p.lastSize = ''
    $border = $child
    $w = New-Anim 0 220; $w.Add_Completed({ if ($border.Tag.leaving) { $panel.Children.Remove($border) } }.GetNewClosure())
    $child.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $w)
    $child.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 200)); Set-PillScale $child $false
    $m = New-Object Windows.Media.Animation.ThicknessAnimation([Windows.Thickness]::new(0), [Windows.Duration][TimeSpan]::FromMilliseconds(300))
    [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($m, $fps); $child.BeginAnimation([Windows.FrameworkElement]::MarginProperty, $m)
  }
  $prev = $null
  foreach ($p in $ordered) {
    if (-not $panel.Children.Contains($p.Border)) {
      # it may be crossing over from the other half
      if ($p.Border.Parent) { $p.Border.Parent.Children.Remove($p.Border) }
      $p.leaving = $false; $p.lastSize = ''; $p.Border.BeginAnimation([Windows.FrameworkElement]::MarginProperty, $null)   # also one that left earlier, or it could never leave again
      $i = if ($prev) { $panel.Children.IndexOf($prev.Border) + 1 } else { 0 }
      $p.Border.Opacity = 0; $p.Border.RenderTransform.ScaleX = 0.6; $p.Border.RenderTransform.ScaleY = 0.6
      $panel.Children.Insert($i, $p.Border)
      $p.Border.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 1 200)); Set-PillScale $p.Border $true
    } elseif ($p.leaving) {
      # came back before it finished leaving
      $p.leaving = $false; $p.lastSize = ''
      $p.Border.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 1 200)); Set-PillScale $p.Border $true
      $p.Border.BeginAnimation([Windows.FrameworkElement]::MarginProperty, $null)
    }
    $prev = $p
  }
}
# --- hub pill: pop-ups, permission requests, focus timer, Claude usage ---
$hub = New-Pill 'hub' 386 300
$AskList = New-Object Windows.Controls.StackPanel; [void]$hub.Detail.Children.Add($AskList)
$MeetBox = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,0,0,8' }; [void]$hub.Detail.Children.Add($MeetBox)
$UsageText = New-Text '' 12 $muted $false; $UsageText.Margin = '0,0,0,8'; [void]$hub.Detail.Children.Add($UsageText)
$hubRow = New-Object Windows.Controls.DockPanel
$TimerBtn = New-Object Windows.Controls.Button -Property @{ Content = 'Start 25-min focus' }
[Windows.Controls.DockPanel]::SetDock($TimerBtn, 'Left'); [void]$hubRow.Children.Add($TimerBtn)
$Stats = New-Text '' 12 $muted $false; $Stats.Margin = '0,0,0,10'   # own line: beside the button it was cut off
[void]$hub.Detail.Children.Add($Stats); [void]$hub.Detail.Children.Add($hubRow)
# reminders: type what (optional), pick when
$remRow = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,10,0,0' }
$remBtns = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
foreach ($m in 5, 10, 20, 60) {
  $b = New-Object Windows.Controls.Button -Property @{ Content = $(if ($m -ge 60) { "$($m / 60)h" } else { "${m}m" }); Tag = $m; Padding = '9,5'; FontSize = 12; FontWeight = 'Normal'; Margin = '6,0,0,0'; Background = $chip }
  $b.Add_Click({ param($x) Add-Reminder ([int]$x.Tag) $RemBox.Text })
  [void]$remBtns.Children.Add($b)
}
[Windows.Controls.DockPanel]::SetDock($remBtns, 'Right'); [void]$remRow.Children.Add($remBtns)
$remGrid = New-Object Windows.Controls.Grid
$RemBox = New-Object Windows.Controls.TextBox -Property @{ Background = $tile; Foreground = $white; CaretBrush = $white; BorderThickness = 0; Padding = '8,5'; FontSize = 12.5; VerticalContentAlignment = 'Center' }
$RemHint = New-Text 'Remind me about…' 12.5 $muted $false; $RemHint.IsHitTestVisible = $false; $RemHint.Margin = '10,0,0,0'
$RemBox.Add_TextChanged({ $RemHint.Visibility = if ($RemBox.Text) { 'Collapsed' } else { 'Visible' } })
# the island never takes focus, except while you type here
$RemBox.Add_PreviewMouseLeftButtonDown({ [IslandWin]::SetActivatable($script:hwndIsland, $true); [void]$win.Activate(); [void]$RemBox.Focus() })
$RemBox.Add_KeyDown({ param($x, $e) if ($e.Key -eq 'Return') { Add-Reminder 10 $RemBox.Text; $e.Handled = $true } elseif ($e.Key -eq 'Escape') { $RemBox.Text = ''; [IslandWin]::SetActivatable($script:hwndIsland, $false); $e.Handled = $true } })
[void]$remGrid.Children.Add($RemBox); [void]$remGrid.Children.Add($RemHint); [void]$remRow.Children.Add($remGrid)
[void]$hub.Detail.Children.Add($remRow)
$TimerBtn.Add_Click({
  if ($script:state -and $script:state.focus) { Send-Api 'timer?min=0' } else { Send-Api 'timer?min=25'; Show-Notice 'Focus started · 25 minutes' '' $amber 3 }
})

# --- music pill: any player Windows knows about (Spotify, YouTube in a browser...) ---
$music = New-Pill 'music' 300 190
$top = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,8' }
$artBox = New-Object Windows.Controls.Border -Property @{ Width = 44; Height = 44; CornerRadius = 8; Background = (& $brush '#2C2C2E'); Margin = '0,0,12,0' }
$artGrid = New-Object Windows.Controls.Grid
$ArtNote = New-Text '♫' 18 $muted $false; $ArtNote.HorizontalAlignment = 'Center'
$ArtImg = New-Object Windows.Controls.Border -Property @{ CornerRadius = 8 }
[void]$artGrid.Children.Add($ArtNote); [void]$artGrid.Children.Add($ArtImg); $artBox.Child = $artGrid
[Windows.Controls.DockPanel]::SetDock($artBox, 'Left'); [void]$top.Children.Add($artBox)
$trackBox = New-Object Windows.Controls.StackPanel -Property @{ VerticalAlignment = 'Center' }
$Track = New-Text '' 13 $white $true; $Artist = New-Text '' 12 $muted $false
[void]$trackBox.Children.Add($Track); [void]$trackBox.Children.Add($Artist); [void]$top.Children.Add($trackBox)
[void]$music.Detail.Children.Add($top)
$controls = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; HorizontalAlignment = 'Center'; Margin = '0,0,0,8' }
$Prev = New-IconButton ([string][char]0xE892) 'prev' 'Previous'; $Play = New-IconButton ([string][char]0xE768) 'play' 'Play or pause'; $Next = New-IconButton ([string][char]0xE893) 'next' 'Next'
$Play.Background = & $brush '#2C2C2E'; $Play.Margin = '8,0,8,0'
foreach ($b in $Prev, $Play, $Next) { [void]$controls.Children.Add($b); $b.Add_Click({ param($x) Send-Api "media?key=$($x.Tag)" }) }   # the service controls whichever app is shown
[void]$music.Detail.Children.Add($controls)
$ProgRow = New-Object Windows.Controls.Grid -Property @{ Margin = '0,0,0,8' }
foreach ($w in 40, -1, 40) { $cd = New-Object Windows.Controls.ColumnDefinition; $cd.Width = if ($w -gt 0) { [Windows.GridLength]::new($w) } else { [Windows.GridLength]::new(1, 'Star') }; $ProgRow.ColumnDefinitions.Add($cd) }
$PosText = New-Text '' 11 $muted $false
$barBack = New-Object Windows.Controls.Border -Property @{ Height = 4; CornerRadius = 2; Background = (& $brush '#33FFFFFF') }
$ProgFill = New-Object Windows.Controls.Border -Property @{ HorizontalAlignment = 'Left'; Width = 0; CornerRadius = 2; Background = $white }
$barBack.Child = $ProgFill; [Windows.Controls.Grid]::SetColumn($barBack, 1)
$DurText = New-Text '' 11 $muted $false; $DurText.TextAlignment = 'Right'; [Windows.Controls.Grid]::SetColumn($DurText, 2)
foreach ($e in $PosText, $barBack, $DurText) { [void]$ProgRow.Children.Add($e) }
[void]$music.Detail.Children.Add($ProgRow)
$volRow = New-Object Windows.Controls.DockPanel
$volIcon = New-Text ([string][char]0xE767) 13 $muted $false; $volIcon.FontFamily = $iconFont; $volIcon.Margin = '0,0,10,0'
$VolText = New-Text '' 12 $muted $false; $VolText.Width = 36; $VolText.TextAlignment = 'Right'
$Vol = New-Object Windows.Controls.Slider -Property @{ Minimum = 0; Maximum = 100; VerticalAlignment = 'Center'; Focusable = $false; IsMoveToPointEnabled = $true }
[void]$volRow.Children.Add($volIcon); [Windows.Controls.DockPanel]::SetDock($VolText, 'Right'); [void]$volRow.Children.Add($VolText); [void]$volRow.Children.Add($Vol)
[void]$music.Detail.Children.Add($volRow)
$script:volSetAt = [datetime]::MinValue
$Vol.Add_ValueChanged({
  if ($script:volFromCode) { return }
  $script:volSetAt = Get-Date
  [DeskNative]::SetVolume([int]$Vol.Value); $VolText.Text = "$([int]$Vol.Value)%"
})

# --- notifications pill ---
$notes = New-Pill 'notes' 420 300
$noteHead = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,4' }
$NoteBadges = New-Text '' 12 $muted $false; [Windows.Controls.DockPanel]::SetDock($NoteBadges, 'Right'); [void]$noteHead.Children.Add($NoteBadges)
[void]$noteHead.Children.Add((New-Text 'Notifications' 13 $white $true))
$NoteRows = New-Object Windows.Controls.StackPanel   # not $NoteList: names ignore case, and Update-Island has a $noteList of notifications
[void]$notes.Detail.Children.Add($noteHead); [void]$notes.Detail.Children.Add($NoteRows)

# --- pills that appear only when needed: mic/camera, meeting, download, build, network, low battery ---
function New-InfoPill([string]$key) {
  $p = New-Pill $key 300 260
  $p.Head = New-Text '' 13 $white $true
  $p.Body = New-Text '' 12 $muted $false; $p.Body.TextWrapping = 'Wrap'; $p.Body.Margin = '0,4,0,0'
  $p.Btn = New-Object Windows.Controls.Button -Property @{ Content = ''; Tag = $p; Margin = '0,10,0,0'; HorizontalAlignment = 'Left'; Background = $blue; Visibility = 'Collapsed' }
  foreach ($e in $p.Head, $p.Body, $p.Btn) { [void]$p.Detail.Children.Add($e) }
  return $p
}
$privP = New-InfoPill 'privacy'; $meetP = New-InfoPill 'meet'; $dlP = New-InfoPill 'dl'
$buildP = New-InfoPill 'build'; $netP = New-InfoPill 'net'; $btP = New-InfoPill 'bt'
$meetP.Btn.Content = 'Join'
# Dismiss: it stops taking over the island for this meeting (joining does the same); the small pill stays
[void]$meetP.Detail.Children.Remove($meetP.Btn); $meetRow = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
$meetP.Close = New-Object Windows.Controls.Button -Property @{ Content = 'Dismiss'; Margin = '8,10,0,0'; Background = (& $brush '#3A3A3C') }
[void]$meetRow.Children.Add($meetP.Btn); [void]$meetRow.Children.Add($meetP.Close); [void]$meetP.Detail.Children.Add($meetRow)
$meetP.Close.Add_Click({ $script:meetGone = "$($script:state.meeting.title)|$($script:state.meeting.start)"; Update-Island })
$meetP.Btn.Add_Click({
  $script:meetGone = "$($script:state.meeting.title)|$($script:state.meeting.start)"
  $u = "$($script:state.meeting.join)"
  # only a video-call link from your own calendar
  if ($u -match '^https://(meet\.google\.com|[\w.-]*zoom\.us|teams\.microsoft\.com|teams\.live\.com)/') { Start-Process $u }
})
$red = & $brush '#FF453A'; $orange = & $brush '#FF9F0A'
function G([int]$code) { [string][char]$code }

# hub extras: start a Claude session in a recent project, and one-click toggles
$projHead = New-Text 'Start Claude in' 12 $muted $false; $projHead.Margin = '0,14,0,6'
$ProjBox = New-Object Windows.Controls.WrapPanel
# Control Center style tiles: an icon over a short label, filled with colour while on
function New-Tile([int]$glyph, [string]$label) {
  $sp = New-Object Windows.Controls.StackPanel
  $g = New-Text (G $glyph) 18 $white $false; $g.FontFamily = $iconFont; $g.HorizontalAlignment = 'Center'
  $l = New-Text $label 11 $white $false; $l.HorizontalAlignment = 'Center'; $l.Margin = '0,6,0,0'
  [void]$sp.Children.Add($g); [void]$sp.Children.Add($l)
  $btn = New-Object Windows.Controls.Button -Property @{ Content = $sp; Width = 84; Height = 64; Padding = '4'; Margin = '0,0,8,0'; Background = $tile; FontWeight = 'Normal' }
  return @{ Btn = $btn; Glyph = $g; Label = $l }
}
$toggles = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,14,0,0' }
$DndT = New-Tile 0xE708 'Do not disturb'; $MicT = New-Tile 0xE720 'Mic on'; $ThemeT = New-Tile 0xE771 'Light mode'; $LockT = New-Tile 0xE72E 'Lock'
$LockT.Btn.Margin = '0'
$DndBtn = $DndT.Btn; $MicBtn = $MicT.Btn; $ThemeBtn = $ThemeT.Btn; $LockBtn = $LockT.Btn
foreach ($e in $DndBtn, $MicBtn, $ThemeBtn, $LockBtn) { [void]$toggles.Children.Add($e) }
foreach ($e in $toggles, $projHead, $ProjBox) { [void]$hub.Detail.Children.Add($e) }
$notifKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings'
$themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
function Test-Dnd { (Get-ItemProperty $notifKey -Name NOC_GLOBAL_SETTING_TOASTS_ENABLED -ErrorAction SilentlyContinue).NOC_GLOBAL_SETTING_TOASTS_ENABLED -eq 0 }
function Update-Toggles {
  $dnd = Test-Dnd
  $DndBtn.Background = if ($dnd) { $blue } else { $tile }; $DndT.Label.Text = if ($dnd) { 'Quiet: on' } else { 'Do not disturb' }
  $mic = [DeskNative]::MicMuted()
  $MicT.Glyph.Text = if ($mic -eq 1) { G 0xF781 } else { G 0xE720 }
  $MicT.Label.Text = if ($mic -eq 1) { 'Mic muted' } elseif ($mic -eq 0) { 'Mic on' } else { 'No mic' }; $MicBtn.Background = if ($mic -eq 1) { $red } else { $tile }
  $light = (Get-ItemProperty $themeKey -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 1
  $ThemeT.Glyph.Text = if ($light) { G 0xE708 } else { G 0xE706 }; $ThemeT.Label.Text = if ($light) { 'Dark mode' } else { 'Light mode' }
}
$DndBtn.Add_Click({
  # Windows' own switch for notification banners; the island also holds its pop-ups while it is on
  if (Test-Dnd) { Remove-ItemProperty $notifKey -Name NOC_GLOBAL_SETTING_TOASTS_ENABLED -ErrorAction SilentlyContinue }
  else { if (-not (Test-Path $notifKey)) { New-Item $notifKey -Force | Out-Null }; Set-ItemProperty $notifKey -Name NOC_GLOBAL_SETTING_TOASTS_ENABLED -Value 0 -Type DWord }
  Update-Toggles })
$MicBtn.Add_Click({ $m = [DeskNative]::MicMuted(); if ($m -ge 0) { [DeskNative]::SetMicMute($m -eq 0); Show-Notice $(if ($m -eq 0) { 'Microphone muted' } else { 'Microphone on' }) '' $(if ($m -eq 0) { $red } else { $green }) 2 }; Update-Toggles })
$ThemeBtn.Add_Click({
  $light = (Get-ItemProperty $themeKey -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 1
  $v = if ($light) { 0 } else { 1 }
  Set-ItemProperty $themeKey -Name AppsUseLightTheme -Value $v -Type DWord; Set-ItemProperty $themeKey -Name SystemUsesLightTheme -Value $v -Type DWord
  [DeskNative]::BroadcastTheme(); Update-Toggles })
$LockBtn.Add_Click({ [void][DeskNative]::LockWorkStation() })

# clicking the hub while it shows "Downloaded · file" shows that file in its folder
$script:noticeFile = $null
$hub.Compact.Add_MouseLeftButtonDown({
  if ($script:noticeFile -and (Get-Date) -lt $script:noticeUntil -and (Test-Path -LiteralPath $script:noticeFile)) { Start-Process explorer.exe "/select,`"$($script:noticeFile)`"" }
})

# the mouse wheel over the island moves the main pill left or right
$script:shownKeys = @(); $script:mainShown = 'hub'
$win.Add_PreviewMouseWheel({ param($x, $e)
  if ($script:findOpen) { return }
  if ($e.GetPosition($RowL).Y -gt 44) { return }   # below the pills' row is an open panel: the wheel scrolls it instead
  $keys = $script:shownKeys; $i = [array]::IndexOf($keys, $script:mainShown)
  $i = [Math]::Max(0, [Math]::Min($keys.Count - 1, $i + $(if ($e.Delta -lt 0) { 1 } else { -1 })))
  if ($keys.Count) { $script:mainKey = $keys[$i]; $script:promoteUntil = [datetime]::MinValue; Update-Island }
  $e.Handled = $true
})
$script:promoteKey = $null; $script:promoteUntil = [datetime]::MinValue
function Set-Promote([string]$key, [double]$seconds) { $script:promoteKey = $key; $script:promoteUntil = (Get-Date).AddSeconds($seconds) }

# fills the pills above from the state; returns which of them to show
function Update-Extras($s, $now) {
  $out = @{ before = @(); after = @(); meetSoon = $false }
  if (-not $s) { return $out }
  # mic / camera in use (green camera, orange mic, like a phone's privacy dots)
  $mic = @($s.privacy.mic | Where-Object { $_ }); $cam = @($s.privacy.cam | Where-Object { $_ })
  if ($mic.Count -or $cam.Count) {
    $privP.Dot.Fill = if ($cam.Count) { $green } else { $orange }
    $privP.Title.Text = if ($cam.Count) { "Camera on · $($cam -join ', ')" } else { "Mic on · $($mic -join ', ')" }; $privP.Right.Text = ''
    if ($cam.Count -and $mic.Count) { Set-Mini $privP -dot $green -glyph (G 0xE720) -color $orange } elseif ($cam.Count) { Set-Mini $privP -glyph (G 0xE714) -color $green } else { Set-Mini $privP -glyph (G 0xE720) -color $orange }
    $privP.Head.Text = 'In use right now'
    $privP.Body.Text = (@($(if ($cam.Count) { "Camera: $($cam -join ', ')" }), $(if ($mic.Count) { "Microphone: $($mic -join ', ')" })) | Where-Object { $_ }) -join "`n"
    $out.before += $privP
  }
  # next meeting, from 60 minutes before
  $mt = $s.meeting
  if ($mt) {
    $mins = [int][Math]::Ceiling(([datetime]$mt.start - $now).TotalMinutes)
    $when = if ($mins -gt 0) { "in $($mins)m" } else { 'now' }
    $out.meetSoon = $mins -le 2 -and $mins -ge -5 -and $script:meetGone -ne "$($mt.title)|$($mt.start)"   # not once you dismissed or joined it
    $meetP.Dot.Fill = if ($out.meetSoon) { $green } else { $blue }; $meetP.Title.Text = $mt.title; $meetP.Right.Text = $when
    Set-Mini $meetP -glyph (G 0xE787) -color $(if ($out.meetSoon) { $green } else { $blue }) -text $(if ($mins -gt 0) { "$($mins)m" } else { 'now' })
    $meetP.Head.Text = $mt.title; $meetP.Body.Text = "Starts $(([datetime]$mt.start).ToString('h:mm tt')) · $when"
    $meetP.Btn.Visibility = if ($mt.join) { 'Visible' } else { 'Collapsed' }
    $meetP.force = $out.meetSoon -and $mt.join   # opens itself with the Join button when it is about to start
    $out.before += $meetP
  }
  # downloads in progress (browsers don't say the total size, so it is size and speed)
  $dls = @($s.downloads | Where-Object { $_ })
  if ($dls.Count) {
    $d = $dls[0]
    $dlP.Dot.Fill = $blue; $dlP.Title.Text = "Downloading $($d.name)"; $dlP.Right.Text = "$($d.mbps) MB/s"
    Set-Mini $dlP -glyph (G 0xE896) -color $blue -text "$([int]$d.mb) MB"
    $dlP.Head.Text = $(if ($dls.Count -gt 1) { "$($dls.Count) downloads" } else { 'Downloading' })
    $dlP.Body.Text = ($dls | ForEach-Object { "$($_.name) · $($_.mb) MB · $($_.mbps) MB/s" }) -join "`n"
    $out.after += $dlP
  }
  # builds and tests in your terminals
  $run = @($s.builds.running | Where-Object { $_ }); $done = @($s.builds.done | Where-Object { $_ } | Sort-Object at)
  if ($run.Count -or $done.Count) {
    if ($run.Count) {
      $r = $run[0]
      $buildP.Dot.Fill = $amber; $buildP.Title.Text = $r.label; $buildP.Right.Text = Format-Clock $r.secs
      Set-Mini $buildP -glyph (G 0xE756) -color $amber -text (Format-Clock $r.secs)
    } else {
      $d = $done[-1]
      $buildP.Dot.Fill = if ($d.ok) { $green } else { $red }
      $buildP.Title.Text = "$($d.label) $(if ($d.ok) { 'passed' } else { 'failed' })"; $buildP.Right.Text = Format-Span ([TimeSpan]::FromSeconds($d.secs))
      Set-Mini $buildP -glyph $(if ($d.ok) { G 0xE73E } else { G 0xE711 }) -color $(if ($d.ok) { $green } else { $red }) -text $d.label -textColor $muted
    }
    $buildP.Head.Text = 'Builds and tests'
    $buildP.Body.Text = (@($run | ForEach-Object { "$($_.label) · running $(Format-Clock $_.secs)" }) + @($done | ForEach-Object { "$($_.label) · $(if ($_.ok) { 'passed' } else { 'failed' }) in $(Format-Span ([TimeSpan]::FromSeconds($_.secs)))" })) -join "`n"
    $out.after += $buildP
  }
  # network trouble only
  $n = $s.network
  if ($n -and (-not $n.up -or $n.ms -gt 100)) {
    $netP.Dot.Fill = $red
    $netP.Title.Text = if (-not $n.up) { 'No internet' } else { 'Slow network' }; $netP.Right.Text = if ($n.up) { "$($n.ms) ms" } else { '' }
    Set-Mini $netP -glyph (G 0xE774) -color $red -text $(if ($n.up) { "$($n.ms)ms" } else { 'off' }) -textColor $red
    $netP.Head.Text = $netP.Title.Text; $netP.Body.Text = if ($n.up) { "Ping to 1.1.1.1 is $($n.ms) ms" } else { "Can't reach the internet" }
    $out.after += $netP
  }
  # Bluetooth batteries at 20% or less
  $low = @($s.bluetooth | Where-Object { $_ -and $_.pct -le 20 } | Sort-Object pct)
  if ($low.Count) {
    $b = $low[0]; $col = if ($b.pct -le 10) { $red } else { $amber }
    $btP.Dot.Fill = $col; $btP.Title.Text = "$($b.name) battery low"; $btP.Right.Text = "$($b.pct)%"
    Set-Mini $btP -glyph (G (0xE850 + [Math]::Min(9, [int][Math]::Floor($b.pct / 10)))) -color $col -text "$($b.pct)%" -textColor $col
    $btP.Head.Text = 'Battery low'; $btP.Body.Text = ($low | ForEach-Object { "$($_.name) · $($_.pct)%" }) -join "`n"
    $out.after += $btP
  }
  return $out
}
# --- reminders (9)
$script:timers = New-Object Collections.ArrayList
function Add-Reminder([int]$min, [string]$label) {
  $label = "$label".Trim()
  if (-not $label) { $label = if ($min -ge 60) { "$($min / 60)-hour timer" } else { "$min-minute timer" } }
  [void]$script:timers.Add(@{ label = $label; end = (Get-Date).AddMinutes($min) }); Save-Timers
  $RemBox.Text = ''; [IslandWin]::SetActivatable($script:hwndIsland, $false)
  Show-Notice "Reminder set · $label" $(if ($min -ge 60) { "in $($min / 60)h" } else { "in $($min)m" }) $amber 2.5
  Update-Island
}
$timerP = New-Pill 'timer' 300 220
$TimerRows = New-Object Windows.Controls.StackPanel
[void]$timerP.Detail.Children.Add((New-Text 'Reminders' 13 $white $true)); [void]$timerP.Detail.Children.Add($TimerRows)

# --- screenshot shelf (10): each copied image is saved, so it can be dragged into any app as a file
$shotDir = Join-Path $env:LOCALAPPDATA 'DeskHub\shots'
$script:shots = New-Object Collections.ArrayList; $script:shotSig = ''
function Save-Shot {
  try {
    $img = [Windows.Clipboard]::GetImage(); if (-not $img) { return }
    [void](New-Item -ItemType Directory -Force $shotDir)
    $path = Join-Path $shotDir ('shot-{0}.png' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($img))
    $fs = [IO.File]::Create($path); try { $enc.Save($fs) } finally { $fs.Dispose() }
    $thumb = New-Object Windows.Media.Imaging.BitmapImage
    $thumb.BeginInit(); $thumb.UriSource = [uri]$path; $thumb.DecodePixelWidth = 248; $thumb.CacheOption = 'OnLoad'; $thumb.EndInit()
    [void]$script:shots.Insert(0, @{ path = $path; at = Get-Date; thumb = $thumb })
    while ($script:shots.Count -gt 6) { $script:shots.RemoveAt(6) }
    # the folder keeps the 20 newest
    Get-ChildItem $shotDir -Filter 'shot-*.png' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 20 | Remove-Item -ErrorAction SilentlyContinue
  } catch { Add-Content (Join-Path $env:TEMP 'deskhub-island.log') "$(Get-Date -f s) shot: $($_.Exception.Message)" }
}
$shotP = New-Pill 'shot' 420 220
$ShotWrap = New-Object Windows.Controls.WrapPanel
$shotHint = New-Text 'Drag into any app or chat · double-click to open' 11.5 $muted $false; $shotHint.Margin = '0,0,0,8'
foreach ($e in (New-Text 'Screenshots' 13 $white $true), $shotHint, $ShotWrap) { [void]$shotP.Detail.Children.Add($e) }
# makes an element draggable as the file or files in its Tag; a double click opens a single one
function Enable-Drag($el) {
  # captured, so a quick pull that leaves the element at once still counts; a button inside handles its own clicks first
  $el.Add_MouseLeftButtonDown({ param($x, $e) $script:dragFrom = $e.GetPosition($x); if ($e.ClickCount -eq 2 -and $x.Tag -is [string]) { $script:dragFrom = $null; Start-Process -FilePath $x.Tag } else { [void]$x.CaptureMouse() } })
  $el.Add_MouseLeftButtonUp({ param($x) $script:dragFrom = $null; $x.ReleaseMouseCapture() })
  $el.Add_MouseMove({ param($x, $e)
    if ($e.LeftButton -ne 'Pressed' -or -not $script:dragFrom) { return }
    $p = $e.GetPosition($x)
    if ([Math]::Abs($p.X - $script:dragFrom.X) + [Math]::Abs($p.Y - $script:dragFrom.Y) -lt 6) { return }   # a click, not a drag yet
    $script:dragFrom = $null; $x.ReleaseMouseCapture()
    $files = New-Object Collections.Specialized.StringCollection; $files.AddRange([string[]]@($x.Tag))
    $data = New-Object Windows.DataObject; $data.SetFileDropList($files)
    $script:dragOut = $true; try { [void][Windows.DragDrop]::DoDragDrop($x, $data, 'Copy') } finally { $script:dragOut = $false }   # not back onto the shelf
  })
}
function New-ShotThumb($sh) {
  $b = New-Object Windows.Controls.Border -Property @{ Width = 124; Height = 78; CornerRadius = 8; Margin = '0,0,8,8'; Cursor = 'Hand'; Tag = $sh.path; BorderBrush = $rowHover; BorderThickness = 1 }
  $b.Background = New-Object Windows.Media.ImageBrush($sh.thumb) -Property @{ Stretch = 'UniformToFill' }
  Enable-Drag $b
  return $b
}

# --- clipboard history (8): the last 10 texts, in memory only, never sent anywhere
$script:clips = New-Object Collections.ArrayList; $script:clipSig = ''
function Add-Clip([string]$t) {
  if (-not "$t".Trim()) { return }
  if ($t.Length -gt 20000) { $t = $t.Substring(0, 20000) }   # shortcut: very long copies are kept cut at 20,000 characters
  foreach ($c in @($script:clips)) { if ($c.text -eq $t) { $script:clips.Remove($c) } }
  [void]$script:clips.Insert(0, @{ text = $t; at = Get-Date })
  while ($script:clips.Count -gt 10) { $script:clips.RemoveAt(10) }
}
$clipP = New-Pill 'clip' 420 240
$ClipRows = New-Object Windows.Controls.StackPanel
$clipHint = New-Text 'Click to copy again · forgotten when DeskHub restarts' 11.5 $muted $false; $clipHint.Margin = '0,0,0,6'
foreach ($e in (New-Text 'Recently copied' 13 $white $true), $clipHint, $ClipRows) { [void]$clipP.Detail.Children.Add($e) }
function New-ClipRow($c, $now) {
  $row = New-Object Windows.Controls.Border -Property @{ Background = $clear; CornerRadius = 8; Padding = '8,5'; Margin = '-8,0,-8,0'; Tag = $c.text; Cursor = 'Hand' }
  $dp = New-Object Windows.Controls.DockPanel
  $ago = New-Text (Format-Span ($now - $c.at)) 11.5 $muted $false; $ago.Margin = '10,0,0,0'
  [Windows.Controls.DockPanel]::SetDock($ago, 'Right'); [void]$dp.Children.Add($ago)
  $one = ($c.text -replace '\s+', ' ').Trim()
  [void]$dp.Children.Add((New-Text $one 12.5 (& $brush '#D9FFFFFF') $false))
  $row.Child = $dp
  $row.Add_MouseEnter({ param($x) $x.Background = $rowHover })
  $row.Add_MouseLeave({ param($x) $x.Background = $clear })
  $row.Add_MouseLeftButtonDown({ param($x)
    try { [Windows.Clipboard]::SetText($x.Tag) } catch { return }
    $script:clipSeq = [DeskNative]::GetClipboardSequenceNumber()   # our own copy: no "Copied" pop-up
    Add-Clip $x.Tag; $script:clipSig = ''
    Show-Notice 'Copied again' 'clipboard' $blue 1.5
  })
  return $row
}

# fills the reminder, screenshot and clipboard pills; these need nothing from the service
function Update-Shelves($extra, $now) {
  $due = @($script:timers | Where-Object { $now -ge $_.end })
  if ($due.Count) {
    foreach ($t in $due) { $script:timers.Remove($t) }; Save-Timers; $what = ($due | ForEach-Object { $_.label }) -join ', '
    [Media.SystemSounds]::Exclamation.Play()   # a reminder rings even in do-not-disturb: you asked for it
    Show-Notice "⏰  $what" 'reminder' $amber 12
    Send-Phone "Reminder: $what"
  }
  $ts = @($script:timers | Sort-Object { $_.end })
  if ($ts.Count) {
    $left = Format-Clock ($ts[0].end - $now).TotalSeconds
    $timerP.Dot.Fill = $amber; $timerP.Title.Text = $ts[0].label; $timerP.Right.Text = $left
    Set-Mini $timerP -glyph (G 0xE916) -color $amber -text $left -textColor $amber
    if ($timerP.hover) {
      $TimerRows.Children.Clear()   # a few rows, redrawn each second for the countdowns
      foreach ($t in $ts) {
        $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,6,0,0' }
        $x = New-Object Windows.Controls.Button -Property @{ Content = (G 0xE711); FontFamily = $iconFont; FontSize = 10; Padding = '7,5'; Tag = $t; Margin = '10,0,0,0'; ToolTip = 'Cancel' }
        $x.Add_Click({ param($b) $script:timers.Remove($b.Tag); Save-Timers; Update-Island })
        $c = New-Text (Format-Clock ($t.end - $now).TotalSeconds) 12.5 $amber $true; $c.Margin = '10,0,0,0'
        foreach ($e in $x, $c) { [Windows.Controls.DockPanel]::SetDock($e, 'Right'); [void]$row.Children.Add($e) }
        [void]$row.Children.Add((New-Text $t.label 12.5 $white $false))
        [void]$TimerRows.Children.Add($row)
      }
    }
    $extra.before += $timerP
  }
  # screenshots from the last 30 minutes
  $recent = @($script:shots | Where-Object { ($now - $_.at).TotalMinutes -lt 30 })
  if ($recent.Count) {
    Set-PillPicture $shotP $recent[0].thumb
    $shotP.Title.Text = if ($recent.Count -gt 1) { "$($recent.Count) screenshots" } else { 'Screenshot' }; $shotP.Right.Text = 'drag me'
    Set-Mini $shotP -pic $recent[0].thumb -text $(if ($recent.Count -gt 1) { "$($recent.Count)" } else { '' }) -textColor $muted
    if ($shotP.hover) {
      $sig = ($recent | ForEach-Object { $_.path }) -join '|'
      if ($sig -ne $script:shotSig) { $script:shotSig = $sig; $ShotWrap.Children.Clear(); foreach ($sh in $recent) { [void]$ShotWrap.Children.Add((New-ShotThumb $sh)) } }
    }
    $extra.after += $shotP
  }
  if ($script:clips.Count) {
    $clipP.Dot.Fill = $grey; $clipP.Title.Text = 'Clipboard'; $clipP.Right.Text = "$($script:clips.Count) copied"
    Set-Mini $clipP -glyph (G 0xE77F) -color $muted -text "$($script:clips.Count)" -textColor $muted
    if ($clipP.hover) {
      $sig = "$($script:clips.Count)|$($script:clips[0].at)@" + $now.ToString('HH:mm')
      if ($sig -ne $script:clipSig) { $script:clipSig = $sig; $ClipRows.Children.Clear(); foreach ($c in $script:clips) { [void]$ClipRows.Children.Add((New-ClipRow $c $now)) } }
    }
    $extra.after += $clipP
  }
}

# --- agent pills, one per running agent ---
$agentPills = @{}
function New-AgentPill($id) {
  $p = New-Pill "a:$id" 420 200
  $p.NameT = New-Text '' 13 $white $true
  $p.SubT = New-Text '' 12 $muted $false
  $p.TaskL = New-Label 'You asked'
  $p.TaskT = New-Text '' 12.5 $white $false; $p.TaskT.TextWrapping = 'Wrap'; $p.TaskT.MaxHeight = 36   # two lines at most
  $p.ActL = New-Label 'Now'
  $p.ActT = New-Text '' 12.5 $muted $false; $p.ActT.TextWrapping = 'Wrap'; $p.ActT.MaxHeight = 36
  $p.StepL = New-Label 'Recent steps'
  $p.Steps = New-Object Windows.Controls.StackPanel
  # model, context use with a bar, tokens, CPU
  $p.StatT = New-Text '' 11.5 $muted $false; $p.StatT.Margin = '0,12,0,5'
  $ctxBack = New-Object Windows.Controls.Border -Property @{ Height = 4; CornerRadius = 2; Background = (& $brush '#33FFFFFF') }
  $p.CtxFill = New-Object Windows.Controls.Border -Property @{ HorizontalAlignment = 'Left'; Width = 0; CornerRadius = 2; Background = $green }
  $ctxBack.Child = $p.CtxFill; $p.CtxBar = $ctxBack
  $btns = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,10,0,0' }
  $p.ShowB = New-Object Windows.Controls.Button -Property @{ Content = 'Show window'; Tag = $p; Padding = '11,5'; FontSize = 12 }
  $p.ReplyB = New-Object Windows.Controls.Button -Property @{ Content = 'Reply'; Tag = $p; Padding = '11,5'; FontSize = 12; Margin = '8,0,0,0'; Background = $blue }
  $p.ShowB.Add_Click({ param($x) Show-AgentWindow $x.Tag.Agent })
  $p.ReplyB.Add_Click({ param($x) Open-Reply $x.Tag })
  $p.StopB = New-Object Windows.Controls.Button -Property @{ Content = 'Stop'; Tag = $p; Padding = '11,5'; FontSize = 12; Margin = '8,0,0,0' }
  $p.StopB.Add_Click({ param($x) Stop-Agent $x.Tag.Agent })
  [void]$btns.Children.Add($p.ShowB); [void]$btns.Children.Add($p.ReplyB); [void]$btns.Children.Add($p.StopB)
  $p.ReplyPanel = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,10,0,0'; Visibility = 'Collapsed' }
  $p.ReplyBox = New-Object Windows.Controls.TextBox -Property @{ Background = (& $brush '#2C2C2E'); Foreground = $white; CaretBrush = $white; BorderThickness = 0; Padding = '8,6'; FontSize = 13 }
  $p.ReplyBox.Add_KeyDown({ param($x, $e)
    if ($e.Key -eq 'Escape') { Close-Reply; $e.Handled = $true }
    elseif ($e.Key -eq 'Return') { $a = $script:replyPill.Agent; $t = $x.Text; Close-Reply; Send-Reply $t $a; $e.Handled = $true }
  })
  [void]$p.ReplyPanel.Children.Add($p.ReplyBox)
  $hint = New-Text 'Enter sends · Esc cancels' 11 $muted $false; $hint.Margin = '0,6,0,0'; [void]$p.ReplyPanel.Children.Add($hint)
  foreach ($e in $p.NameT, $p.SubT, $p.TaskL, $p.TaskT, $p.ActL, $p.ActT, $p.StepL, $p.Steps, $p.StatT, $p.CtxBar, $btns, $p.ReplyPanel) { [void]$p.Detail.Children.Add($e) }
  $p.Compact.Cursor = 'Hand'
  $p.Compact.Add_MouseLeftButtonDown({ param($x)
    Show-AgentWindow $x.Tag.Agent
  })
  return $p
}
# an icon for what an agent is doing; none means "thinking", shown as growing dots
function Get-ActivityGlyph([string]$act) {
  $c = switch -Regex ($act) {
    '^(Editing|Writing)' { 0xE70F; break }          # pencil
    '^Running' { 0xE756; break }                    # command prompt
    '^(Searching|Finding)' { 0xE721; break }        # magnifier
    '^Reading' { 0xE8A5; break }                    # document
    '^Using' { 0xE90F; break }                      # wrench
    '^Working with a helper' { 0xE716; break }      # people
    default { $null }
  }
  if ($c) { [string][char]$c } else { '' }
}
function Update-AgentPill($p, $a, $now) {  $p.Agent = $a
  $working = $a.status -eq 'working'; $waiting = $a.waiting -and -not $working
  $p.Dot.Fill = if ($working) { $amber } elseif ($waiting) { $blue } else { $green }
  $p.Dot.Opacity = if ($working -and $now.Second % 2) { 0.35 } else { 1 }   # a once-a-second blink; a running animation would cost constant CPU
  $p.Border.BorderBrush = if ($waiting) { $blue } else { $edge }
  $name = Get-Name $a
  # waiting: say where it stopped, in its own words
  $p.Title.Text = if ($working -and $a.activity) { $a.activity } elseif ($waiting -and $a.summary) { $a.summary } else { $name }
  $p.Title.MaxWidth = if ($waiting -and $a.summary) { 340 } else { 200 }
  $gitTxt = if ($a.git -and $a.git.changed) { "+$($a.git.changed)" } else { '' }
  $ws = $script:workStart[[string]$a.id]
  $p.Right.Text = if ($working -and $ws) { Format-Span ($now - $ws) } elseif ($waiting) { if ($gitTxt) { "$gitTxt files · waiting" } else { 'waiting' } } else { '' }
  if ($working) {
    $glyph = Get-ActivityGlyph $a.activity
    $span = if ($ws) { Format-Span ($now - $ws) } else { '' }
    if ($glyph) { Set-Mini $p -glyph $glyph -color $amber -text $span -textColor $muted }
    else { Set-Mini $p -text (('·' * (1 + $now.Second % 3)).PadRight(3) + '  ' + $span).TrimEnd() -textColor $amber }   # thinking: dots that grow each second
  } elseif ($waiting) { Set-Mini $p -glyph ([string][char]0xE8BD) -color $blue -text 'reply' -textColor $blue }
  else { Set-Mini $p -glyph ([string][char]0xE73E) -color $green -text $gitTxt -textColor $muted }
  $p.force = [bool]($script:replyPill -and $script:replyPill.Key -eq $p.Key)
  if ($p.hover -or $p.force) {
    $p.NameT.Text = if ($a.title -and $a.project) { "$($a.title) · $($a.project)" } else { $name }
    $p.SubT.Text = "$($a.kind) · open $(Format-Span ($now - [datetime]$a.since))$(if ($a.git -and $a.git.branch) { " · $($a.git.branch)$(if ($a.git.changed) { " +$($a.git.changed) files" })" })"
    $p.ActT.Text = if ($working) { if ($a.activity) { $a.activity } else { 'Working' } } elseif ($waiting) { if ($a.summary) { "Stopped at: $($a.summary)" } else { 'Finished · waiting for your reply' } } else { 'Ready' }
    $p.ActT.Foreground = if ($waiting) { $blue } else { $muted }
    $p.TaskT.Text = "$($a.task)"
    $p.TaskL.Text = if ($a.taskAt) { "YOU ASKED · $(Format-Span ($now - [datetime]$a.taskAt)) ago" } else { 'YOU ASKED' }
    foreach ($e in $p.TaskL, $p.TaskT) { $e.Visibility = if ($a.task) { 'Visible' } else { 'Collapsed' } }
    # the newest steps, rebuilt only when they change or the minute turns (for the "ago" times)
    $steps = @($a.steps | Where-Object { $_ } | Select-Object -First 6)
    $sig = (($steps | ForEach-Object { $_.at }) -join ',') + '@' + $now.ToString('HH:mm')
    if ($sig -ne $p.stepSig) {
      $p.stepSig = $sig; $p.Steps.Children.Clear()
      foreach ($st in $steps) {
        $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,1,0,1' }
        $ago = New-Text (Format-Span ($now - [datetime]$st.at)) 11.5 $muted $false; $ago.Margin = '10,0,0,0'
        [Windows.Controls.DockPanel]::SetDock($ago, 'Right'); [void]$row.Children.Add($ago)
        $g = New-Text $(if ($x = Get-ActivityGlyph $st.text) { $x } else { [string][char]0xE7C3 }) 11 $muted $false; $g.FontFamily = $iconFont; $g.Width = 20
        [void]$row.Children.Add($g); [void]$row.Children.Add((New-Text $st.text 12 (& $brush '#D9FFFFFF') $false))
        [void]$p.Steps.Children.Add($row)
      }
    }
    foreach ($e in $p.StepL, $p.Steps) { $e.Visibility = if ($steps.Count) { 'Visible' } else { 'Collapsed' } }
    $ctxMax = if ($a.context -gt 200000) { 1000000 } else { 200000 }
    $pct = if ($a.context) { [Math]::Min(100, [int](100 * $a.context / $ctxMax)) } else { 0 }
    $p.StatT.Text = (@(
      $(if ($a.model) { Format-Model $a.model }),
      $(if ($a.context) { "context $(Format-Tokens $a.context) of $(Format-Tokens $ctxMax) ($pct%)" }),
      $(if ($a.tokens) { "$(Format-Tokens $a.tokens) tokens today" }),
      "CPU $($a.cpu)%"
    ) | Where-Object { $_ }) -join '  ·  '
    $p.CtxBar.Visibility = if ($a.context) { 'Visible' } else { 'Collapsed' }
    $p.CtxFill.Width = 420 * $pct / 100
    $p.CtxFill.Background = if ($pct -ge 80) { $amber } else { $green }   # nearly full: Claude will soon compact or forget
    $p.ShowB.Visibility = if ($a.hwnd) { 'Visible' } else { 'Collapsed' }
    $p.ReplyB.Visibility = if ($a.hwnd -and $a.kind -eq 'Claude Code') { 'Visible' } else { 'Collapsed' }
    $p.StopB.Visibility = if ($a.hwnd -and $working) { 'Visible' } else { 'Collapsed' }
  }
}

# --- chat: open a session's card to read the conversation and type to it, as in its terminal ---
$script:chats = @{}; $script:chatOpen = @{}; $script:chatFocus = $null
$script:slimBar = [Windows.Markup.XamlReader]::Parse(@'
<Style xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="ScrollBar">
  <Setter Property="Width" Value="6"/><Setter Property="MinWidth" Value="6"/><Setter Property="Margin" Value="4,0,0,0"/>
  <Setter Property="Template"><Setter.Value>
    <ControlTemplate TargetType="ScrollBar">
      <Track Name="PART_Track" IsDirectionReversed="True">
        <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#66FFFFFF" CornerRadius="3"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
      </Track>
    </ControlTemplate>
  </Setter.Value></Setter>
</Style>
'@)
# runs in a short helper process: typing into another console means leaving this one, which DeskHub itself can't do
$sendWork = {
  param($x)
  $psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe', '-NoProfile -NonInteractive -Command "[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($env:DH_DLL)); if ([DeskConsole]::Send([int]$env:DH_PID, $env:DH_TEXT, [int]$env:DH_VK)) { exit 0 }; exit 1"'
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.EnvironmentVariables['DH_DLL'] = $x.dll; $psi.EnvironmentVariables['DH_PID'] = "$($x.pid)"; $psi.EnvironmentVariables['DH_TEXT'] = $x.text; $psi.EnvironmentVariables['DH_VK'] = "$($x.vk)"
  $pr = [Diagnostics.Process]::Start($psi); [void]$pr.WaitForExit(10000); $pr.ExitCode -eq 0
}
# Show window: brings up its terminal and, when the window holds several tabs, picks the session's own tab (the tab's name is its console's title)
$tabCmd = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes((@(
  '[void][Reflection.Assembly]::Load([IO.File]::ReadAllBytes($env:DH_DLL))'
  '$t = [DeskConsole]::Title([int]$env:DH_PID); if (-not $t) { exit 1 }'
  'Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes'
  '$root = [Windows.Automation.AutomationElement]::FromHandle([IntPtr][long]$env:DH_HWND)'
  '$tabs = @($root.FindAll(''Descendants'', (New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::TabItem))) | Where-Object { $_.Current.Name })'
  '$hit = @(@($tabs | Where-Object { $_.Current.Name -eq $t }) + @($tabs | Where-Object { $_.Current.Name.Contains($t) -or $t.Contains($_.Current.Name) }))[0]'
  'if (-not $hit) { exit 1 }'
  '$hit.GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()'
) -join "`n")))
$tabWork = {
  param($x)
  $psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe', "-NoProfile -NonInteractive -EncodedCommand $($x.cmd)"
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.EnvironmentVariables['DH_DLL'] = $x.dll; $psi.EnvironmentVariables['DH_PID'] = "$($x.pid)"; $psi.EnvironmentVariables['DH_HWND'] = "$($x.hwnd)"
  $pr = [Diagnostics.Process]::Start($psi); [void]$pr.WaitForExit(8000)
}
function Show-AgentWindow($a) {
  if (-not $a.hwnd) { Show-Notice 'No window: this session runs in the background' 'no window' $grey 3; return }
  # the tab first, then the window, so it comes up already showing this session
  Start-Back $tabWork @{ cmd = $tabCmd; dll = (Join-Path $PSScriptRoot 'bin\native.dll'); pid = $a.id; hwnd = $a.hwnd } { param($out, $x) [void][DeskNative]::Focus([long]$x.hwnd) }
}
function Send-Console($a, [string]$text, [int]$vk) {
  Start-Back $sendWork @{ dll = (Join-Path $PSScriptRoot 'bin\native.dll'); pid = $a.id; text = $text; vk = $vk; a = $a } {
    param($out, $x) if ("$($out[0])" -ne 'True') { if ($x.vk -eq 13) { Send-Reply $x.text $x.a } else { Stop-Agent $x.a } } }   # no console to reach: the old way, through its window
}
# a reply's markdown drawn for the chat: bold, code, links, headings, lists, code blocks and tables
$mdText = & $brush '#E6FFFFFF'; $mdLink = & $brush '#64D2FF'; $mdMono = 'Cascadia Mono, Consolas'
function Add-MdInlines($tb, [string]$s) {
  foreach ($part in [regex]::Split($s, '(\*\*[^*]+\*\*|`[^`]+`|\[[^\]]+\]\([^)\s]+\))')) {
    if (-not $part) { continue }
    if ($part -match '^\*\*(.+)\*\*$') { $r = New-Object Windows.Documents.Run($Matches[1]); $r.FontWeight = 'SemiBold'; $tb.Inlines.Add($r) }
    elseif ($part -match '^`(.+)`$') { $r = New-Object Windows.Documents.Run($Matches[1]); $r.FontFamily = $mdMono; $r.Background = & $brush '#3A3A3C'; $tb.Inlines.Add($r) }
    elseif ($part -match '^\[(.+)\]\(([^)\s]+)\)$') {
      $r = New-Object Windows.Documents.Run($Matches[1]); $u = $Matches[2]
      if ($u -match '^https?://') { $h = New-Object Windows.Documents.Hyperlink($r); $h.Foreground = $mdLink; $h.TextDecorations = $null; $h.Tag = $u; $h.ToolTip = $u; $h.Cursor = 'Hand'; $h.Add_Click({ param($x) Start-Process $x.Tag }); $tb.Inlines.Add($h) }
      else { $r.Foreground = $mdLink; $tb.Inlines.Add($r) }   # local paths are shown, not opened: an agent's reply shouldn't launch files
    }
    else { $tb.Inlines.Add((New-Object Windows.Documents.Run($part))) }
  }
}
function New-MdText([string]$s, [double]$size = 12.5, [bool]$bold = $false) {
  $tb = New-Object Windows.Controls.TextBlock -Property @{ TextWrapping = 'Wrap'; FontSize = $size; Foreground = $mdText; Margin = '0,1,0,1' }
  if ($bold) { $tb.FontWeight = 'SemiBold' }; Add-MdInlines $tb $s; return $tb
}
function New-Markdown([string]$md) {
  $sp = New-Object Windows.Controls.StackPanel; $lines = $md -split "\r?\n"; $i = 0
  while ($i -lt $lines.Count) {
    $ln = $lines[$i]
    if ($ln -match '^\s*```') {   # code block
      $code = New-Object Collections.ArrayList; $i++
      while ($i -lt $lines.Count -and $lines[$i] -notmatch '^\s*```') { [void]$code.Add($lines[$i]); $i++ }; $i++
      $b = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#141416'); CornerRadius = 8; Padding = '8,6'; Margin = '0,4,0,4' }
      $b.Child = New-Object Windows.Controls.TextBlock -Property @{ Text = ($code -join "`n"); FontFamily = $mdMono; FontSize = 11.5; Foreground = $mdText; TextWrapping = 'Wrap' }
      [void]$sp.Children.Add($b); continue
    }
    if ($ln -match '^\s*\|') {   # table: header row bold, the |---| row skipped
      $rows = New-Object Collections.ArrayList
      while ($i -lt $lines.Count -and $lines[$i] -match '^\s*\|') { if ($lines[$i] -notmatch '^\s*\|?[\s:|-]+\|?\s*$') { [void]$rows.Add(@($lines[$i].Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })) }; $i++ }
      $g = New-Object Windows.Controls.Grid -Property @{ Margin = '0,4,0,4' }; $n = ($rows | ForEach-Object { $_.Count } | Measure-Object -Maximum).Maximum
      for ($c = 0; $c -lt $n; $c++) { [void]$g.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition)) }
      for ($r = 0; $r -lt $rows.Count; $r++) {
        [void]$g.RowDefinitions.Add((New-Object Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
        for ($c = 0; $c -lt $n; $c++) {
          $cell = New-Object Windows.Controls.Border -Property @{ Padding = '6,3'; Background = (& $brush $(if ($r -eq 0) { '#3A3A3C' } elseif ($r % 2) { '#00000000' } else { '#14FFFFFF' })) }
          $cell.Child = New-MdText $(if ($c -lt $rows[$r].Count) { $rows[$r][$c] } else { '' }) 11.5 ($r -eq 0)
          [Windows.Controls.Grid]::SetRow($cell, $r); [Windows.Controls.Grid]::SetColumn($cell, $c); [void]$g.Children.Add($cell)
        }
      }
      $tw = New-Object Windows.Controls.Border -Property @{ CornerRadius = 6; ClipToBounds = $true; Child = $g }
      [void]$sp.Children.Add($tw); continue
    }
    if ($ln.Trim()) {
      if ($ln -match '^\s*#{1,6}\s+(.*)') { $t = New-MdText $Matches[1] 13.5 $true; $t.Margin = '0,6,0,2'; [void]$sp.Children.Add($t) }
      elseif ($ln -match '^(\s*)([-*+]|\d+[.)])\s+(.*)') {   # list item, nested by its indent
        $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = "$([Math]::Min(3, [int]($Matches[1].Length / 2)) * 14),1,0,1" }
        $m = New-Object Windows.Controls.TextBlock -Property @{ Text = $(if ($Matches[2] -match '\d') { $Matches[2] } else { [string][char]0x2022 }); Foreground = $muted; FontSize = 12.5; MinWidth = 14; Margin = '0,1,4,0' }
        [void]$row.Children.Add($m); [void]$row.Children.Add((New-MdText $Matches[3])); [void]$sp.Children.Add($row)
      }
      else { [void]$sp.Children.Add((New-MdText $ln)) }
    }
    $i++
  }
  return $sp
}
function New-ChatLine($l) {
  # whole messages: the chat has a fixed height and scrolls, so length can't stretch the pill; markdown marks and blank lines go
  $t = ("$($l.text)" -replace '\[([^\]]+)\]\([^)\s]+\)', '$1' -replace '\*\*|`|(?m)^#+\s*', '' -replace '(?m)^(\s*)[-*]\s+', ('$1' + [char]0x2022 + ' ') -replace '(\r?\n\s*){2,}', "`n").Trim()   # links show their text; list dashes become dots
  if ($t.Length -gt 6000) { $t = $t.Substring(0, 5999).TrimEnd() + '…' }   # shortcut: very long replies are cut so drawing stays fast, Show window has all of it
  if ($l.who -eq 'you') {
    $b = New-Object Windows.Controls.Border -Property @{ Background = $blue; CornerRadius = 12; Padding = '10,6'; Margin = '48,5,0,5'; HorizontalAlignment = 'Right' }
    $tb = New-Text $t 12.5 $white $false; $tb.TextWrapping = 'Wrap'; $b.Child = $tb; return $b
  }
  if ($l.who -eq 'tool') {
    $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,1,0,1' }
    $g = New-Text $(if ($x = Get-ActivityGlyph $t) { $x } else { [string][char]0xE7C3 }) 10.5 $muted $false; $g.FontFamily = $iconFont; $g.Width = 18
    [void]$row.Children.Add($g); [void]$row.Children.Add((New-Text $t 11.5 $muted $false)); return $row
  }
  $raw = "$($l.text)".Trim(); if ($raw.Length -gt 6000) { $raw = $raw.Substring(0, 5999) + '…' }
  $wide = $raw -match '(?m)^\s*\|'   # a table gets the full width
  $b = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#2C2C2E'); CornerRadius = 12; Padding = '10,6'; Margin = $(if ($wide) { '0,5,0,5' } else { '0,5,48,5' }); HorizontalAlignment = $(if ($wide) { 'Stretch' } else { 'Left' }) }
  $b.Child = New-Markdown $raw; return $b
}
function Get-Chat($a) {
  $id = [string]$a.id; $c = $script:chats[$id]
  if ($c) { $c.a = $a; return $c }
  $c = @{ a = $a; raw = ''; next = [datetime]::MinValue; busy = $false }
  $c.ui = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,10,0,0'; Cursor = 'Arrow' }
  $c.list = New-Object Windows.Controls.StackPanel
  $c.sv = New-Object Windows.Controls.ScrollViewer -Property @{ MaxHeight = 300; VerticalScrollBarVisibility = 'Auto'; Content = $c.list }   # as tall as the chat, then it scrolls
  $c.sv.Resources.Add([Windows.Controls.Primitives.ScrollBar], $script:slimBar)   # thin and grey, not the wide white Windows bar
  $c.live = New-Text '' 11.5 $amber $false; $c.live.Margin = '0,6,0,0'
  $grid = New-Object Windows.Controls.Grid -Property @{ Margin = '0,8,0,0' }
  $c.box = New-Object Windows.Controls.TextBox -Property @{ Background = $clear; Foreground = $white; CaretBrush = $white; BorderThickness = 0; Padding = '10,8'; FontSize = 13; AcceptsReturn = $true; TextWrapping = 'Wrap'; MaxHeight = 120; VerticalScrollBarVisibility = 'Auto'; Tag = $id }
  $c.hint = New-Text "Message $($a.kind)…" 13 $muted $false; $c.hint.Margin = '12,8,0,0'; $c.hint.IsHitTestVisible = $false
  [void]$grid.Children.Add($c.box); [void]$grid.Children.Add($c.hint)
  $boxB = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#2C2C2E'); CornerRadius = 12; Margin = '0,8,0,0'; Child = $grid }; $grid.Margin = '0'
  $c.box.Add_TextChanged({ param($x) $script:chats[$x.Tag].hint.Visibility = if ($x.Text) { 'Collapsed' } else { 'Visible' } })
  # a text box needs keyboard focus, which the island only takes while you type here
  $c.box.Add_PreviewMouseLeftButtonDown({ param($x) [IslandWin]::SetActivatable($script:hwndIsland, $true); [void]$win.Activate() })
  $c.box.Add_GotKeyboardFocus({ param($x) $script:chatFocus = $x.Tag })
  $c.box.Add_LostKeyboardFocus({ param($x) if ($script:chatFocus -eq $x.Tag) { $script:chatFocus = $null; [IslandWin]::SetActivatable($script:hwndIsland, $false) } })
  $c.box.Add_PreviewKeyDown({ param($x, $e)
    if ($e.Key -eq 'Return' -and -not ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Shift)) { $e.Handled = $true; Send-Chat $script:chats[$x.Tag] $x.Text }
    elseif ($e.Key -eq 'Escape') { $e.Handled = $true; [Windows.Input.Keyboard]::ClearFocus(); Update-Island }
  })
  $btns = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,8,0,0' }
  $c.winB = New-Object Windows.Controls.Button -Property @{ Content = 'Show window'; Tag = $id; Padding = '10,4'; FontSize = 12 }
  $c.winB.Add_Click({ param($x) Show-AgentWindow $script:chats[$x.Tag].a })
  $c.stopB = New-Object Windows.Controls.Button -Property @{ Content = 'Stop'; Tag = $id; Padding = '10,4'; FontSize = 12; Margin = '8,0,0,0' }
  $c.stopB.Add_Click({ param($x) [DeskSfx]::Play('close'); Send-Console $script:chats[$x.Tag].a '' 27 })   # Esc, what interrupts it in the terminal
  $keys = New-Text 'Enter to send · Esc to leave' 11 $muted $false; $keys.VerticalAlignment = 'Center'; $keys.HorizontalAlignment = 'Right'
  [void]$btns.Children.Add($c.winB); [void]$btns.Children.Add($c.stopB); [void]$btns.Children.Add($keys)
  foreach ($e in $c.sv, $c.live, $boxB, $btns) { [void]$c.ui.Children.Add($e) }
  $script:chats[$id] = $c; return $c
}
function Send-Chat($c, [string]$text) {
  $text = ($text -replace '\s*[\r\n]+\s*', ' ').Trim()   # one line: Enter in its terminal would send it early
  if (-not $text) { return }
  $c.box.Text = ''; [DeskSfx]::Play('tick')
  [void]$c.list.Children.Add((New-ChatLine @{ who = 'you'; text = $text })); $c.sv.ScrollToEnd()   # shows at once; the transcript catches up
  $c.next = (Get-Date).AddSeconds(1.5)
  Send-Console $c.a $text 13
}
function Update-Chat($c, $now) {
  $a = $c.a; $working = $a.status -eq 'working'
  # always one line and the Stop button keeps its space, so nothing below moves when Claude starts or stops
  $waiting = $a.waiting -and -not $working
  $c.live.Text = if ($working) { if ($a.activity) { $a.activity } else { 'Thinking…' } } elseif ($waiting) { 'Waiting for your reply' } else { 'Ready' }
  $c.live.Foreground = if ($working) { $amber } elseif ($waiting) { $blue } else { $muted }
  $c.stopB.Visibility = if ($working) { 'Visible' } else { 'Hidden' }
  $c.winB.Visibility = if ($a.hwnd) { 'Visible' } else { 'Collapsed' }   # a background session has no window to show
  $c.live.Visibility = if ($working -or $waiting) { 'Visible' } else { 'Hidden' }   # "Ready" is in the badge already; Hidden still keeps the line's space
  if ($c.busy -or $now -lt $c.next) { return }
  $c.busy = $true; $c.next = $now.AddSeconds($(if ($working) { 1.5 } else { 4 }))
  Start-Back { param($u) try { $wc = New-Object Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8; $wc.UploadString($u, 'POST', '') } catch { '' } } "$api/convo?id=$($a.id)" {
    param($out, $u)
    $c = $script:chats[[regex]::Match($u, 'id=(\d+)').Groups[1].Value]; if (-not $c) { return }
    $c.busy = $false; $json = "$($out[0])"
    if (-not $json -or $json -eq $c.raw) { return }
    $c.raw = $json; $r = $json | ConvertFrom-Json
    $atEnd = $c.sv.VerticalOffset -ge $c.sv.ScrollableHeight - 4
    $c.list.Children.Clear()
    if (-not $r.ok) {   # no transcript found: its recent steps
      foreach ($st in @($c.a.steps | Where-Object { $_ } | Select-Object -First 8)) { [void]$c.list.Children.Insert(0, (New-ChatLine @{ who = 'tool'; text = $st.text })) }
    } else {
      # the same step several times in a row is one line with a count
      $ls = New-Object Collections.ArrayList
      foreach ($l in @($r.lines)) { $p = if ($ls.Count) { $ls[$ls.Count - 1] }; if ($p -and $p.who -eq 'tool' -and $l.who -eq 'tool' -and $p.base -eq $l.text) { $p.n++; $p.text = "$($p.base)  ×$($p.n)" } else { [void]$ls.Add(@{ who = $l.who; text = $l.text; base = $l.text; n = 1 }) } }
      foreach ($l in $ls) { [void]$c.list.Children.Add((New-ChatLine $l)) }
    }
    if ($atEnd) { $c.sv.UpdateLayout(); $c.sv.ScrollToEnd() }
    Update-Island
  }
}

# --- provider pills: several sessions of one agent (Claude Code, Codex, Gemini...) share one pill ---
$clusterPills = @{}
$providerMarks = @{ 'Claude Code' = @('✳', '#D97757'); 'Codex' = @('◎', '#10A37F'); 'Gemini CLI' = @('✦', '#4796E3'); 'T3 Code' = @('▲', '#C7C7CC'); 'Antigravity' = @('◆', '#A142F4') }
function Get-ProviderMark([string]$kind) { if ($providerMarks.ContainsKey($kind)) { $providerMarks[$kind] } else { @('●', '#8E8E93') } }
function New-ClusterPill([string]$kind) {
  $p = New-Pill "k:$kind" 420 260   # wider runs past the island's window when other pills sit beside it
  $p.Kind = $kind
  $p.MGlyph.FontFamily = 'Segoe UI Symbol'   # the provider marks (✳ ◎ ✦); WPF doesn't fall back to it past the icon font
  $p.Dot.Visibility = 'Collapsed'   # the title's "1 working" already says it
  $p.HeadT = New-Text '' 13 $white $true; $p.HeadT.VerticalAlignment = 'Center'
  # pinned: stays open, and keeps the island out, after the mouse leaves
  $head = New-Object Windows.Controls.DockPanel
  $p.PinB = New-Object Windows.Controls.Button -Property @{ FontFamily = $iconFont; FontSize = 13; Padding = '7,4'; Tag = $p; VerticalAlignment = 'Center' }
  $p.PinB.Add_Click({ param($x) $q = $x.Tag; $q.Pinned = -not $q.Pinned; [DeskSfx]::Play('tick'); Sync-Pin $q; Update-Island })
  [Windows.Controls.DockPanel]::SetDock($p.PinB, 'Right'); $p.PinB.VerticalAlignment = 'Top'; [void]$head.Children.Add($p.PinB)
  # one chip per session, to open and close its chat; they scroll sideways with the wheel when they don't fit
  $p.Chips = New-Object Windows.Controls.WrapPanel   # any number of sessions: chips wrap onto new lines
  $p.Tabs = New-Object Windows.Controls.WrapPanel -Property @{ VerticalAlignment = 'Center' }   # home view: needs you / working / done
  $p.ChipSv = New-Object Windows.Controls.ScrollViewer -Property @{ HorizontalScrollBarVisibility = 'Disabled'; VerticalScrollBarVisibility = 'Auto'; MaxHeight = 110; Content = $p.Chips }; if ($script:slimBar) { $p.ChipSv.Resources.Add([Windows.Controls.Primitives.ScrollBar], $script:slimBar) }
  $p.Rows = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,8,0,0' }
  $p.RowSv = New-Object Windows.Controls.ScrollViewer -Property @{ VerticalScrollBarVisibility = 'Auto'; MaxHeight = 460; Content = $p.Rows }; if ($script:slimBar) { $p.RowSv.Resources.Add([Windows.Controls.Primitives.ScrollBar], $script:slimBar) }   # any number of session cards scroll
  [void]$head.Children.Add($p.HeadT); [void]$head.Children.Add($p.Tabs); [void]$head.Children.Add($p.ChipSv); [void]$p.Detail.Children.Add($head); [void]$p.Detail.Children.Add($p.RowSv)
  $p.MLogos = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; VerticalAlignment = 'Center' }; $p.Mini.Children.Insert(0, $p.MLogos)
  $p.GlowRot = New-Object Windows.Media.RotateTransform(0, 0.5, 0.5)
  $p.GlowBrush = New-Object Windows.Media.LinearGradientBrush -Property @{ RelativeTransform = $p.GlowRot }
  foreach ($o in 0, 0.5, 1) { [void]$p.GlowBrush.GradientStops.Add((New-Object Windows.Media.GradientStop((& $brush '#FF9F0A').Color, $o))) }
  # inner glow: an outer shadow gets cut square by the island's edges, so the tint turns inside the pill with the border
  $p.GlowFill = New-Object Windows.Media.LinearGradientBrush -Property @{ RelativeTransform = $p.GlowRot }
  foreach ($o in 0, 0.5, 1) { [void]$p.GlowFill.GradientStops.Add((New-Object Windows.Media.GradientStop($pillBg.Color, $o))) }
  Sync-Pin $p
  return $p
}
function Sync-Pin($p) {
  $p.PinB.Content = [string][char]$(if ($p.Pinned) { 0xE840 } else { 0xE718 })   # filled pin while pinned
  $p.PinB.Foreground = if ($p.Pinned) { $blue } else { $white }
  $p.PinB.ToolTip = if ($p.Pinned) { 'Unpin: closes when the mouse leaves' } else { 'Pin: stays open when the mouse leaves' }
}
# opens one session's chat, or closes it if it is the one open
function Switch-Chat([string]$id) {
  if ($script:chatOpen[$id]) { $script:chatOpen.Remove($id); [DeskSfx]::Play('close') } else { $script:chatOpen.Clear(); $script:chatOpen[$id] = $true; [DeskSfx]::Play('pop') }   # one at a time, so the pill stays a sensible size
  $script:rowsDirty = $true; Update-Island
}
# a session's state as a small tinted label: Working · 2m, Waiting, Ready
function New-StatusBadge($a, $now) {
  $working = $a.status -eq 'working'; $waiting = $a.waiting -and -not $working
  $t, $fg, $bg = if ($working) { "Working$(if ($a.workSince) { ' · ' + (Format-Span ($now - [datetime]$a.workSince)) })", $amber, '#2EFF9F0A' } elseif ($waiting) { 'Waiting for you', $blue, '#2E0A84FF' } else { 'Ready', $muted, '#1FFFFFFF' }
  $b = New-Object Windows.Controls.Border -Property @{ CornerRadius = 9; Padding = '8,2,8,3'; Background = (& $brush $bg); VerticalAlignment = 'Center'; Margin = '10,0,0,0' }
  $b.Child = New-Text $t 11 $fg $true; return $b
}
# selected: a light chip, like a picked tab; the name's colour says working (amber) or waiting (blue)
function New-SessionChip($a) {
  $working = $a.status -eq 'working'; $waiting = $a.waiting -and -not $working; $sel = [bool]$script:chatOpen[[string]$a.id]
  $b = New-Object Windows.Controls.Border -Property @{ CornerRadius = 14; Padding = '12,5,12,6'; Margin = '0,0,6,6'; Cursor = 'Hand'; Tag = [string]$a.id; Width = 128; Background = (& $brush $(if ($sel) { '#F2F2F7' } else { '#1C1C1E' })) }
  $n = if ($a.title) { "$($a.title)" } else { Get-Name $a }
  $fg = if ($sel) { & $brush '#1C1C1E' } elseif ($working) { $amber } elseif ($waiting) { $blue } else { & $brush '#D9FFFFFF' }
  $tb = New-Text $n 12 $fg $sel; $tb.TextTrimming = 'CharacterEllipsis'; $b.ToolTip = Get-Name $a   # same width for every chip, so the row never shifts
  $mk = Get-ProviderMark $a.kind; $lg = New-Text $mk[0] 11.5 (& $brush $mk[1]) $false; $lg.FontFamily = 'Segoe UI Symbol'; $lg.Margin = '0,0,6,0'; $lg.VerticalAlignment = 'Center'
  $row = New-Object Windows.Controls.DockPanel; [void]$row.Children.Add($lg); [void]$row.Children.Add($tb); $b.Child = $row
  $b.Add_MouseLeftButtonUp({ param($x) Switch-Chat $x.Tag })
  return $b
}
# one session as a card: status, name, what it's doing, what you asked, and its numbers; click brings its window up
# cards: hold one to bring up its window (it presses in while held); a click opens its chat
$script:hold = $null; $script:lastAct = @{}
function Set-CardScale($card, [double]$to, [double]$ms, $ease) {
  $s = $card.RenderTransform.Children[0]
  $an = New-Object Windows.Media.Animation.DoubleAnimation($to, [Windows.Duration]::new([TimeSpan]::FromMilliseconds($ms))); if ($ease) { $an.EasingFunction = $ease }
  $s.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $an); $s.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $an)
}
function Start-CardHold($card) {
  Set-CardScale $card 0.95 550 $null
  $t = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(550) }
  $script:hold = @{ card = $card; timer = $t; fired = $false }
  $t.Add_Tick({
    $h = $script:hold; if (-not $h) { return }
    $h.timer.Stop(); $h.fired = $true; [DeskSfx]::Play('pop')
    Set-CardScale $h.card 1 420 (New-Object Windows.Media.Animation.ElasticEase -Property @{ Oscillations = 1; Springiness = 5 })
    $a = @($script:state.agents | Where-Object { $_ -and [string]$_.id -eq $h.card.Tag })[0]; if ($a) { Show-AgentWindow $a }
  })
  $t.Start()
}
# true when it was a click: let go before the hold fired
function Stop-CardHold($card) {
  $h = $script:hold; if (-not $h -or $h.card -ne $card) { return $false }
  $script:hold = $null; $h.timer.Stop()
  if (-not $h.fired) { Set-CardScale $card 1 160 $null; return $true }
  return $false
}
# three dots that pulse in turn, like someone typing
function New-TypingDots($color) {
  $sp = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; VerticalAlignment = 'Center'; Margin = '0,0,7,0' }
  for ($i = 0; $i -lt 3; $i++) {
    $d = New-Object Windows.Shapes.Ellipse -Property @{ Width = 4; Height = 4; Fill = $color; Margin = '0,0,2.5,0'; Opacity = 0.25 }
    $an = New-Object Windows.Media.Animation.DoubleAnimation(0.25, 1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(420))) -Property @{ AutoReverse = $true; RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever; BeginTime = [TimeSpan]::FromMilliseconds($i * 160) }
    $d.BeginAnimation([Windows.Shapes.Ellipse]::OpacityProperty, $an); [void]$sp.Children.Add($d)
  }
  return $sp
}
# what it wants to do, with Allow / Deny typed into its terminal
function New-ApproveRow($a) {
  $ap = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,8,0,2' }
  $ok = New-Object Windows.Controls.Button -Property @{ Content = 'Allow'; Tag = $a; Padding = '14,4'; FontSize = 12; Background = $blue }
  $no = New-Object Windows.Controls.Button -Property @{ Content = 'Deny'; Tag = $a; Padding = '14,4'; FontSize = 12; Margin = '8,0,0,0' }
  # shortcut: Enter picks its menu's first choice (allow) and Esc refuses, as in its terminal; read its real choices if they ever differ
  $ok.Add_Click({ param($x) [DeskSfx]::Play('tick'); Send-Console $x.Tag '' 13; Show-Notice "Allowed: $($x.Tag.approval)" '' $green 2.5 })
  $no.Add_Click({ param($x) [DeskSfx]::Play('close'); Send-Console $x.Tag '' 27; Show-Notice "Denied: $($x.Tag.approval)" '' $amber 2.5 })
  $wt = New-Text "Wants to: $($a.approval)" 12 $blue $true; $wt.Margin = '0,6,0,0'; $wt.TextWrapping = 'Wrap'
  [void]$ap.Children.Add($ok); [void]$ap.Children.Add($no)
  return @($wt, $ap)
}
# home view: the agent's logo, and beside it a speech bubble with what it is doing right now
function New-AgentBubble($a, $now, [string]$text, [bool]$working, [bool]$waiting) {
  $row = New-Object Windows.Controls.DockPanel
  $node = New-Node $a.kind 24 $(if ($working) { 'working' } elseif ($waiting) { 'waiting' } else { 'ready' })
  $node.VerticalAlignment = 'Top'; $node.Margin = '0,0,10,0'; $node.ToolTip = $a.kind; [void]$row.Children.Add($node)
  $bub = New-Object Windows.Controls.Border -Property @{ CornerRadius = '4,16,16,16'; Padding = '12,7,12,9'; HorizontalAlignment = 'Left'; RenderTransformOrigin = '0,0'
    Background = (& $brush $(if ($working) { '#24FF9F0A' } elseif ($waiting) { '#240A84FF' } else { '#2C2C2E' })) }   # the square corner points at the logo, like a speech bubble
  if ($waiting) { $bub.BorderBrush = $blue; $bub.BorderThickness = 1 }
  $in = New-Object Windows.Controls.StackPanel
  # who, and how it is: how long it has worked, or that it needs you
  $hd = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,0,0,2' }
  $stT = if ($working) { if ($a.workSince) { Format-Span ($now - [datetime]$a.workSince) } else { 'working' } } elseif ($waiting) { 'needs you' } else { 'done' }
  $st = New-Text $stT 11 $(if ($working) { $amber } elseif ($waiting) { $blue } else { $muted }) $true; $st.Margin = '12,0,0,0'
  [Windows.Controls.DockPanel]::SetDock($st, 'Right'); [void]$hd.Children.Add($st)
  $nm = if ($a.title) { "$($a.title)" } else { Get-Name $a }; if ($nm -cmatch '^([A-Z0-9][A-Z0-9 ,.''!?&:/-]{5,}?)(\s*\(.*\))?$') { $nm = $Matches[1].Substring(0, 1) + $Matches[1].Substring(1).ToLower() + $Matches[2] }   # an all-caps title reads calmer in sentence case
  $nt = New-Text $nm 11.5 (& $brush '#B3FFFFFF') $true; $nt.TextTrimming = 'CharacterEllipsis'; [void]$hd.Children.Add($nt); [void]$in.Children.Add($hd)
  # what it says: typing dots while it works, its last words when done
  if ($working) {
    $ln = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }; [void]$ln.Children.Add((New-TypingDots $amber))
    $t = New-Text $(if ($text) { $text } else { 'Thinking…' }) 12.5 $amber $false; $t.TextTrimming = 'CharacterEllipsis'; $t.MaxWidth = 290; [void]$ln.Children.Add($t); [void]$in.Children.Add($ln)
  } else {
    $t = New-Text $(if ($text) { $text } else { 'Ready for a task' }) 12.5 $(if ($text) { & $brush '#EBFFFFFF' } else { $muted }) $false
    $t.TextWrapping = 'Wrap'; $t.MaxHeight = 52; $t.TextTrimming = 'CharacterEllipsis'; [void]$in.Children.Add($t)   # three lines at most
  }
  if ($a.approval) { foreach ($e in New-ApproveRow $a) { [void]$in.Children.Add($e) } }
  $bub.Child = $in; [void]$row.Children.Add($bub)
  # a new line pops out of the logo
  $key = "$($a.id)|$text|$working"
  if (-not $script:lastSay) { $script:lastSay = @{} }   # its own record: the text card keeps lastAct
  if ($script:lastSay[[string]$a.id] -ne $key) {
    $sc = New-Object Windows.Media.ScaleTransform(0.85, 0.85); $bub.RenderTransform = $sc
    $pop = New-Object Windows.Media.Animation.DoubleAnimation(1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(340))) -Property @{ EasingFunction = (New-Object Windows.Media.Animation.BackEase -Property @{ Amplitude = 0.4 }) }
    $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $pop); $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $pop)
  }
  $script:lastSay[[string]$a.id] = $key
  return $row
}
# a filter tab on the home view: name and count; the picked one is light
function New-AgentTab($p, [string]$key, [string]$name, [int]$n, $color, [bool]$on) {
  $b = New-Object Windows.Controls.Border -Property @{ CornerRadius = 12; Padding = '10,4,11,5'; Margin = '0,0,6,4'; Cursor = 'Hand'; Tag = @{ p = $p; t = $key }; Background = (& $brush $(if ($on) { '#3A3A3C' } else { '#00000000' })) }
  $r = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
  [void]$r.Children.Add((New-Text $name 12 $(if ($on) { $white } else { $muted }) $on))
  $c = New-Text " $n" 12 $(if ($n) { $color } else { $muted }) $true; [void]$r.Children.Add($c); $b.Child = $r
  $b.Add_MouseLeftButtonUp({ param($x) $x.Tag.p.tabPick = $x.Tag.t; $x.Tag.p.limit = 20; [DeskSfx]::Play('tick'); $script:rowsDirty = $true; Update-Island })
  return $b
}
# a finished session as a small logo: hover for its name and last words, click opens its chat, hold shows its window
function New-AgentTile($a) {
  $t = New-Object Windows.Controls.Border -Property @{ CornerRadius = 10; Padding = '3'; Margin = '0,0,4,4'; Cursor = 'Hand'; Tag = [string]$a.id; Background = $clear }
  $t.Child = New-Node $a.kind 18 'ready'
  $t.ToolTip = (@("$(if ($a.title) { $a.title } else { Get-Name $a })", "$($a.summary)" -replace '\[([^\]]+)\]\([^)\s]+\)', '$1') | Where-Object { $_ }) -join "`n"
  $tg = New-Object Windows.Media.TransformGroup; [void]$tg.Children.Add((New-Object Windows.Media.ScaleTransform(1, 1))); [void]$tg.Children.Add((New-Object Windows.Media.TranslateTransform(0, 0)))
  $t.RenderTransform = $tg; $t.RenderTransformOrigin = '0.5,0.5'
  $t.Add_MouseEnter({ param($x) $x.Background = & $brush '#1FFFFFFF' })
  $t.Add_MouseLeave({ param($x) $x.Background = $clear; [void](Stop-CardHold $x) })
  $t.Add_MouseLeftButtonDown({ param($x) Start-CardHold $x })
  $t.Add_MouseLeftButtonUp({ param($x) if (Stop-CardHold $x) { Switch-Chat $x.Tag } })
  return $t
}
function New-AgentRow($a, $now) {
  $working = $a.status -eq 'working'; $waiting = $a.waiting -and -not $working
  $card = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#1C1C1E'); CornerRadius = 10; Padding = '10,8'; Margin = '0,0,0,6'; Tag = [string]$a.id; Cursor = 'Hand' }
  if ($waiting) { $card.BorderBrush = $blue; $card.BorderThickness = 1 }
  $sp = New-Object Windows.Controls.StackPanel
  $top = New-Object Windows.Controls.DockPanel
  $r = New-StatusBadge $a $now; [Windows.Controls.DockPanel]::SetDock($r, 'Right'); [void]$top.Children.Add($r)
  $name = if ($a.title -and $a.project) { "$($a.title) · $($a.project)" } else { Get-Name $a }
  $mk = Get-ProviderMark $a.kind; $lg = New-Text $mk[0] 13 (& $brush $mk[1]) $false; $lg.FontFamily = 'Segoe UI Symbol'; $lg.Margin = '0,0,7,0'; $lg.VerticalAlignment = 'Center'; $lg.ToolTip = $a.kind; [void]$top.Children.Add($lg)
  $nt = New-Text $name 13 $white $true; $nt.VerticalAlignment = 'Center'; [void]$top.Children.Add($nt)
  [void]$sp.Children.Add($top)
  $now1 = $(if ($working) { if ($a.activity) { $a.activity } else { 'Thinking…' } } elseif ($a.summary) { $a.summary } else { '' }) -replace '\[([^\]]+)\]\([^)\s]+\)', '$1' -replace '\*\*|`', ''
  $open = [bool]$script:chatOpen[[string]$a.id]   # open: the chat says all this, so the card is just its title
  if ($now1 -and -not $open -and $working) {
    $bub = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#2EFF9F0A'); CornerRadius = 10; Padding = '9,4,10,4'; Margin = '0,6,0,0'; HorizontalAlignment = 'Left'; RenderTransformOrigin = '0,0.5' }
    $br = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }; [void]$br.Children.Add((New-TypingDots $amber))
    $bt = New-Text $now1 12 $amber $false; $bt.TextTrimming = 'CharacterEllipsis'; $bt.MaxWidth = 330; [void]$br.Children.Add($bt); $bub.Child = $br
    if ($script:lastAct[[string]$a.id] -ne $now1) {   # a new step: the bubble pops in
      $sc = New-Object Windows.Media.ScaleTransform(0.8, 0.8); $bub.RenderTransform = $sc; $bub.Opacity = 0
      $pop = New-Object Windows.Media.Animation.DoubleAnimation(1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(320))) -Property @{ EasingFunction = (New-Object Windows.Media.Animation.BackEase -Property @{ Amplitude = 0.45 }) }
      $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $pop); $sc.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $pop)
      $bub.BeginAnimation([Windows.Controls.Border]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation(0, 1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(200)))))
    }
    $script:lastAct[[string]$a.id] = $now1; [void]$sp.Children.Add($bub)
  }
  elseif ($now1 -and -not $open) { $t = New-Text $now1 12 $(if ($waiting) { $blue } else { & $brush '#D9FFFFFF' }) $false; $t.Margin = '0,4,0,0'; $t.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($t) }
  if ($a.task -and -not $open) { $t = New-Text "You asked: $($a.task)" 11.5 $muted $false; $t.Margin = '0,2,0,0'; [void]$sp.Children.Add($t) }
  if ($a.approval) { foreach ($e in New-ApproveRow $a) { [void]$sp.Children.Add($e) } }

  $ctxMax = if ($a.context -gt 200000) { 1000000 } else { 200000 }
  $facts = @(
    $(if ($a.model) { Format-Model $a.model }),
    $(if ($a.context) { "context $([Math]::Min(100, [int](100 * $a.context / $ctxMax)))%" }),
    $(if ($a.tokens) { "$(Format-Tokens $a.tokens) tokens" }),
    $(if ($a.git -and $a.git.branch) { "$($a.git.branch)$(if ($a.git.changed) { " +$($a.git.changed)" })" })
  ) | Where-Object { $_ }
  if ($facts -and -not $open) { $t = New-Text ($facts -join '  ·  ') 11 $muted $false; $t.Margin = '0,4,0,0'; [void]$sp.Children.Add($t) }
  if ($open) { $c = Get-Chat $a; if ($c.ui.Parent) { $c.ui.Parent.Children.Remove($c.ui) }; [void]$sp.Children.Add($c.ui) }   # the same chat moves to the new card, so nothing typed is lost
  $card.Child = $sp
  if (-not $open) { $card.Child = New-AgentBubble $a $now $now1 $working $waiting; $card.Background = $clear; $card.BorderThickness = 0; $card.Padding = '4,5'; $card.Uid = 'bubble' }
  $tg = New-Object Windows.Media.TransformGroup; [void]$tg.Children.Add((New-Object Windows.Media.ScaleTransform(1, 1))); [void]$tg.Children.Add((New-Object Windows.Media.TranslateTransform(0, 0)))
  $card.RenderTransform = $tg; $card.RenderTransformOrigin = '0.5,0.5'
  $card.Add_MouseEnter({ param($x) $x.Background = & $brush $(if ($x.Uid -eq 'bubble') { '#0FFFFFFF' } else { '#2C2C2E' }) })
  $card.Add_MouseLeave({ param($x) $x.Background = & $brush $(if ($x.Uid -eq 'bubble') { '#00000000' } else { '#1C1C1E' }); [void](Stop-CardHold $x) })   # sliding off cancels a hold
  # click opens or closes its chat, hold brings up its window; clicks inside the chat stay there
  $card.Add_MouseLeftButtonDown({ param($x) $c = $script:chats[$x.Tag]; if ($c -and $c.ui.IsMouseOver) { return }; Start-CardHold $x })
  $card.Add_MouseLeftButtonUp({ param($x) $c = $script:chats[$x.Tag]; if ($c -and $c.ui.IsMouseOver) { return }; if (Stop-CardHold $x) { Switch-Chat $x.Tag } })
  return $card
}
function Update-ClusterPill($p, $list, $now) {
  $work = @($list | Where-Object { $_.status -eq 'working' }); $wait = @($list | Where-Object { $_.waiting -and $_.status -ne 'working' })
 $p.Dot.Fill = if ($work.Count) { $amber } elseif ($wait.Count) { $blue } else { $green }
  $p.Dot.Opacity = if ($work.Count -and $now.Second % 2) { 0.35 } else { 1 }
  if (-not ($wait.Count -or $work.Count)) { $p.Border.BorderBrush = $edge }
  $parts = @("$($list.Count) sessions") + @($(if ($work.Count) { "$($work.Count) working" }), $(if ($wait.Count) { "$($wait.Count) waiting" }) | Where-Object { $_ })
  $p.Title.Text = $p.Kind; $p.Right.Text = ($parts | Select-Object -Skip 1) -join ' · '
  if (-not $p.Right.Text) { $p.Right.Text = "$($list.Count) open" }
  $ny = $script:needYou; if ($ny -and $now -lt $ny.until -and @($list | Where-Object { [string]$_.id -eq $ny.id }).Count) { $p.Title.Text = $ny.text; $p.Right.Text = '' }
  # bubble: the provider's mark and how many; blue when one waits for you, amber while any works
  $txt = if ($wait.Count) { "$($list.Count) · reply" } elseif ($work.Count) { "$($work.Count)/$($list.Count)" } else { "$($list.Count)" }
  Set-Mini $p -text $txt -textColor $(if ($wait.Count) { $blue } elseif ($work.Count) { $amber } else { $muted })
  # one logo per session in its state colour: blue needs you, amber working, green done; the rest as +N
  $ordered = @($wait) + @($work) + @($list | Where-Object { $_ -notin $wait -and $_ -notin $work })
  $lsig = ($ordered | ForEach-Object { "$($_.kind)/$($_.status)/$($_.waiting)" }) -join '|'
  if ($lsig -ne $p.logoSig) {
    $p.logoSig = $lsig; $p.MLogos.Children.Clear()
    foreach ($a in @($ordered | Select-Object -First 6)) {
      $st = if ($a.status -eq 'working') { $amber } elseif ($a.waiting) { $blue } else { $green }
      $t = New-Text (Get-ProviderMark $a.kind)[0] 12.5 $st $false; $t.FontFamily = 'Segoe UI Symbol'; $t.Margin = '0,0,4,0'; $t.VerticalAlignment = 'Center'; [void]$p.MLogos.Children.Add($t)
    }
  }
  $p.MText.Text = if ($list.Count -gt 6) { "+$($list.Count - 6)  $txt" } else { $txt }; $p.MText.Margin = '2,0,0,0'
  # glow: a gradient that turns slowly round the edge, amber while working, blue when one needs you
  $glow = if ($wait.Count) { '#0A84FF', '#A142F4' } elseif ($work.Count) { '#FF9F0A', '#FF453A' } else { $null }
  if ($glow) {
    $p.GlowBrush.GradientStops[0].Color = (& $brush $glow[0]).Color; $p.GlowBrush.GradientStops[1].Color = (& $brush $glow[1]).Color; $p.GlowBrush.GradientStops[2].Color = (& $brush $glow[0]).Color
    # mixed into the pill's own colour, keeping its opacity: a see-through tint would show the desktop behind
    $bg = $pillBg.Color; $mix = { param($hex, $t) $c = (& $brush $hex).Color; [Windows.Media.Color]::FromArgb($bg.A, [byte]($bg.R + ($c.R - $bg.R) * $t), [byte]($bg.G + ($c.G - $bg.G) * $t), [byte]($bg.B + ($c.B - $bg.B) * $t)) }
    $p.GlowFill.GradientStops[0].Color = & $mix $glow[0] 0.28; $p.GlowFill.GradientStops[1].Color = $bg; $p.GlowFill.GradientStops[2].Color = & $mix $glow[1] 0.2
    if (-not $p.glowOn) { $p.glowOn = $true; $p.GlowRot.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-Object Windows.Media.Animation.DoubleAnimation(0, 360, [Windows.Duration]::new([TimeSpan]::FromSeconds(3))) -Property @{ RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever })) }
    $p.Border.BorderBrush = $p.GlowBrush; $p.Border.BorderThickness = 1.5; $p.Border.Background = $p.GlowFill
  } elseif ($p.glowOn) { $p.glowOn = $false; $p.GlowRot.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null); $p.Border.BorderThickness = 1; $p.Border.Background = $pillBg }   # stopped: no animation left running
  $typing = [bool]($script:chatFocus -and @($list | Where-Object { [string]$_.id -eq $script:chatFocus }).Count)
  $p.force = $typing -or [bool]$p.Pinned   # stays open while you type, or while pinned
  $opening = -not $p.wasOpen; $p.wasOpen = [bool]($p.hover -or $p.force)   # just opened: the cards slide in again
  if ($opening -and $p.wasOpen) { $script:rowsDirty = $true }
  if ($p.hover -or $p.force) {
    $p.HeadT.Text = $parts -join '  ·  '
    # home view: tabs for needs you / working / done; it opens on the most urgent, and a click keeps your pick while it stays open
    $done = @($list | Where-Object { $_ -notin $wait -and $_ -notin $work })
    if ($opening -or -not $p.limit) { $p.tabPick = $null; $p.limit = 20 }
    $tab = if ($p.tabPick) { $p.tabPick } elseif ($wait.Count) { 'wait' } elseif ($work.Count) { 'work' } else { 'done' }
    $group = @(switch ($tab) { 'wait' { $wait } 'work' { $work } default { $done } })
    $page = @($group | Select-Object -First $p.limit)   # the first 20, then "Show more": hundreds of rows would make every redraw slow
    $sel = @($list | Where-Object { $script:chatOpen[[string]$_.id] })
    # redrawn only when what is on screen changes, so with many sessions the others' steps don't rebuild the list
    $vis = if ($sel.Count) { $sel } elseif ($tab -eq 'done') { @() } else { $page }
    $sig = "$tab/$($p.limit)/$($wait.Count)/$($work.Count)/$($done.Count)/" + (($vis | ForEach-Object { "$($_.id)/$($_.status)/$($_.waiting)/$($_.activity)/$($_.summary)/$($_.task)/$($_.approval)" }) -join '|') + '@' + $now.ToString('HH:mm')
    if ($tab -eq 'done' -and -not $sel.Count) { $sig += ';' + (($page | ForEach-Object { "$($_.id)$($_.kind)" }) -join ',') }
    if ($sel.Count) { $sig += ';' + (($list | ForEach-Object { "$($_.id)/$($_.status)/$($_.waiting)" }) -join ',') }   # the chips show every session's colour
    $sig += ';' + ($script:chatOpen.Keys -join ',')
    if (($sig -ne $p.rowSig -or $script:rowsDirty) -and -not $typing) {   # not while typing: rebuilding would take the text box away
      $p.rowSig = $sig; $script:rowsDirty = $false; $p.Rows.Children.Clear(); $p.Chips.Children.Clear(); $p.Tabs.Children.Clear()
      if ($sel.Count) {
        # a chat open: that session, with a chip per session to switch and Home to go back
        $hb = New-Object Windows.Controls.Border -Property @{ CornerRadius = 14; Padding = '11,5,12,6'; Margin = '0,0,6,6'; Cursor = 'Hand'; Background = (& $brush '#1C1C1E'); ToolTip = 'All sessions' }
        $hr = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }; $hg = New-Text ([string][char]0xE80F) 12 $white $false; $hg.FontFamily = $iconFont; $hg.Margin = '0,1,6,0'
        [void]$hr.Children.Add($hg); [void]$hr.Children.Add((New-Text 'Home' 12 $white $false)); $hb.Child = $hr
        $hb.Add_MouseLeftButtonUp({ $script:chatOpen.Clear(); [DeskSfx]::Play('close'); $script:rowsDirty = $true; Update-Island })
        [void]$p.Chips.Children.Add($hb)
        foreach ($a in $list) { [void]$p.Chips.Children.Add((New-SessionChip $a)) }   # oldest first and never reordered, so a chip doesn't move under the mouse
        foreach ($a in $sel) { [void]$p.Rows.Children.Add((New-AgentRow $a $now)) }
      } else {
        foreach ($t in @(@('wait', 'Needs you', $wait.Count, $blue), @('work', 'Working', $work.Count, $amber), @('done', 'Done', $done.Count, $green))) { [void]$p.Tabs.Children.Add((New-AgentTab $p $t[0] $t[1] $t[2] $t[3] ($t[0] -eq $tab))) }
        if ($tab -eq 'done') {
          $wp = New-Object Windows.Controls.WrapPanel -Property @{ Margin = '2,4,0,4' }
          foreach ($a in $page) { [void]$wp.Children.Add((New-AgentTile $a)) }
          [void]$p.Rows.Children.Add($wp)
        } else { foreach ($a in $page) { [void]$p.Rows.Children.Add((New-AgentRow $a $now)) } }
        if (-not $group.Count) { $e = New-Text $(switch ($tab) { 'wait' { 'Nothing needs you' } 'work' { 'Nothing is working' } default { 'Nothing finished yet' } }) 12.5 $muted $false; $e.Margin = '4,10,0,10'; [void]$p.Rows.Children.Add($e) }
        if ($group.Count -gt $p.limit) {
          $mb = New-Object Windows.Controls.Button -Property @{ Content = "Show $([Math]::Min(20, $group.Count - $p.limit)) more  ·  $($group.Count - $p.limit) left"; Tag = $p; Padding = '12,5'; FontSize = 12; Margin = '0,6,0,2'; HorizontalAlignment = 'Center' }
          $mb.Add_Click({ param($x) $x.Tag.limit += 20; $script:rowsDirty = $true; Update-Island })
          [void]$p.Rows.Children.Add($mb)
        }
      }
      $p.ChipSv.Visibility = if ($sel.Count) { 'Visible' } else { 'Collapsed' }; $p.Tabs.Visibility = if ($sel.Count) { 'Collapsed' } else { 'Visible' }; $p.HeadT.Visibility = 'Collapsed'
      # the home view slides in, the first few rows one after another, when it opens or its tab changes
      $view = if ($sel.Count) { 'chat' } else { "home/$tab" }
      if ($view -ne 'chat' -and ($p.view -ne $view -or $opening)) {
        $i = 0
        foreach ($cd in @($p.Rows.Children | Select-Object -First 8)) {
          $cd.Opacity = 0; $bt = [TimeSpan]::FromMilliseconds(40 + $i * 55); $i++
          $cd.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation(0, 1, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(240))) -Property @{ BeginTime = $bt }))
          if ($cd.RenderTransform -is [Windows.Media.TransformGroup]) {
            $tt = $cd.RenderTransform.Children[1]; $tt.Y = 12
            $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-Object Windows.Media.Animation.DoubleAnimation(12, 0, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(320))) -Property @{ BeginTime = $bt; EasingFunction = (New-Object Windows.Media.Animation.CubicEase -Property @{ EasingMode = 'EaseOut' }) }))
          }
        }
      }
      $p.view = $view
    }    foreach ($a in $list) { if ($script:chatOpen[[string]$a.id]) { Update-Chat (Get-Chat $a) $now } }
  }
}

# --- quick reply: type an answer to a Claude session without switching to it ---
$script:replyPill = $null
function Open-Reply($p) {
  Close-Reply
  $script:replyPill = $p; $p.ReplyBox.Text = ''; $p.ReplyPanel.Visibility = 'Visible'
  [IslandWin]::SetActivatable($script:hwndIsland, $true)   # a text box needs keyboard focus
  [void]$win.Activate(); [void]$p.ReplyBox.Focus(); [void][Windows.Input.Keyboard]::Focus($p.ReplyBox)
  Update-Island
}
function Close-Reply {
  if ($script:replyPill) { $script:replyPill.ReplyPanel.Visibility = 'Collapsed' }
  $script:replyPill = $null
  [IslandWin]::SetActivatable($script:hwndIsland, $false)
}
function Send-Reply([string]$text, $a) {
  $text = ($text -replace '[\r\n]+', ' ').Trim()
  if (-not $text -or -not $a) { return }
  [void][DeskNative]::Focus([long]$a.hwnd)
  Start-Sleep -Milliseconds 250
  $fg = [DeskNative]::Foreground()
  # type only into a terminal that is in front and showing this very session; anything else gets the clipboard
  $safe = $fg -eq [long]$a.hwnd -and [DeskNative]::ClassName($fg) -in 'CASCADIA_HOSTING_WINDOW_CLASS', 'ConsoleWindowClass' -and
          $a.title -and [DeskNative]::Title($fg).Contains($a.title)
  if ($safe -and [DeskNative]::TypeText($text)) { Show-Notice "Sent to $(Get-Name $a)" '' $green 2.5 }
  else { [Windows.Clipboard]::SetText($text); Show-Notice 'Reply copied · press Ctrl+V, Enter' 'clipboard' $blue 5 }
}
# Esc to a working agent, the key that interrupts it in its terminal; only when its own window is in front showing it
function Stop-Agent($a) {
  if (-not $a -or -not $a.hwnd) { return }
  [void][DeskNative]::Focus([long]$a.hwnd)
  Start-Sleep -Milliseconds 250
  $fg = [DeskNative]::Foreground()
  $safe = $fg -eq [long]$a.hwnd -and [DeskNative]::ClassName($fg) -in 'CASCADIA_HOSTING_WINDOW_CLASS', 'ConsoleWindowClass' -and
          $a.title -and [DeskNative]::Title($fg).Contains($a.title)
  if ($safe) { Add-Type -AssemblyName System.Windows.Forms; [Windows.Forms.SendKeys]::SendWait('{ESC}'); Show-Notice "Stopped $(Get-Name $a)" '' $amber 3 }
  else { Show-Notice 'Its window is up · press Esc there to stop it' '' $blue 5 }
}
$win.Add_Deactivated({ Close-Find $false; if ($script:replyPill) { Close-Reply } else { [IslandWin]::SetActivatable($script:hwndIsland, $false) } })

# --- notices: short messages that take over the hub pill for a few seconds ---
$script:notice = $null; $script:noticeRight = ''; $script:noticeBrush = $green; $script:noticeUntil = [datetime]::MinValue
function Show-Notice([string]$text, [string]$right, $dot, [double]$seconds) {
  $script:notice = $text; $script:noticeRight = $right; $script:noticeBrush = $dot; $script:noticeFile = $null
  $script:noticeUntil = (Get-Date).AddSeconds([Math]::Max($seconds, [Math]::Max(3, 1 + $text.Length / 15)))   # 3 s at least, longer text longer, so it can be read
}
# a new notification takes over the notifications pill the same way
$script:flash = $null; $script:flashIcon = $null; $script:flashUntil = [datetime]::MinValue
function Show-Flash([string]$text, $icon, [double]$seconds) { $script:flash = $text; $script:flashIcon = $icon; $script:flashUntil = (Get-Date).AddSeconds($seconds) }
# phone alert through ntfy.sh, only when you've been away from the PC for 2 minutes and set a topic
function Send-Phone([string]$text) {
  if ([DeskNative]::IdleSeconds() -lt 120) { return }
  try {
    $topic = (Get-Content (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json).ntfyTopic
    if ($topic) { $c = New-Object Net.WebClient; $c.Headers['Title'] = 'DeskHub'; $c.Encoding = [Text.Encoding]::UTF8; [void]$c.UploadStringTaskAsync("https://ntfy.sh/$([uri]::EscapeDataString($topic))", 'POST', $text) }
  } catch {}
}
function Read-PhoneApps { try { @((Get-Content (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json).phoneApps) } catch { @() } }

function New-AskCard($p) {
  $card = New-Object Windows.Controls.Border -Property @{ Background = (& $brush '#1C1C1E'); CornerRadius = 12; Padding = '12'; Margin = '0,0,0,8'; BorderBrush = $amber; BorderThickness = 1.5 }
  $sp = New-Object Windows.Controls.StackPanel
  $who = if ($p.title) { $p.title } elseif ($p.project) { "Claude Code · $($p.project)" } else { 'Claude Code' }
  if ($p.questions) { $card.Child = New-QuestionPanel $p $who; return $card }
  [void]$sp.Children.Add((New-Text $(if ($p.plan) { "$who has a plan" } else { "$who wants to use $($p.tool)" }) 13 $white $true))
  $cmd = New-Text $p.detail 12 $muted $false
  $cmd.FontFamily = 'Cascadia Mono, Consolas'; $cmd.TextWrapping = 'Wrap'; $cmd.MaxHeight = 50; $cmd.Margin = '0,6,0,10'
  if ($p.plan) {   # the whole plan, scrolling
    $cmd.FontFamily = 'Segoe UI'; $cmd.Foreground = & $brush '#D9FFFFFF'; $cmd.MaxHeight = [double]::PositiveInfinity; $cmd.Margin = '0'
    $cmd = New-Object Windows.Controls.ScrollViewer -Property @{ Content = $cmd; MaxHeight = 240; VerticalScrollBarVisibility = 'Auto'; Margin = '0,6,0,10' }
  }
  [void]$sp.Children.Add($cmd)
  $row = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
  $allow = New-Object Windows.Controls.Button -Property @{ Content = 'Allow'; Background = $blue; Tag = "$($p.id)|allow" }
  $deny = New-Object Windows.Controls.Button -Property @{ Content = 'Deny'; Tag = "$($p.id)|deny"; Margin = '8,0,0,0' }
  if ($p.plan) { $allow.Content = 'Approve'; $deny.Content = 'Keep planning' }
  foreach ($b in $allow, $deny) {
    $b.Add_Click({ param($s)
      $id, $d = $s.Tag -split '\|'
      Send-Api "decide?id=$id&d=$d"
      $script:answered[$id] = $true; $script:askSig = ''
      [DeskSfx]::Play($(if ($d -eq 'allow') { 'ok' } else { 'close' }))
      Show-Notice $(if ($d -eq 'allow') { 'Allowed' } else { 'Denied' }) '' $(if ($d -eq 'allow') { $green } else { $grey }) 2
      Update-Island })
    [void]$row.Children.Add($b)
  }
  [void]$sp.Children.Add($row)
  $card.Child = $sp
  return $card
}

# Claude's multiple-choice question: one row of option buttons per question, then Send
function New-QuestionPanel($p, $who) {
  $qs = @($p.questions); $picks = @(foreach ($q in $qs) { , (New-Object Collections.Generic.List[int]) })
  $sp = New-Object Windows.Controls.StackPanel
  [void]$sp.Children.Add((New-Text "$who asks" 13 $white $true))
  $send = New-Object Windows.Controls.Button -Property @{ Content = 'Send'; Background = $blue; IsEnabled = $false }
  for ($k = 0; $k -lt $qs.Count; $k++) {
    $t = New-Text "$($qs[$k].question)$(if ($qs[$k].multi) { ' (pick any)' })" 12.5 $white $false; $t.TextWrapping = 'Wrap'; $t.Margin = '0,8,0,6'; [void]$sp.Children.Add($t)
    $wrap = New-Object Windows.Controls.WrapPanel; $opts = @($qs[$k].options)
    for ($i = 0; $i -lt $opts.Count; $i++) {
      $b = New-Object Windows.Controls.Button -Property @{ Content = "$($opts[$i])"; Padding = '10,4'; FontSize = 12; FontWeight = 'Normal'; Background = $chip; Margin = '0,0,6,6'; Tag = @($picks[$k], $i, [bool]$qs[$k].multi, $wrap, $picks, $send) }
      $b.Add_Click({ param($s)
        $l, $i, $multi, $wrap, $all, $send = $s.Tag
        if ($multi) { if (-not $l.Remove($i)) { $l.Add($i) } } else { $l.Clear(); $l.Add($i) }
        foreach ($x in $wrap.Children) { $x.Background = if ($l.Contains($x.Tag[1])) { $blue } else { $chip } }
        $send.IsEnabled = -not @($all | Where-Object { $_.Count -eq 0 }).Count })
      [void]$wrap.Children.Add($b)
    }
    [void]$sp.Children.Add($wrap)
  }
  $row = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,4,0,0' }
  $send.Tag = @($p.id, $picks)
  $send.Add_Click({ param($s)
    $id, $picks = $s.Tag
    Send-Api "decide?id=$id&d=answer" (ConvertTo-Json -Compress -InputObject @($picks | ForEach-Object { , @($_) }))
    $script:answered["$id"] = $true; $script:askSig = ''; [DeskSfx]::Play('ok'); Show-Notice 'Answer sent' '' $green 2; Update-Island })
  $term = New-Object Windows.Controls.Button -Property @{ Content = 'Answer in terminal'; Tag = "$($p.id)"; Margin = '8,0,0,0' }
  $term.Add_Click({ param($s) Send-Api "decide?id=$($s.Tag)&d=expire"; $script:answered[$s.Tag] = $true; $script:askSig = ''; Update-Island })
  [void]$row.Children.Add($send); [void]$row.Children.Add($term); [void]$sp.Children.Add($row)
  $sp
}

$script:noteIcons = @{}
function Get-NoteIcon($n) {
  if (-not $n.icon) { return $null }
  if (-not $script:noteIcons.ContainsKey($n.appId)) {
    $b = New-Object Windows.Media.Imaging.BitmapImage
    $b.BeginInit(); $b.UriSource = [uri]"$api/appicon?app=$([uri]::EscapeDataString($n.appId))"; $b.DecodePixelWidth = 40; $b.EndInit()
    $script:noteIcons[$n.appId] = $b
  }
  return $script:noteIcons[$n.appId]
}
function New-NoteRow($n, $now) {
  $row = New-Object Windows.Controls.Border -Property @{ Background = $clear; CornerRadius = 8; Padding = '6,5'; Margin = '-6,0,-6,0'; Tag = $n.id; Cursor = 'Hand'; ToolTip = "Open $($n.app)" }
  $dp = New-Object Windows.Controls.DockPanel
  $icon = Get-NoteIcon $n
  if ($icon) { $el = New-Object Windows.Controls.Image -Property @{ Source = $icon; Width = 20; Height = 20 } }
  else {
    # no logo from Windows: a letter badge
    $el = New-Object Windows.Controls.Border -Property @{ Width = 20; Height = 20; CornerRadius = 5; Background = (& $brush '#3A3A3C') }
    $el.Child = New-Object Windows.Controls.TextBlock -Property @{ Text = "$($n.app)".Substring(0, [Math]::Min(1, "$($n.app)".Length)).ToUpper(); Foreground = $white; FontSize = 11; FontWeight = 'SemiBold'; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center' }
  }
  $el.Margin = '0,1,10,0'; $el.VerticalAlignment = 'Top'; [void]$dp.Children.Add($el)
  $r = New-Text (Format-Span ($now - [datetime]$n.at)) 12 $muted $false; $r.VerticalAlignment = 'Top'; $r.Margin = '8,1,0,0'
  [Windows.Controls.DockPanel]::SetDock($r, 'Right'); [void]$dp.Children.Add($r)
  $text = New-Object Windows.Controls.StackPanel
  [void]$text.Children.Add((New-Text $(if ($n.title) { "$($n.app) · $($n.title)" } else { $n.app }) 13 $white $true))
  if ($n.body) { $b = New-Text $n.body 12 $muted $false; $b.TextWrapping = 'Wrap'; $b.MaxHeight = 34; [void]$text.Children.Add($b) }
  [void]$dp.Children.Add($text)
  $row.Child = $dp
  $row.Add_MouseEnter({ param($x) $x.Background = $rowHover })
  $row.Add_MouseLeave({ param($x) $x.Background = $clear })
  $row.Add_MouseLeftButtonDown({ param($x) Send-Api "openapp?id=$($x.Tag)" })
  return $row
}

$script:artKey = $null; $script:artSource = $null
function Update-Music($m, $now) {
  $Track.Text = $m.title
  $Artist.Text = (@($m.artist, $m.app) | Where-Object { $_ }) -join ' · '
  $Play.Content = if ($m.playing) { [string][char]0xE769 } else { [string][char]0xE768 }
  if ($m.art -ne $script:artKey) {
    $script:artKey = $m.art; $script:artSource = $null
    if ($m.art) {
      $bmp = New-Object Windows.Media.Imaging.BitmapImage
      $bmp.BeginInit(); $bmp.UriSource = [uri]"$api/art?k=$($m.art)"; $bmp.DecodePixelWidth = 88; $bmp.EndInit()
      $script:artSource = $bmp
    }
    $ArtImg.Background = if ($script:artSource) { New-Object Windows.Media.ImageBrush($script:artSource) -Property @{ Stretch = 'UniformToFill' } } else { $null }
    $ArtNote.Visibility = if ($script:artSource) { 'Collapsed' } else { 'Visible' }
    Set-PillPicture $music $script:artSource
  }
  $music.Dot.Fill = $green
  $glow = if ($m.playing -and $m.color) { & $brush ($m.color -replace '^#', '#99') } else { $edge }   # 60% of the cover's colour
  if ("$($music.Border.BorderBrush)" -ne "$glow") { $music.Border.BorderBrush = $glow }
  Update-Song $m
  $music.Right.Text = if ($m.playing) { '' } else { 'paused' }
  if ($script:artSource) { Set-Mini $music -pic $script:artSource -bars $true } else { Set-Mini $music -text '♫' -textColor $green -bars $true }
  if (-not $m.playing -or -not [SoundBars]::Running) { Step-Bars $music $now.Second $m.playing }
  if ($m.duration -gt 0) {
    # the service answers every second or so; move the bar on between answers
    $pos = [double]$m.position; if ($m.playing) { $pos += ($now - [datetime]$m.at).TotalSeconds }
    $pos = [Math]::Min($pos, [double]$m.duration)
    $ProgRow.Visibility = 'Visible'; $PosText.Text = Format-Clock $pos; $DurText.Text = Format-Clock $m.duration
    $ProgFill.Width = 220 * $pos / $m.duration   # 300 wide panel less the two 40 px time columns
  } else { $ProgRow.Visibility = 'Collapsed' }
  if ($music.hover -and -not $Vol.IsMouseCaptureWithin -and ((Get-Date) - $script:volSetAt).TotalSeconds -gt 2) {
    $v = [DeskNative]::GetVolume()
    if ($v -ge 0) { $script:volFromCode = $true; $Vol.Value = $v; $script:volFromCode = $false; $VolText.Text = "$v%" }
  }
}

. (Join-Path $PSScriptRoot 'island-more.ps1')

$script:state = $null
$script:workStart = @{}; $script:seenBuilds = @{}; $script:seenNotes = @{}; $script:heldNotes = 0; $script:noteSig = ''; $script:chimed = @{}; $script:answered = @{}; $script:askSig = ''; $script:seenAsks = @{}; $script:rowSig = ''; $script:mainKey = 'hub'
$client = New-Object Net.WebClient; $client.Encoding = [Text.Encoding]::UTF8
$script:pending = $null

function Update-Island {
  $s = $script:state; $now = Get-Date

  # which pills to show, left to right: agents, hub, music, notifications
  $agents = @(if ($s) { $s.agents | Where-Object { $_ } })
  $noteList = @(if ($s) { $s.notifications | Where-Object { $_ } })
  # every provider gets one pill with a card per session and its chat, even with a single session
  $groups = @($agents | Group-Object { 'Agents' })   # one pill for all agents; each card shows its own logo
  $solo = @()
  $clusterOf = @{}
  foreach ($g in $groups) {
    if (-not $clusterPills.ContainsKey($g.Name)) { $clusterPills[$g.Name] = New-ClusterPill $g.Name }
    foreach ($a in $g.Group) { $clusterOf[[string]$a.id] = $clusterPills[$g.Name] }
  }
  foreach ($k in @($clusterPills.Keys)) { if (-not ($groups | Where-Object { $_.Name -eq $k })) { $clusterPills.Remove($k) } }
  foreach ($a in $solo) { if (-not $agentPills.ContainsKey([string]$a.id)) { $agentPills[[string]$a.id] = New-AgentPill $a.id } }
  foreach ($k in @($agentPills.Keys)) {
    if (-not ($solo | Where-Object { [string]$_.id -eq $k })) {
      if ($script:replyPill -and $script:replyPill.Key -eq "a:$k") { Close-Reply }
      $agentPills.Remove($k)
    }
  }
  $extra = Update-Extras $s $now
  Update-Shelves $extra $now; Update-Shelf $extra $now; Update-Mail $extra $now; Update-GitHub $extra $now; Update-Controls $extra $now; Update-Orch $extra $now
  # the summary goes away by itself, or once the mouse has been on it and left
  if ($script:dayOpen) { if ($dayP.hover) { $script:daySeen = $true } elseif ($script:daySeen -or $now -gt $script:dayUntil) { Close-Day } }
  if ($script:dayOpen) { $extra.before += $dayP }; if ($script:findOpen) { $extra.before += $findP }
  # game mode stays while it works, then goes 4 s after it's done, or once the mouse has been on it and left
  $gm = $script:game; if ($gm.open -and $gm.i -ge $gm.steps.Count) { if ($gameP.hover) { $gm.seen = $true } elseif ($gm.seen -or $now -gt $gm.until) { Close-Game } }
  if ($gm.open) { $extra.before += $gameP }
  # in order of the first session of each provider
  $agentShown = @(foreach ($g in $groups) { $clusterPills[$g.Name] })
  $shown = $agentShown + @($extra.before) + $hub
  if ($s -and $s.media) { $shown += $music }
  $shown += @($extra.after)
  if ($noteList.Count -or $now -lt $script:flashUntil) { $shown += $notes }

  # hub: the most urgent thing first
  $asks = @(if ($s) { $s.permissions | Where-Object { $_ -and -not $script:answered.ContainsKey([string]$_.id) } })
  $hub.force = $asks.Count -gt 0
  $hub.Border.BorderBrush = if ($asks.Count) { $amber } else { $edge }
  $pulse = $false
  $hub.Title.MaxWidth = if ($s -and $now -lt $script:noticeUntil) { 640 } else { 300 }   # a message is shown whole, not cut off
  if (-not $s) {
    $hub.Dot.Fill = $grey; $hub.Title.Text = 'DeskHub starting…'; $hub.Right.Text = ''
  } elseif ($now -lt $script:noticeUntil) {
    $hub.Dot.Fill = $script:noticeBrush; $hub.Title.Text = $script:notice; $hub.Right.Text = $script:noticeRight
  } elseif ($asks.Count) {
    $hub.Dot.Fill = $amber; $pulse = $true; $hub.Title.Text = if ($asks[0].questions) { 'Claude has a question' } elseif ($asks[0].plan) { 'Claude has a plan' } else { 'Claude needs your OK' }; $hub.Right.Text = if ($asks[0].questions -or $asks[0].plan) { '' } else { $asks[0].tool }
  } else {
    $focusLeft = if ($s.focus) { [datetime]$s.focus.endsAt - $now }
    if ($focusLeft -and $focusLeft.TotalSeconds -gt 0) {
      $hub.Dot.Fill = $amber; $hub.Title.Text = 'Focus'; $hub.Right.Text = '{0}:{1:00}' -f [int][Math]::Floor($focusLeft.TotalMinutes), $focusLeft.Seconds
    } else {
      $hub.Dot.Fill = $grey; $hub.Title.Text = $now.ToString('h:mm tt'); $hub.Right.Text = "CPU $($s.cpu)%"
    }
  }
  $hub.Dot.Opacity = if ($pulse -and $now.Second % 2) { 0.35 } else { 1 }
  $focusLeft = if ($s -and $s.focus) { [datetime]$s.focus.endsAt - $now }
  if ($focusLeft -and $focusLeft.TotalSeconds -gt 0) { Set-Mini $hub -text ('{0}:{1:00}' -f [int][Math]::Floor($focusLeft.TotalMinutes), $focusLeft.Seconds) -textColor $amber }
  else { Set-Mini $hub -text $now.ToString('h:mm') }
  if (($hub.hover -or $hub.force) -and $s) {
    # rebuild cards only when the requests change, so a hover or click isn't interrupted
    $askSig = ($asks | ForEach-Object id) -join ','
    if ($askSig -ne $script:askSig) {
      $script:askSig = $askSig; $AskList.Children.Clear()
      if (@($asks | Where-Object { -not $script:chimed.ContainsKey([string]$_.id) }).Count) { [DeskSfx]::Play('chime') }   # only for a new one
      foreach ($p in $asks) { [void]$AskList.Children.Add((New-AskCard $p)); $script:chimed[[string]$p.id] = $true }
    }
    $soon = @($s.calendar.events | Where-Object { $_ -and -not $_.allDay -and ([datetime]$_.start).AddMinutes(30) -gt $now -and [datetime]$_.start -lt $now.AddHours(24) } | Select-Object -First 3)
    $meetSig = (($soon | ForEach-Object { "$($_.start)$($_.title)" }) -join '|') + '@' + $now.ToString('HH:mm')
    if ($meetSig -ne $script:meetSig) {
      $script:meetSig = $meetSig; $MeetBox.Children.Clear()
      if ($soon.Count) { $lbl = New-Label 'Coming up'; $lbl.Margin = '0,0,0,4'; [void]$MeetBox.Children.Add($lbl) }
      foreach ($ev in $soon) {
        $at = [datetime]$ev.start
        $row = New-Object Windows.Controls.DockPanel -Property @{ Margin = '0,2,0,2' }
        $when = if ($at -le $now) { 'now' } elseif (($at - $now).TotalMinutes -lt 60) { "in $(Format-Span ($at - $now))" } elseif ($at.Date -eq $now.Date) { $at.ToString('h:mm tt') } else { 'tomorrow ' + $at.ToString('h:mm tt') }
        $t = New-Text $when 12 $(if (($at - $now).TotalMinutes -lt 15) { $amber } else { $muted }) $false; $t.Width = 120
        [void]$row.Children.Add($t)
        if ($ev.join -match '^https://') {
          $jb = New-Object Windows.Controls.Button -Property @{ Content = 'Join'; Tag = $ev.join; Padding = '10,3'; FontSize = 11.5; Background = $blue; Margin = '8,0,0,0' }
          $jb.Add_Click({ param($x) Start-Process $x.Tag })   # only https links from your own calendar
          [Windows.Controls.DockPanel]::SetDock($jb, 'Right'); [void]$row.Children.Add($jb)
        }
        [void]$row.Children.Add((New-Text $ev.title 12.5 $white $false))
        [void]$MeetBox.Children.Add($row)
      }
    }
    $u = $s.usage
    $UsageText.Text = if ($u) { "Claude today  $(Format-Tokens $u.todayTokens) tokens · $($u.todayReplies) replies     last 5 h  $(Format-Tokens $u.fiveHourTokens)" } else { '' }
    $TimerBtn.Content = if ($s.focus) { 'Stop focus' } else { 'Start 25-min focus' }
    $gpu = if ($s.gpu) { "GPU $($s.gpu.util)% $($s.gpu.temp)°" } else { 'GPU –' }
    $Stats.Text = "CPU $($s.cpu)%  ·  $gpu  ·  RAM $($s.ram.pct)%"
    $projSig = @($s.projects) -join ',' 
    if ($projSig -ne $script:projSig) {
      $script:projSig = $projSig; $ProjBox.Children.Clear()
      $i = 0
      foreach ($name in @($s.projects)) {
        $pb = New-Object Windows.Controls.Button -Property @{ Content = "+ $name"; Tag = $i; Padding = '10,5'; FontSize = 12; FontWeight = 'Normal'; Margin = '0,0,6,6'; Background = $chip }
        $pb.Add_Click({ param($x) Send-Api "newsession?i=$($x.Tag)"; Show-Notice "Starting Claude in $($x.Content.Substring(2))" '' $green 3 })
        [void]$ProjBox.Children.Add($pb); $i++
      }
    }
    if (-not $script:togglesShown) { $script:togglesShown = $true; Update-Toggles }
  } else { $script:togglesShown = $false }

  foreach ($a in $solo) { Update-AgentPill $agentPills[[string]$a.id] $a $now }
  foreach ($g in $groups) { Update-ClusterPill $clusterPills[$g.Name] @($g.Group) $now }
  if ($s -and $s.media) { Update-Music $s.media $now } else { Stop-Beat }

  # notifications: a new one flashes, otherwise the newest app's icon and the count
  $flashing = $now -lt $script:flashUntil
  $notes.Border.BorderBrush = if ($flashing) { $blue } else { $edge }
  $notes.Dot.Fill = $blue
  if ($flashing) { Set-PillPicture $notes $script:flashIcon; $notes.Title.Text = $script:flash; $notes.Right.Text = '' }
  elseif ($noteList.Count) {
    Set-PillPicture $notes (Get-NoteIcon $noteList[0])
    $notes.Title.Text = "$($noteList.Count)"; $notes.Right.Text = ''
    $icon = Get-NoteIcon $noteList[0]
    if ($icon) { Set-Mini $notes -pic $icon -text "$($noteList.Count)" } else { Set-Mini $notes -dot $blue -text "$($noteList.Count)" }
  }
  if ($notes.hover) {
    $noteSig = (($noteList | Select-Object -First 8 | ForEach-Object id) -join ',') + "#$($noteList.Count)@" + $now.ToString('HH:mm')
    if ($noteSig -ne $script:noteSig) {
      $script:noteSig = $noteSig; $NoteRows.Children.Clear()
      foreach ($n in $noteList | Select-Object -First 8) { [void]$NoteRows.Children.Add((New-NoteRow $n $now)) }
      if ($noteList.Count -gt 8) { $more = New-Text "+ $($noteList.Count - 8) more" 12 $muted $false; $more.Margin = '0,6,0,0'; [void]$NoteRows.Children.Add($more) }
      $NoteBadges.Text = ($noteList | Group-Object app | Sort-Object Count -Descending | Select-Object -First 3 | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ' · '
    }
  }

  # the main pill: what needs you right now, else the one you picked by clicking its bubble, else the hub
  $pk = $script:promoteKey
  if ($pk -like 'a:*' -and $clusterOf.ContainsKey($pk.Substring(2))) { $pk = $clusterOf[$pk.Substring(2)].Key }
  $promoted = if ($now -lt $script:promoteUntil) { $shown | Where-Object { $_.Key -eq $pk } | Select-Object -First 1 }
  $main = if ($script:findOpen) { $findP }
          elseif ($script:game.open) { $gameP }
          elseif ($promoted -and $pk -eq 'shelf') { $promoted }   # files are being dropped on it
          elseif ($asks.Count -or -not $s -or $now -lt $script:noticeUntil) { $hub }
          elseif ($promoted) { $promoted }
          elseif ($flashing -and $shown -contains $notes) { $notes }
          elseif ($extra.meetSoon) { $meetP }
          elseif ($script:dayOpen) { $dayP }
          else { $shown | Where-Object { $_.Key -eq $script:mainKey } | Select-Object -First 1 }
  # news: worth showing over a maximised window
  $script:news = if (($s -and $asks.Count) -or $now -lt $script:noticeUntil -or $promoted -or $flashing -or $extra.meetSoon -or $script:findOpen -or $script:dayOpen -or $script:game.open) { $main }
  if (-not $main) { $main = $hub }
  # the order never changes on a switch: the main pill grows in place and the old one shrinks to a bubble
  foreach ($p in $shown) { $p.bubble = $p -ne $main }
  $script:shownKeys = @($shown | ForEach-Object Key); $script:mainShown = $main.Key
  $rowSig = ($shown | ForEach-Object Key) -join ','
  if ($rowSig -ne $script:rowSig) { $script:rowSig = $rowSig
    $cut = [int][Math]::Floor($shown.Count / 2)   # an odd one goes to the main screen's side
    if ($join.Other -and $join.Other.X -gt $join.Main.X) { $cut = $shown.Count - $cut }
    Sync-Row $RowL @($shown | Select-Object -First $cut); Sync-Row $RowR @($shown | Select-Object -Skip $cut)
  }
  $script:shown = $shown; Sync-Size
}
# fits the pills, and the window around them, to what is in them
function Sync-Size {
  $tallest = 36; $side = 0, 0; $plan = 0, 0
  foreach ($p in $script:shown) {
    Resize-Pill $p; $w, $h = [double[]]($p.lastSize -split ' x '); if ($h -gt $tallest) { $tallest = $h }
    $i = [int]$RowR.Children.Contains($p.Border); $side[$i] += $w + 8
    # the main pill counts at its open width even when closed: opening it then never rescales the row, which would
    # slide it from under the mouse, close it, grow back, and open it again
    $plan[$i] += $(if ($p.bubble) { $w } else { $p.Compact.Measure([Windows.Size]::new([double]::PositiveInfinity, 34)); [Math]::Max([Math]::Max(44.0, $p.Compact.DesiredSize.Width + 4), $p.Width + 34) }) + 8
  }
  $room = $tallest + $(if ($tallest -gt 36) { 36 } else { 16 })   # an open pill springs a little past its size
  # more or larger pills than the screen has room for: all of them a little smaller, so none is cut off
  $need = if ($join.Other) { 2 * [Math]::Max($plan[0], $plan[1]) } else { $plan[0] + $plan[1] }
  $to = [Math]::Min(1.0, [Math]::Min($win.Width / $scale / ($need * 1.04 + 8), $join.Main.Height / $dpi / $scale / $room))   # 1.0, not 1: with a whole number PowerShell compares as integers and 0.75 rounds up to 1
  if ([Math]::Abs($to - $fit) -gt 0.001) {
    foreach ($r in $RowL, $RowR) {   # glides to the new size instead of jumping
      if ($r.LayoutTransform -isnot [Windows.Media.ScaleTransform] -or $r.LayoutTransform.IsFrozen) { $r.LayoutTransform = New-Object Windows.Media.ScaleTransform($fit, $fit) }
      foreach ($pr in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $r.LayoutTransform.BeginAnimation($pr, (New-Anim $to 280)) }
    }
    $script:fit = $to; $script:shaped = $false; $t = (Get-Date).AddMilliseconds(320); if ($t -gt $script:animUntil) { $script:animUntil = $t }   # the window shape waits for the glide
  }
  Set-WindowHeight ($room * $scale); $script:reach = $side[0], $side[1], $room; Sync-Shape
}

function Receive-State($json) {
  $new = $json | ConvertFrom-Json
  $now = Get-Date
  # do not disturb, or a calendar event in progress: no sounds or pop-ups
  $inMeeting = @($new.calendar.events | Where-Object { $_ -and -not $_.allDay -and $_.end -and [datetime]$_.start -le $now -and [datetime]$_.end -gt $now }).Count -gt 0
  $quiet = (Test-Dnd) -or $inMeeting
  foreach ($a in @($new.agents)) {
    if (-not $a) { continue }
    $k = [string]$a.id
    $was = if ($script:state) { @($script:state.agents) | Where-Object { $_.id -eq $a.id } }
    if ($a.approval -and -not ($was -and $was.approval)) {
      if (-not $quiet) { [Media.SystemSounds]::Exclamation.Play() }
      Send-Phone "$(Get-Name $a) wants to: $($a.approval)"
      Set-Promote "a:$k" 12; $script:needYou = @{ id = $k; text = "$(Get-Name $a) needs your OK"; until = $now.AddSeconds(12) }
    }
    if ($a.status -eq 'working' -and -not $script:workStart.ContainsKey($k)) { $script:workStart[$k] = $now }
    if ($a.status -ne 'working' -and $script:workStart.ContainsKey($k)) {
      # only a real stretch of work earns a sound, not a blip; the agent's own pill turns blue
      if ($was -and ($now - $script:workStart[$k]).TotalSeconds -ge 20) {
        if (-not $quiet) { [Media.SystemSounds]::Asterisk.Play() }
        Send-Phone "$(Get-Name $a) finished and is waiting for you"
        Set-Promote "a:$k" 8   # its pill takes over for a moment with where it stopped
        $script:needYou = @{ id = $k; text = "$(Get-Name $a) needs you"; until = $now.AddSeconds(8) }
      }
      $script:workStart.Remove($k)
    }
  }
  foreach ($p in @($new.permissions)) {
    if ($p -and -not $script:seenAsks.ContainsKey([string]$p.id)) {
      $script:seenAsks[[string]$p.id] = $true
      [Media.SystemSounds]::Exclamation.Play()
      Send-Phone "Claude wants to use $($p.tool): $(("$($p.detail)" -replace '\s+', ' ').Substring(0, [Math]::Min(160, ("$($p.detail)" -replace '\s+', ' ').Length)))"
    }
  }
  # new notifications: flash, or hold them while a focus timer runs; the first answer only records what is already there
  $focusOn = $script:hold = ($new.focus -and [datetime]$new.focus.endsAt -gt $now) -or $quiet
  foreach ($n in @($new.notifications | Where-Object { $_ } | Sort-Object at)) {
    $k = [string]$n.id
    if ($script:seenNotes.ContainsKey($k)) { continue }
    $script:seenNotes[$k] = $true
    if (-not $script:state) { continue }
    $line = if ($n.title) { "$($n.app) · $($n.title)$(if ($n.body) { ": $($n.body)" })" } else { $n.app }
    if (($now - [datetime]$n.at).TotalMinutes -gt 2) { continue }
    if ($focusOn) { $script:heldNotes++ } else { Show-Flash $line (Get-NoteIcon $n) 5 }
    if ($n.app -in (Read-PhoneApps)) { Send-Phone $line }
  }
  # a build or test that just ended takes over the main pill for a moment
  foreach ($d in @($new.builds.done | Where-Object { $_ })) {
    if ($script:seenBuilds.ContainsKey([string]$d.at)) { continue }
    $script:seenBuilds[[string]$d.at] = $true
    Set-Promote 'build' 6
    if (-not $quiet) { if ($d.ok) { [Media.SystemSounds]::Asterisk.Play() } else { [Media.SystemSounds]::Hand.Play() } }
    Send-Phone "$($d.label) $(if ($d.ok) { 'passed' } else { 'failed' })"
  }  if (-not $focusOn -and $script:heldNotes) {
    Show-Flash "$($script:heldNotes) notification$(if ($script:heldNotes -ne 1) { 's' }) while you were busy" $null 8
    $script:heldNotes = 0
  }
  if ($new.focus -and [datetime]$new.focus.endsAt -le $now -and -not $script:focusDone) {
    $script:focusDone = $true
    Show-Notice 'Focus session done · take a break' '' $green 8
    [Media.SystemSounds]::Asterisk.Play(); Send-Phone 'Focus session done'
    Send-Api 'timer?min=0'
  }
  if (-not $new.focus) { $script:focusDone = $false }
  $script:state = $new
  Watch-Day $quiet
}

# --- system pop-ups: copies, downloads, volume keys ---
$script:clipSeq = [DeskNative]::GetClipboardSequenceNumber()
$script:lastVol = [DeskNative]::GetVolume()
$downloads = Join-Path $HOME 'Downloads'
$script:dlSince = Get-Date
$script:tickNo = 0
function Watch-System {
  $seq = [DeskNative]::GetClipboardSequenceNumber()
  if ($seq -ne $script:clipSeq) {
    $script:clipSeq = $seq
    try {
      if ([Windows.Clipboard]::ContainsImage()) { Save-Shot; Show-Notice 'Screenshot copied' 'on the shelf' $blue 2.5 }
      elseif ([Windows.Clipboard]::ContainsFileDropList()) { $n = [Windows.Clipboard]::GetFileDropList().Count; Show-Notice "$n file$(if ($n -ne 1) { 's' }) copied" 'clipboard' $blue 2.5 }
      elseif ([Windows.Clipboard]::ContainsText()) {
        Show-Notice 'Copied' 'clipboard' $blue 1.5   # the pop-up never shows the text itself: it may be a password
        $hidden = @('ExcludeClipboardContentFromMonitorProcessing', 'CanIncludeInClipboardHistory', 'Clipboard Viewer Ignore') | Where-Object { [Windows.Clipboard]::ContainsData($_) }
        if (-not $hidden) { Add-Clip ([Windows.Clipboard]::GetText()) }
      }
    } catch {}
  }
  $v = [DeskNative]::GetVolume()
  if ($v -ne $script:lastVol) {
    $script:lastVol = $v
    if (((Get-Date) - $script:volSetAt).TotalSeconds -gt 2 -and $v -ge 0) {
      Show-Notice $(if ($v -eq 0) { 'Muted' } else { "Volume  " + ('▮' * [Math]::Ceiling($v / 10)) + ('▯' * (10 - [Math]::Ceiling($v / 10))) }) "$v%" $grey 1.5
    }
  }
  if (++$script:tickNo % 5 -eq 0 -and (Test-Path $downloads)) {
    $new = Get-ChildItem $downloads -File -ErrorAction SilentlyContinue |
      Where-Object { $_.LastWriteTime -gt $script:dlSince -and $_.Extension -notin '.crdownload', '.tmp', '.part', '.partial', '.download' } |
      Sort-Object LastWriteTime | Select-Object -Last 1
    if ($new) { $script:dlSince = $new.LastWriteTime; Show-Notice "Downloaded · $($new.Name)" 'click to show' $green 6; $script:noticeFile = $new.FullName }
  }
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(1000)
$timer.Add_Tick({
  try {
    Set-Place
    if ((Get-Date) -lt $script:animUntil) { return }   # mid-animation: try again next second
    Step-WindowHeight; Step-Trim
    if ($script:pending -and $script:pending.IsCompleted) {
      $done = $script:pending; $script:pending = $null   # clear first so one bad answer can't wedge the island
      if (-not $done.IsFaulted) { Receive-State $done.Result } else { $script:state = $null }
    }
    # never block the UI on the request; pick the answer up on a later tick
    if (-not $script:pending) { $script:pending = $client.DownloadStringTaskAsync("$api/state") }
    Watch-System
    if (-not $script:allHidden) { Update-Island } else { Stop-Beat }
  } catch { Add-Content (Join-Path $env:TEMP 'deskhub-island.log') "$(Get-Date -f s) $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
})
$timer.Start()
# shows and hides the two halves; the mouse is checked 20 times a second so the edge feels quick, the windows a third as often
$script:allHidden = $false; $script:edgeTicks = 0
$showTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(50) }
$showTimer.Add_Tick({
  Receive-Back
  if ([AskKey]::Presses -ne $script:askSeen) { $script:askSeen = [AskKey]::Presses; if (-not $script:allHidden) { Open-Find } }
  $c = [Windows.Forms.Cursor]::Position; $dx = $c.X - $join.X; $span = 460 * $scale * $dpi
  # the mouse must rest there a moment, and not where the left screen's window buttons are
  $edge = $c.Y -le $join.Main.Y + 1 -and [Math]::Abs($dx) -lt $span -and -not ($join.Other -and $dx -lt 0 -and $dx -gt -150 * $dpi)
  $script:edgeTicks = if ($edge) { $script:edgeTicks + 1 } else { 0 }
  if ($script:showBeat++ % 3 -and -not $edge) { return }
  $near = $RowL.IsMouseOver -or $RowR.IsMouseOver -or $script:replyPill -or $script:findOpen -or $RemBox.IsKeyboardFocused -or $script:chatFocus -or @($clusterPills.Values | Where-Object { $_.Pinned }).Count -or ($c.Y -lt $script:barBottom -and [Math]::Abs($dx) -lt $span)
  $full = $true; $seen = @()
  # fully transparent, not hidden: hiding a ShowDialog window ends the island
  foreach ($half in @($RowL, -100), @($RowR, 100)) {
    $cover = [IslandWin]::Cover($join.X + $half[1], $join.Main.Y + 30); $seen += $cover; if ($cover -ne 2) { $full = $false }
    $news = $cover -eq 1 -and $script:news -and $half[0].Children.Contains($script:news.Border)
    Set-BarShown $half[0] ($news -or (Test-BarShown $cover $half[0].Tag ($script:edgeTicks -ge 3) $near)) -60
  }
  Sync-Shape
  $script:covers = $seen; $script:allHidden = $full   # nothing to draw behind a game
  [AskKey]::Enable(-not $full)
})
$showTimer.Start()
$win.Add_Closed({ $timer.Stop(); $showTimer.Stop(); Stop-Beat })
# an error in a click or hover handler is logged instead of closing the island
# redraw right after any click, not on the next 1-second tick; after the clicked thing's own handler has run
$win.AddHandler([Windows.UIElement]::MouseLeftButtonUpEvent, [Windows.Input.MouseButtonEventHandler]{ [void]$win.Dispatcher.BeginInvoke([Action]{ if (-not $script:allHidden) { Update-Island } }) }, $true)
$win.Dispatcher.Add_UnhandledException({ param($x, $e) Add-Content (Join-Path $env:TEMP 'deskhub-island.log') "$(Get-Date -f s) handler: $($e.Exception.Message)"; $e.Handled = $true })
Update-Island
[void]$win.ShowDialog()
if ($script:again) { Restart-Self $PSCommandPath }
