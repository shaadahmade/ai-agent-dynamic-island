# DeskHub dock: pinned and open apps at the bottom, centred on the bezel between two screens (or on the only screen), in the island's style.
# Click opens, switches to or minimises an app; with several windows each click goes to the next one.
# Middle-click opens a new window; right-click lists windows and closes the dock.
# While it runs the Windows taskbar is hidden; the icons by the clock open Windows' own tray, language, quick settings and notification panels.
# Pins are the Windows taskbar's own: "Pin to taskbar" in the Start menu and the dock follows.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
. (Join-Path $PSScriptRoot 'lib.ps1')
trap { Add-Content (Join-Path $env:TEMP 'deskhub-dock.log') "$(Get-Date -f s) stopped: $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)"; break }
Import-Native 'native'; Import-Native 'dock'; Initialize-Motion
Set-Location $HOME   # apps started here inherit this folder
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'AboveNormal' } catch {}   # animations stay smooth while the PC is busy; idle almost always, so nothing else slows

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DeskHub dock" WindowStyle="None" AllowsTransparency="False" Background="Transparent" Topmost="True" ShowInTaskbar="False"
        ShowActivated="False" ResizeMode="NoResize" Height="84" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Focusable" Value="False"/><Setter Property="Foreground" Value="White"/>
      <Setter Property="Height" Value="46"/><Setter Property="MinWidth" Value="46"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid>
            <Border x:Name="h" Background="White" Opacity="0" CornerRadius="12"/>
            <ContentPresenter x:Name="c" RenderTransformOrigin="0.5,0.5" HorizontalAlignment="Center"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="h" Property="Opacity" Value="0.12"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="c" Property="RenderTransform"><Setter.Value><ScaleTransform ScaleX="0.9" ScaleY="0.9"/></Setter.Value></Setter></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="ToolTip">
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ToolTip">
          <Border Background="#1C1C1E" BorderBrush="#38FFFFFF" BorderThickness="1" CornerRadius="8" Padding="10,5">
            <TextBlock Text="{TemplateBinding Content}" Foreground="White" FontSize="12.5" MaxWidth="360" TextTrimming="CharacterEllipsis"/>
          </Border>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="ContextMenu">
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ContextMenu">
          <Border Background="#1C1C1E" BorderBrush="#38FFFFFF" BorderThickness="1" CornerRadius="12" Padding="5"><ItemsPresenter/></Border>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="MenuItem">
          <Border x:Name="b" Background="Transparent" CornerRadius="8" Padding="12,7">
            <TextBlock Text="{TemplateBinding Header}" Foreground="White" FontSize="12.5" MaxWidth="320" TextTrimming="CharacterEllipsis"/>
          </Border>
          <ControlTemplate.Triggers><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="b" Property="Background" Value="#2EFFFFFF"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid>
  <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
  <Grid.Resources><LinearGradientBrush x:Key="edge" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#38FFFFFF"/><GradientStop Color="#0AFFFFFF" Offset="1"/></LinearGradientBrush></Grid.Resources>
  <!-- two halves, flat where they meet, so they read as one bar behind the bezel; Sync-Fit shrinks them instead of overflowing when very many apps are open -->
  <Viewbox x:Name="HalfL" StretchDirection="DownOnly" Margin="20,4,0,6" HorizontalAlignment="Right" VerticalAlignment="Bottom">
    <Border Background="Black" CornerRadius="18,0,0,18" BorderThickness="1,1,0,1" BorderBrush="{StaticResource edge}" Padding="6,3">
      <StackPanel Orientation="Horizontal">
        <Button x:Name="StartBtn" ToolTip="Start" AutomationProperties.Name="Start">
          <Path Data="M0,0H10V10H0Z M11.5,0H21.5V10H11.5Z M0,11.5H10V21.5H0Z M11.5,11.5H21.5V21.5H11.5Z" Fill="#4CC2FF" VerticalAlignment="Center"/>
        </Button>
        <Button x:Name="ViewBtn" ToolTip="All windows and desktops" AutomationProperties.Name="All windows and desktops">
          <TextBlock Text="&#xE7C4;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" VerticalAlignment="Center"/>
        </Button>
        <StackPanel x:Name="AppsL" Orientation="Horizontal"/>
      </StackPanel>
    </Border>
  </Viewbox>
  <Viewbox x:Name="HalfR" Grid.Column="1" StretchDirection="DownOnly" Margin="0,4,20,6" HorizontalAlignment="Left" VerticalAlignment="Bottom">
    <Border Background="Black" CornerRadius="0,18,18,0" BorderThickness="0,1,1,1" BorderBrush="{StaticResource edge}" Padding="6,3">
      <StackPanel Orientation="Horizontal">
        <StackPanel x:Name="AppsR" Orientation="Horizontal"/>
        <Border Width="1" Height="26" Background="#2EFFFFFF" Margin="6,0,4,0"/>
        <Button x:Name="TrayBtn" MinWidth="30" ToolTip="Hidden icons" AutomationProperties.Name="Hidden icons">
          <TextBlock Text="&#xE70E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center"/>
        </Button>
        <Button x:Name="LangBtn" MinWidth="38" ToolTip="Switch keyboard language" AutomationProperties.Name="Keyboard language">
          <TextBlock x:Name="LangT" FontSize="11" TextAlignment="Center" VerticalAlignment="Center"/>
        </Button>
        <Button x:Name="QuickBtn" MinWidth="62" AutomationProperties.Name="Network, volume and quick settings">
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="NetT" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" Margin="0,0,9,0"/>
            <TextBlock x:Name="VolT" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16"/>
          </StackPanel>
        </Button>
        <Button x:Name="ClockBtn" ToolTip="Notifications and calendar" AutomationProperties.Name="Clock and notifications">
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="10,0,8,0">
            <StackPanel>
              <TextBlock x:Name="TimeT" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Center" Typography.NumeralAlignment="Tabular"/>
              <TextBlock x:Name="DateT" Foreground="#99FFFFFF" FontSize="10.5" HorizontalAlignment="Center"/>
            </StackPanel>
            <TextBlock Text="&#xEA8F;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Margin="10,0,0,0" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
      </StackPanel>
    </Border>
  </Viewbox>
  </Grid>
</Window>
"@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
foreach ($n in 'StartBtn', 'ViewBtn', 'AppsL', 'AppsR', 'HalfL', 'HalfR', 'TimeT', 'DateT', 'TrayBtn', 'LangBtn', 'LangT', 'QuickBtn', 'NetT', 'VolT', 'ClockBtn') { Set-Variable $n $win.FindName($n) }
foreach ($h in $HalfL, $HalfR) { Initialize-Bar $h 80 }
$brush = { param($hex) [Windows.Media.BrushConverter]::new().ConvertFromString($hex) }
$blue = & $brush '#0A84FF'; $white = [Windows.Media.Brushes]::White; $dim = & $brush '#80FFFFFF'; $line = & $brush '#2EFFFFFF'
$log = Join-Path $env:TEMP 'deskhub-dock.log'
$items = @{}; $script:pins = @(); $script:pinState = $null; $script:order = ''; $script:open = @{}
$shell = New-Object -ComObject WScript.Shell; $storeApps = (New-Object -ComObject Shell.Application).NameSpace('shell:AppsFolder')
$pinDir = "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"

# follows the screens: run at start and whenever one is added, removed, moved or set to another size
function Set-Place {
  $v = [IslandWin]::Screens() -join ';'; if (-not $v -or $v -eq $script:placed) { return }   # none for a moment while a screen is switched
  $script:placed = $v; $screens = @(Get-Screens); if (Test-Rescaled $screens) { $script:again = $true; $win.Close(); return }
  $script:join = Get-Join $screens; $m = $join.Main; Set-Split $win.Content ([bool]$join.Other)
  $k = [Windows.PresentationSource]::FromVisual($win).CompositionTarget.TransformToDevice.M11   # screen pixels per WPF unit
  $script:scale = $s = Get-AutoScale ($m.Width / $k) ($m.Height / $k); $win.Content.LayoutTransform = New-Object Windows.Media.ScaleTransform($s, $s)
  $win.Height = 84 * $s; $win.Width = 2 * $join.Half / $k; $win.Left = ($join.X - $join.Half) / $k; $win.Top = ($m.Y + $m.Height) / $k - $win.Height
  $script:px = [int]$m.Width, [int]$m.Height; $script:barTop = $m.Y + $m.Height - [int](64 * $k * $s); $script:iconY = $script:barTop + [int](31 * $k * $s)
  [DockMotion]::Icon('', $join.X, $iconY); Sync-Fit
}
# very many apps open: both halves shrink by the same amount, so they stay one bar
function Sync-Fit {
  $l = $HalfL.Child; $r = $HalfR.Child; if (-not $join -or -not $l.ActualWidth -or -not $r.ActualWidth) { return }
  $fit = ($win.Width / $scale - 40) / $(if ($join.Other) { 2 * [Math]::Max($l.ActualWidth, $r.ActualWidth) } else { $l.ActualWidth + $r.ActualWidth })
  $HalfL.MaxHeight = $HalfR.MaxHeight = if ($fit -lt 1) { $l.ActualHeight * $fit } else { [double]::PositiveInfinity }
}
foreach ($h in $HalfL, $HalfR) { $h.Child.Add_SizeChanged({ Sync-Fit }) }
function Sync-Taskbar {
  if ([Dock]::TaskbarVisible()) { [Dock]::HideTaskbar() }   # at start, and after Explorer restarts
  # Windows sometimes takes the strip back; at most every 5 s, so the two can't fight
  $now = Get-Date
  if (($now - $script:stripAt).TotalSeconds -gt 5 -and [Dock]::FreeTaskbarStrip($px[0], $px[1])) { $script:stripAt = $now }
}
# the tray's pop-up can only be opened from the taskbar's own arrow, so the taskbar comes back see-through just long enough to press it
function Show-Tray {
  Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
  $ae = [Windows.Automation.AutomationElement]
  $isArrow = New-Object Windows.Automation.AndCondition((New-Object Windows.Automation.PropertyCondition($ae::AutomationIdProperty, 'SystemTrayIcon')), (New-Object Windows.Automation.PropertyCondition($ae::ClassNameProperty, 'SystemTray.NormalButton')))
  $until = (Get-Date).AddSeconds(1.5)
  try {
    [Dock]::TaskbarOpacity(0); [Dock]::PeekTaskbar()
    do { $arrow = $ae::FromHandle([IntPtr][Dock]::TaskbarHandle()).FindFirst('Descendants', $isArrow) } until ($arrow -or (Get-Date) -gt $until)   # the arrow is the first tray button
    if ($arrow) {
      $arrow.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
      while ([DeskNative]::ClassName([DeskNative]::Foreground()) -ne 'TopLevelWindowForOverflowXamlIsland' -and (Get-Date) -lt $until) { [Threading.Thread]::Sleep(15) }
    }
  } finally { [Dock]::HideTaskbar(); [Dock]::TaskbarOpacity(255) }
}
# tells Windows' panels which button to open above
$panels = @{ quick = $QuickBtn; clock = $ClockBtn; tray = $TrayBtn }
if ((Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced).TaskbarAl -ne 0) { $panels.start = $StartBtn }   # set to open at the left, Start is not in the middle of its window
function Update-Panels { if ($win.IsLoaded) { foreach ($p in $panels.Keys) { $b = $panels[$p]; if ($b.ActualWidth) { [DockPanels]::Button($p, $b.PointToScreen((New-Object Windows.Point ($b.ActualWidth / 2), 0)).X) } } } }
function Update-Status {
  $now = Get-Date; $TimeT.Text = $now.ToString('t'); $DateT.Text = $now.ToString('ddd d MMM')
  $v = [DeskNative]::GetVolume(); $VolT.Text = Get-VolumeGlyph $v
  $l = Get-LanguageLabel ([DeskNative]::KeyboardLanguage()); if ($l) { $LangT.Text = $l }   # some windows don't say; keep the last one
  if ($now -gt $script:netAt) {
    $script:netAt = $now.AddSeconds(10)
    $up = @([Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.GetIPProperties().GatewayAddresses.Count } | ForEach-Object { "$($_.NetworkInterfaceType)" })
    $script:net = if ($up -contains 'Ethernet') { 0xE839, 'Ethernet' } elseif ($up -contains 'Wireless80211') { 0xE701, 'Wi-Fi' } elseif ($up.Count) { 0xE774, 'Connected' } else { 0xF384, 'No network' }
    $NetT.Text = [string][char]$net[0]
    $LangBtn.Visibility = if ([Windows.Forms.InputLanguage]::InstalledInputLanguages.Count -gt 1) { 'Visible' } else { 'Collapsed' }
  }
  $tip = "$($net[1]) · $(if ($v -gt 0) { "volume $v%" } elseif ($v -eq 0) { 'muted' } else { 'no speakers' }) · scroll to change"
  if ($QuickBtn.ToolTip -ne $tip) { $QuickBtn.ToolTip = $tip }
}
# pinned apps in taskbar order
function Update-Pins {
  $blob = (Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband -ErrorAction SilentlyContinue).Favorites
  $state = if ($blob) { [Convert]::ToBase64String($blob) } else { '' }
  if ($state -eq $script:pinState) { return }
  $script:pinState = $state
  $script:pins = @(foreach ($p in Get-PinOrder $blob @(Get-ChildItem "$pinDir\*.lnk" -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })) {
    if ($p -notlike '*.lnk') { $n = Get-StoreName $p; if ($n) { @{ App = "shell:AppsFolder\$p"; Name = $n } }; continue }
    $t = $shell.CreateShortcut("$pinDir\$p").TargetPath
    if (-not $t -and $p -eq 'File Explorer.lnk') { $t = "$env:windir\explorer.exe" }
    if ($t) { @{ App = $t; Name = $p -replace '\.lnk$'; Link = "$pinDir\$p" } }
  })
}
function Get-StoreName([string]$id) { $f = $storeApps.ParseName($id); if ($f) { $f.Name } }
function Get-AppIcon([string]$app) {
  $h = [Dock]::Icon($app, 64); if ($h -eq [IntPtr]::Zero) { return $null }
  try { $b = [Windows.Interop.Imaging]::CreateBitmapSourceFromHBitmap($h, [IntPtr]::Zero, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()); $b.Freeze(); $b }
  finally { [void][Dock]::DeleteObject($h) }
}
function Set-Zoom($it, [double]$to) { foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $it.Scale.BeginAnimation($p, (New-Anim $to 180)) } }
# the icon under the mouse grows most, the ones beside it a little
function Set-Hover($btn, [bool]$on) {
  $row = $btn.Parent; if (-not $row) { return }
  $i = $row.Children.IndexOf($btn)
  foreach ($n in -1, 0, 1) {
    if ($i + $n -lt 0 -or $i + $n -ge $row.Children.Count) { continue }
    $it = $row.Children[$i + $n].Tag; if ($it) { Set-Zoom $it $(if (-not $on) { 1 } elseif ($n) { 1.1 } else { 1.25 }) }
  }
}
function Start-Bounce($it) {
  $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames -Property @{ RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever }
  foreach ($k in @(-18, 260, 'EaseOut'), @(0, 520, 'EaseIn')) {   # up slowing down, down speeding up, like a ball
    $e = New-Object Windows.Media.Animation.QuadraticEase -Property @{ EasingMode = $k[2] }
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.EasingDoubleKeyFrame($k[0], [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($k[1])), $e)))
  }
  [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame(0, [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(620)))))   # a short rest on the dock
  [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, $fps)
  $it.Move.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $a); $it.BounceSince = Get-Date
}
function Stop-Bounce($it) { $it.BounceSince = $null; $it.Move.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-Anim 0 160)) }
# pops up from nothing; $wait staggers a row of them
function Start-Pop($it, [int]$wait, [bool]$widen) {
  if ($widen) {
    $it.Btn.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)); $to = $it.Btn.DesiredSize.Width
    if ($to -gt 0) { foreach ($prop in [Windows.FrameworkElement]::WidthProperty, [Windows.FrameworkElement]::MinWidthProperty) { $a = New-Anim $(if ($prop -eq [Windows.FrameworkElement]::WidthProperty) { $to } else { $it.Btn.MinWidth }) 320; $a.From = 0; $a.FillBehavior = 'Stop'; $it.Btn.BeginAnimation($prop, $a) } }   # the style's MinWidth too, or it can't start narrow; back to its own width afterwards
  }
  foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) {
    $a = New-Anim 1 300 $spring; $a.From = 0; $a.BeginTime = [TimeSpan]::FromMilliseconds($wait); $it.Scale.BeginAnimation($p, $a)
  }
}
function Start-App($it) {
  Start-Bounce $it
  try { Start-Process $(if ($it.Link) { $it.Link } else { $it.App }) } catch { Add-Content $log "$(Get-Date -f s) start $($it.App): $($_.Exception.Message)" }
}
# the app window in front; clicking the dock can put the dock itself in front, so that is skipped
function Get-Front { $f = [DeskNative]::Foreground(); if ($f -ne [long]$script:hwnd) { $script:front = $f }; $script:front }
function Invoke-App($it) {
  $hwnds = @($script:open[$it.App] | Where-Object { $_ } | ForEach-Object { $_.Hwnd })
  if (-not $hwnds.Count) { Start-App $it; return }
  $fg = Get-Front; $to = Get-DockTarget $hwnds $fg
  if ($to) { [DockMotion]::Show($to) } else { [Dock]::Minimize($fg) }
}
function Add-MenuItem($menu, [string]$text, [scriptblock]$do, $tag) {
  $mi = New-Object Windows.Controls.MenuItem -Property @{ Header = $text; Tag = $tag }
  $mi.Add_Click($do); [void]$menu.Items.Add($mi)
}
function Show-Menu($it) {
  $menu = New-Object Windows.Controls.ContextMenu -Property @{ PlacementTarget = $win; Placement = 'MousePoint' }
  if ($it) {
    $ws = @($script:open[$it.App] | Where-Object { $_ })
    if ($ws.Count -gt 1) { foreach ($w in $ws | Select-Object -First 10) { Add-MenuItem $menu $w.Title { [DockMotion]::Show($this.Tag) } $w.Hwnd } }
    Add-MenuItem $menu $(if ($ws.Count) { 'Open new window' } else { "Open $($it.Name)" }) { Start-App $this.Tag } $it
    if ($ws.Count) { Add-MenuItem $menu $(if ($ws.Count -gt 1) { "Close all $($ws.Count) windows" } else { 'Close window' }) { foreach ($h in $this.Tag) { [Dock]::Close($h) } } @($ws | ForEach-Object { $_.Hwnd }) }
  }
  Add-MenuItem $menu 'Close the dock' { $win.Close() } $null
  # the menu closes on an outside click only if the dock has focus, so it may take focus while the menu is open
  $menu.Add_Closed({ [IslandWin]::SetActivatable($script:hwnd, $false) })
  [IslandWin]::SetActivatable($script:hwnd, $true); [void]$win.Activate()
  $menu.IsOpen = $true
}
# long press on an app with several windows: the icon sinks while held, then its windows rise out of it as cards
$holdTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(380) }
$holdTimer.Add_Tick({
  $holdTimer.Stop(); $it = $script:holdIt; $script:holdIt = $null
  if (-not $it -or [Windows.Input.Mouse]::LeftButton -ne 'Pressed' -or -not $it.Btn.IsMouseOver) { return }
  $it.Btn.ReleaseMouseCapture()   # ends the press, so letting go doesn't also click
  Set-Zoom $it 1.25; Stop-Ring $it $true; [DeskSfx]::Play('pop'); Show-Picker $it @($script:open[$it.App] | Where-Object { $_ })
})
$pickArm = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(40) }
$pickArm.Add_Tick({ if ([Windows.Input.Mouse]::LeftButton -eq 'Pressed') { return }; $pickArm.Stop(); if ($script:picker) { $script:picker.StaysOpen = $false } })
$ringLen = [Math]::PI * (42 - 2.5) / 2.5   # the circle's length, in stroke widths (how WPF measures dashes)
function Start-Ring($it) {
  $it.Ring.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 1 120))
  $a = New-Object Windows.Media.Animation.DoubleAnimation($ringLen, 0, $holdTimer.Interval); [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, $fps); $it.Ring.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, $a)
  foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $it.Ring.RenderTransform.Children[1].BeginAnimation($p, $null) }
}
# let go early: it drains away; held long enough: it bursts outwards and fades
function Stop-Ring($it, [bool]$burst) {
  $it.Ring.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 $(if ($burst) { 320 } else { 160 })))
  if ($burst) { foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $a = New-Anim 1.45 320; $a.From = 1; $it.Ring.RenderTransform.Children[1].BeginAnimation($p, $a) } }
  else { $it.Ring.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, (New-Anim $ringLen 160)) }
}
function Close-Picker { if ($script:picker) { $script:picker.IsOpen = $false; $script:picker = $null } }
function Show-Picker($it, $ws) {
  Close-Picker
  $bc = [Windows.Media.BrushConverter]::new(); $script:pickHover = $bc.ConvertFromString('#2EFFFFFF'); $muted = $bc.ConvertFromString('#99FFFFFF'); $icon = Get-AppIcon $it.App
  $box = New-Object Windows.Controls.StackPanel
  $head = New-Object Windows.Controls.TextBlock -Property @{ Text = "$($it.Name) · $($ws.Count) windows"; Foreground = $muted; FontSize = 11; Margin = '10,4,10,6' }; [void]$box.Children.Add($head)
  $front = Get-Front
  foreach ($w in $ws | Select-Object -First 12) {
    $row = New-Object Windows.Controls.Border -Property @{ CornerRadius = 9; Padding = '10,8'; Background = [Windows.Media.Brushes]::Transparent; Cursor = 'Hand'; Tag = $w.Hwnd }
    [Windows.Automation.AutomationProperties]::SetName($row, $w.Title)
    $dp = New-Object Windows.Controls.DockPanel
    $x = New-Object Windows.Controls.Button -Property @{ Content = [string][char]0xE711; FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; FontSize = 10; Height = 22; MinWidth = 22; Width = 22; Margin = '10,0,0,0'; Opacity = 0; Tag = $w.Hwnd; ToolTip = 'Close this window'; VerticalAlignment = 'Center' }
    [Windows.Controls.DockPanel]::SetDock($x, 'Right'); [void]$dp.Children.Add($x)
    if ($icon) { $im = New-Object Windows.Controls.Image -Property @{ Source = $icon; Width = 18; Height = 18; Margin = '0,0,10,0'; VerticalAlignment = 'Center' }; [void]$dp.Children.Add($im) }
    $tb = New-Object Windows.Controls.TextBlock -Property @{ Text = $w.Title; Foreground = [Windows.Media.Brushes]::White; FontSize = 12.5; TextTrimming = 'CharacterEllipsis'; VerticalAlignment = 'Center' }
    if ($w.Hwnd -eq $front) { $tb.FontWeight = 'SemiBold' }   # the one in front
    [void]$dp.Children.Add($tb); $row.Child = $dp
    $row.Add_MouseEnter({ param($b) $b.Background = $script:pickHover; $b.Child.Children[0].Opacity = 1 })
    $row.Add_MouseLeave({ param($b) $b.Background = [Windows.Media.Brushes]::Transparent; $b.Child.Children[0].Opacity = 0 })
    $row.Add_MouseLeftButtonUp({ param($b) if (-not $b.Child.Children[0].IsMouseOver) { [DeskSfx]::Play('tick'); Close-Picker; [DockMotion]::Show($b.Tag) } })
    $x.Add_Click({ param($s) [DeskSfx]::Play('close'); [Dock]::Close($s.Tag); $r = $s.Parent.Parent   # the row folds away; unsaved work still asks first
      $a = New-Anim 0 220; $a.From = $r.ActualHeight; $r.BeginAnimation([Windows.FrameworkElement]::HeightProperty, $a); $r.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 160)) })
    [void]$box.Children.Add($row)
  }
  $panel = New-Object Windows.Controls.Border -Property @{ Background = $bc.ConvertFromString('#F21C1C1E'); BorderBrush = $bc.ConvertFromString('#38FFFFFF'); BorderThickness = 1; CornerRadius = 14; Padding = 5; MinWidth = 260; MaxWidth = 380; Child = $box }
  $panel.Effect = New-Object Windows.Media.Effects.DropShadowEffect -Property @{ BlurRadius = 24; ShadowDepth = 6; Opacity = 0.45; Direction = 270 }
  $panel.Measure([Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
  $pop = New-Object Windows.Controls.Primitives.Popup -Property @{ PlacementTarget = $it.Btn; Placement = 'Top'; AllowsTransparency = $true; StaysOpen = $true; Child = $panel
    HorizontalOffset = ($it.Btn.ActualWidth - $panel.DesiredSize.Width) / 2; VerticalOffset = -12 }
  # it grows out of the icon with a spring, and the cards follow from the bottom up
  $panel.RenderTransformOrigin = '0.5,1'; $st = New-Object Windows.Media.ScaleTransform(0.5, 0.5); $panel.RenderTransform = $st; $panel.Opacity = 0
  $panel.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 1 140))
  foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $st.BeginAnimation($p, (New-Anim 1 380 $spring)) }
  $rows = @($box.Children); $n = $rows.Count
  for ($i = 0; $i -lt $n; $i++) {
    $r = $rows[$i]; $r.Opacity = 0; $r.RenderTransform = New-Object Windows.Media.TranslateTransform(0, 14); $at = [TimeSpan]::FromMilliseconds(50 + 32 * ($n - 1 - $i))
    $a = New-Anim 1 220; $a.BeginTime = $at; $r.BeginAnimation([Windows.UIElement]::OpacityProperty, $a)
    $a = New-Anim 0 420 $spring; $a.BeginTime = $at; $r.RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $a)
  }
  # it closes on an outside click only if the dock has focus, so it may take focus while open (as the menu does)
  $pop.Add_Closed({ [IslandWin]::SetActivatable($script:hwnd, $false) })
  [IslandWin]::SetActivatable($script:hwnd, $true); [void]$win.Activate()
  $script:picker = $pop; $pop.IsOpen = $true; $pickArm.Start()   # outside clicks close it only once the long press is let go
}
function New-DockItem($it) {
  $g = New-Object Windows.Controls.Grid -Property @{ Width = 34; Height = 46 }
  $icon = Get-AppIcon $it.App
  if ($icon) {
    $pic = New-Object Windows.Controls.Image -Property @{ Source = $icon; Width = 32; Height = 32 }
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($pic, 'HighQuality')
  } else { $pic = New-Object Windows.Controls.TextBlock -Property @{ Text = [string][char]0xE737; FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; FontSize = 24; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center' } }
  $it.Dot = New-Object Windows.Controls.Border -Property @{ Height = 3; Width = 4; CornerRadius = 1.5; VerticalAlignment = 'Bottom'; HorizontalAlignment = 'Center'; Margin = '0,0,0,1' }
  [void]$g.Children.Add($pic); [void]$g.Children.Add($it.Dot)
  # how many windows, when more than one: a small badge at the corner
  $it.Count = New-Object Windows.Controls.TextBlock -Property @{ Foreground = [Windows.Media.Brushes]::White; FontSize = 9.5; FontWeight = 'Bold'; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center' }
  $it.Badge = New-Object Windows.Controls.Border -Property @{ Background = $blue; CornerRadius = 7; MinWidth = 14; Height = 14; Padding = '3,0'; HorizontalAlignment = 'Right'; VerticalAlignment = 'Top'; Margin = '0,1,-7,0'; Child = $it.Count; Visibility = 'Collapsed' }
  $it.Badge.BorderBrush = [Windows.Media.Brushes]::Black; $it.Badge.BorderThickness = 1.5; $it.Badge.RenderTransformOrigin = '0.5,0.5'; $it.Badge.RenderTransform = New-Object Windows.Media.ScaleTransform(1, 1)
  # fills round the icon while it is held
  $it.Ring = New-Object Windows.Shapes.Ellipse -Property @{ Width = 42; Height = 42; Stroke = $blue; StrokeThickness = 2.5; StrokeDashCap = 'Round'; Opacity = 0; IsHitTestVisible = $false; HorizontalAlignment = 'Center'; VerticalAlignment = 'Center'; Margin = '-6,0,-6,0' }
  $it.Ring.StrokeDashArray = New-Object Windows.Media.DoubleCollection (,[double[]]@($ringLen, $ringLen)); $it.Ring.StrokeDashOffset = $ringLen
  $it.Ring.RenderTransformOrigin = '0.5,0.5'; $tg = New-Object Windows.Media.TransformGroup; $tg.Children.Add((New-Object Windows.Media.RotateTransform(-90))); $tg.Children.Add((New-Object Windows.Media.ScaleTransform(1, 1))); $it.Ring.RenderTransform = $tg
  [void]$g.Children.Add($it.Ring); [void]$g.Children.Add($it.Badge)
  $it.Scale = New-Object Windows.Media.ScaleTransform(0, 0); $it.Move = New-Object Windows.Media.TranslateTransform(0, 0)   # Start-Pop brings it in
  $t = New-Object Windows.Media.TransformGroup; $t.Children.Add($it.Scale); $t.Children.Add($it.Move); $g.RenderTransform = $t; $g.RenderTransformOrigin = '0.5,1'
  $it.Btn = New-Object Windows.Controls.Button -Property @{ Content = $g; Tag = $it }
  [Windows.Automation.AutomationProperties]::SetName($it.Btn, $it.Name)
  $it.Btn.Add_Click({ Invoke-App $this.Tag })
  $it.Btn.Add_PreviewMouseLeftButtonDown({ param($x) $holdTimer.Stop()
    if (@($script:open[$x.Tag.App] | Where-Object { $_ }).Count -lt 2) { return }   # one window or none: a press is just a click
    $script:holdIt = $x.Tag; $holdTimer.Start(); Set-Zoom $x.Tag 1.02; Start-Ring $x.Tag })   # sinks while held, and the ring fills
  $it.Btn.Add_PreviewMouseLeftButtonUp({ param($x) if ($script:holdIt) { $holdTimer.Stop(); $script:holdIt = $null; Set-Zoom $x.Tag 1.25; Stop-Ring $x.Tag $false } })
  $it.Btn.Add_MouseEnter({ param($x) Set-Hover $x $true }); $it.Btn.Add_MouseLeave({ param($x) Set-Hover $x $false })
  $it.Btn.Add_MouseUp({ param($x, $e) if ($e.ChangedButton -eq 'Middle') { Start-App $x.Tag } elseif ($e.ChangedButton -eq 'Right') { Show-Menu $x.Tag; $e.Handled = $true } })
  return $it
}
function Update-Dock {
  if ($script:tick % 3 -eq 0) { Update-Status }
  if ($script:tick++ % 30 -eq 0) { Update-Pins }
  $script:open = @{}; $running = New-Object Collections.ArrayList
  foreach ($w in [Dock]::Windows()) {
    if (-not $script:open.ContainsKey($w.App)) { $script:open[$w.App] = New-Object Collections.ArrayList; [void]$running.Add($w) }
    [void]$script:open[$w.App].Add($w)
  }
  $pinned = @($script:pins | ForEach-Object { $_.App })
  # open apps keep their place: ones already shown stay in order, new ones go last
  $shown = @($script:extra | Where-Object { $_ -and $script:open.ContainsKey($_) -and $pinned -notcontains $_ })
  $script:extra = $shown + @($running | Where-Object { $pinned -notcontains $_.App -and $shown -notcontains $_.App } | ForEach-Object { $_.App })
  $order = ($pinned -join '|') + '||' + ($script:extra -join '|')
  if ($order -ne $script:order) {
    $gone = @(@($AppsL.Children; $AppsR.Children) | ForEach-Object { $_.Tag } | Where-Object { $_ -and -not $_.Leaving -and ($pinned + $script:extra) -notcontains $_.App })
    if ($gone.Count) {
      foreach ($it in $gone) {
        $it.Leaving = $true; $a = New-Anim 0 280; $a.From = $it.Btn.ActualWidth; $it.Btn.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $a); $it.Btn.BeginAnimation([Windows.FrameworkElement]::MinWidthProperty, (New-Anim 0 280))
        foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $it.Scale.BeginAnimation($p, (New-Anim 0 220)) }
      }
      return   # New-Anim holds the next look until they have gone
    }
    $firstTime = -not $script:order; $script:order = $order
    $wasOn = @($AppsL.Children; $AppsR.Children) | ForEach-Object { $_.Tag.App }
    foreach ($p in $script:pins) { if (-not $items[$p.App]) { $items[$p.App] = New-DockItem $p } else { $items[$p.App].Link = $p.Link } }
    foreach ($a in $script:extra) {
      if ($items[$a]) { continue }
      $name = if ($a -like 'shell:*') { Get-StoreName ($a -replace '^shell:AppsFolder\\') } else { try { (Get-Item $a -ErrorAction Stop).VersionInfo.FileDescription } catch { $null } }
      if (-not $name) { $name = [IO.Path]::GetFileNameWithoutExtension($a) }
      $items[$a] = New-DockItem @{ App = $a; Name = $name }
    }
    $AppsL.Children.Clear(); $AppsR.Children.Clear()
    # pins are split so both halves are about as wide: Start and the windows button on the left weigh two icons, the status icons and clock on the right five
    # open apps that aren't pinned go right, so the pins never move across
    $cut = [int][Math]::Min($pinned.Count, [Math]::Ceiling(($pinned.Count + 3) / 2))
    foreach ($a in $pinned | Select-Object -First $cut) { [void]$AppsL.Children.Add($items[$a].Btn) }
    foreach ($a in $pinned | Select-Object -Skip $cut) { [void]$AppsR.Children.Add($items[$a].Btn) }
    if ($pinned.Count -and $script:extra.Count) { [void]$AppsR.Children.Add((New-Object Windows.Controls.Border -Property @{ Width = 1; Height = 26; Background = $line; Margin = '6,0,6,0' })) }
    foreach ($a in $script:extra) { [void]$AppsR.Children.Add($items[$a].Btn) }
    foreach ($b in @($AppsL.Children; $AppsR.Children)) { if ($b.Tag -and $b.Tag.Leaving) { $b.Tag.Leaving = $false; $b.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $null); $b.BeginAnimation([Windows.FrameworkElement]::MinWidthProperty, $null) } }   # an app that quit and came back
    # new icons pop in, one after another from the bezel outwards; an app that closed and came back counts as new
    foreach ($row in $AppsL, $AppsR) {
      $n = 0; $its = @($row.Children | ForEach-Object { $_.Tag } | Where-Object { $_ }); if ($row -eq $AppsL) { [array]::Reverse($its) }
      foreach ($it in $its) { if ($wasOn -notcontains $it.App) { Start-Pop $it (120 * [int]$firstTime + 35 * $n++) (-not $firstTime) } }
    }  }
  $fg = Get-Front
  # tells the window animations where each icon is; a new app's icon will go at the end of the right half
  if ($win.IsLoaded) { [DockMotion]::Icon('', $AppsR.PointToScreen((New-Object Windows.Point ($AppsR.ActualWidth + 23), 0)).X, $iconY) }
  foreach ($a in $pinned + $script:extra) {
    $it = $items[$a]; $ws = $script:open[$a]
    if ($win.IsLoaded -and $it.Btn.ActualWidth) { [DockMotion]::Icon($a, $it.Btn.PointToScreen((New-Object Windows.Point ($it.Btn.ActualWidth / 2), 0)).X, $iconY) }
    if ($it.BounceSince) { $ms = ((Get-Date) - $it.BounceSince).TotalMilliseconds; if (($ws -and $ms -gt 600) -or $ms -gt 8000) { Stop-Bounce $it } }
    $active = $ws -and @($ws | Where-Object { $_.Hwnd -eq $fg }).Count
    $it.Dot.Background = if ($active) { $white } elseif ($ws) { $dim } else { $null }
    $len = if ($active) { 16 } elseif ($ws -and $ws.Count -gt 1) { 9 } else { 4 }   # longer: in front, or several windows
    if ($it.Len -ne $len) { $it.Len = $len; $it.Dot.BeginAnimation([Windows.FrameworkElement]::WidthProperty, (New-Anim $len 240)) }
    $n = if ($ws) { $ws.Count } else { 0 }
    if ($it.Shown -ne $n) {   # pops in, or bumps when the number changes
      $was = [int]$it.Shown; $it.Shown = $n; $it.Count.Text = if ($n -gt 9) { '9+' } else { "$n" }; $it.Badge.Visibility = if ($n -gt 1) { 'Visible' } else { 'Collapsed' }
      if ($n -gt 1) { foreach ($p in [Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty) { $a = New-Anim 1 380 $spring; $a.From = $(if ($was -gt 1) { 1.35 } else { 0 }); $it.Badge.RenderTransform.BeginAnimation($p, $a) } }
    }
    $tip = if (-not $ws) { $it.Name } elseif ($ws.Count -eq 1) { $ws[0].Title } else { "$($it.Name) · $($ws.Count) windows" }
    if ($it.Btn.ToolTip -ne $tip) { $it.Btn.ToolTip = $tip }
  }
}

$StartBtn.Add_Click({ [DeskNative]::MediaKey(0x5B) })   # the Windows key
$ViewBtn.Add_Click({ [DeskNative]::WinKey(0x09) })    # Win+Tab
$TrayBtn.Add_Click({ Show-Tray })
$LangBtn.Add_Click({ [DeskNative]::WinKey(0x20) })    # Win+Space
$QuickBtn.Add_Click({ [DeskNative]::WinKey(0x41) })   # Win+A
$ClockBtn.Add_Click({ [DeskNative]::WinKey(0x4E) })   # Win+N
$QuickBtn.Add_MouseWheel({ param($x, $e) [DeskNative]::SetVolume([DeskNative]::GetVolume() + $(if ($e.Delta -gt 0) { 4 } else { -4 })); Update-Status; $e.Handled = $true })
$win.Add_MouseRightButtonUp({ Show-Menu $null })
# drawn straight to the screen by the graphics card, like the island (a see-through "layered" window copies every frame back through the CPU);
# the window is cut to the two halves, so clicks beside and between them reach what is behind
$win.Add_SourceInitialized({ $script:hwnd = (New-Object Windows.Interop.WindowInteropHelper $win).Handle; [IslandWin]::MakeToolWindow($script:hwnd)
  [Windows.Interop.HwndSource]::FromHwnd($script:hwnd).CompositionTarget.BackgroundColor = [Windows.Media.Colors]::Transparent; [IslandWin]::Glass($script:hwnd); Sync-DockShape })
$script:dockShape = ''
function Sync-DockShape {
  if ($script:hwnd -eq [IntPtr]::Zero) { return }
  $src = [Windows.PresentationSource]::FromVisual($win); if (-not $src) { return }
  $k = $src.CompositionTarget.TransformToDevice.M11; $tall = [int]($win.ActualHeight * $k)
  $m = $win.PointFromScreen((New-Object Windows.Point ([Windows.Forms.Cursor]::Position.X), ([Windows.Forms.Cursor]::Position.Y)))
  # room above for an icon's zoom and bounce only while the mouse is on the dock, an icon bounces or something is still moving; otherwise clicks just above reach the window behind
  $room = ((Get-Date) -lt $script:animUntil) -or @($items.Values | Where-Object { $_.BounceSince }).Count
  $r = foreach ($h in $HalfL, $HalfR) {
    if (($h.Tag -or $h.Opacity -gt 0.01) -and $h.ActualWidth) {   # on show, or still sliding
      $o = $h.TranslatePoint((New-Object Windows.Point 0, 0), $win)
      $over = $m.X -ge $o.X -and $m.X -le $o.X + $h.ActualWidth -and $m.Y -ge $o.Y
      $top = if ($room -or $over) { 0 } else { [Math]::Max(0, [int](($o.Y - 2) * $k)) }
      [int](($o.X - 10) * $k), $top, [int](($o.X + $h.ActualWidth + 10) * $k), $tall
    } else { 0, 0, 0, 0 }
  }
  if ("$r" -eq $script:dockShape) { return }
  $script:dockShape = "$r"; [IslandWin]::Shape2($script:hwnd, $r[0], $r[1], $r[2], $r[3], $r[4], $r[5], $r[6], $r[7])
}
$win.Add_Loaded({ Set-Place; $timer.Start() })
$timer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(40) }
$timer.Add_Tick({
  try {
    Set-Place; Sync-DockShape
    # over a maximised window the dock waits at the bottom edge; each half steps aside for a game or video on its own screen
    $y = [Windows.Forms.Cursor]::Position.Y; $bottom = $join.Main.Y + $join.Main.Height; $any = $false
    $beat = $script:beat++; if ($beat % 9 -eq 0) { $script:due = $true; if ((Get-Date) -gt $script:animUntil) { Step-Trim } }
    if ($beat % 3 -and $y -lt $bottom - 2) { return }   # the mouse is checked at every beat, the windows at every third
    foreach ($half in @($HalfL, -100), @($HalfR, 100)) {
      $cover = [IslandWin]::Cover($join.X + $half[1], $bottom - 30)
      $on = Test-BarShown $cover $half[0].Tag ($y -ge $bottom - 2) ($y -ge $barTop); if ($on) { $any = $true }
      Set-BarShown $half[0] $on 80
    }
    Sync-Taskbar
    if ($any -and $script:due -and (Get-Date) -gt $script:animUntil) { $script:due = $false; Update-Dock; Update-Panels }   # never in the middle of an animation
  } catch { Add-Content $log "$(Get-Date -f s) $($_.Exception.Message) @ $($_.InvocationInfo.ScriptLineNumber)" }
})
$script:stripAt = $script:netAt = [datetime]::MinValue
$win.Dispatcher.Add_UnhandledException({ param($x, $e) Add-Content $log "$(Get-Date -f s) handler: $($e.Exception.Message)"; $e.Handled = $true })
$script:hwnd = [IntPtr]::Zero
Update-Dock
[DockMotion]::Start([Delegate]::CreateDelegate([Func[long, bool]], [DeskNative].GetMethod('Focus')))
try { [void]$win.ShowDialog() } finally { $timer.Stop(); [DockMotion]::Reset($false); [Dock]::RestoreTaskbar() }
if ($script:again) { Restart-Self $PSCommandPath }