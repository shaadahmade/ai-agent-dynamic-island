# DeskHub app: turn the island, dock and screen saver on or off any time, or show the screen saver now. Opened from the Start menu.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class AppWin {
  [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfo(uint a, uint n, string s, uint f);
  public static void Dark(IntPtr h) { int on = 1; DwmSetWindowAttribute(h, 20, ref on, 4); }
  public static void Saver(bool on) { SystemParametersInfo(0x11, on ? 1u : 0u, null, 3); }   // 3: save it and tell Windows
}
"@
$dir = $PSScriptRoot
$partsFile = Join-Path $env:LOCALAPPDATA 'DeskHub\parts.json'   # read by desk.ps1
$deskKey = 'HKCU:\Control Panel\Desktop'

function Get-Parts { $p = @{ island = $true; dock = $true }; try { $j = Get-Content $partsFile -Raw | ConvertFrom-Json; foreach ($k in 'island', 'dock') { if ($j.$k -eq $false) { $p[$k] = $false } } } catch {}; $p }
function Get-Desk { @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object CommandLine -like "*$dir\desk.ps1*") }
function Start-Hub { Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$dir\start.ps1`"" }

# island and dock share one program, so switching either restarts it with the parts that are on
function Set-Part([string]$name, [bool]$on) {
  $p = Get-Parts; $p[$name] = $on
  $null = New-Item (Split-Path $partsFile) -ItemType Directory -Force
  [IO.File]::WriteAllText($partsFile, ($p | ConvertTo-Json))
  $desk = Get-Desk
  $desk | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  if ($desk) {   # a stopped dock can't bring the taskbar and window animations back itself
    Start-Process powershell -WindowStyle Hidden -Wait -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "Add-Type -Path '$dir\dock.cs'; [DockMotion]::Reset(`$false); [Dock]::RestoreTaskbar()"
  }
  Start-Hub   # starts nothing for a part that's off
  if ($p.island -or $p.dock) { foreach ($i in 1..25) { if (Get-Desk) { break }; Start-Sleep -Milliseconds 200 } }   # so the status shows it running
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="DeskHub" Width="380" SizeToContent="Height" ResizeMode="CanMinimize" WindowStartupLocation="CenterScreen" Background="#1C1C1E" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="CheckBox">
          <Border x:Name="Track" Width="42" Height="26" CornerRadius="13" Background="#3A3A3C">
            <Ellipse x:Name="Knob" Width="22" Height="22" Fill="White" HorizontalAlignment="Left" Margin="2,0,0,0"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsChecked" Value="True"><Setter TargetName="Track" Property="Background" Value="#34C759"/><Setter TargetName="Knob" Property="Margin" Value="18,0,0,0"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Track" Property="Opacity" Value=".4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="White"/><Setter Property="FontSize" Value="13"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="B" Background="#2C2C2E" CornerRadius="8" Padding="12,7"><ContentPresenter HorizontalAlignment="Center"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#3A3A3C"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="20,18,20,20">
    <TextBlock Text="DeskHub" Foreground="White" FontSize="22" FontWeight="SemiBold"/>
    <TextBlock x:Name="Status" Foreground="#8E8E93" FontSize="12" Margin="0,2,0,14"/>
    <Border Background="#2C2C2E" CornerRadius="10" Padding="14,4">
      <StackPanel>
        <DockPanel Margin="0,8"><CheckBox x:Name="IslandSw" DockPanel.Dock="Right" AutomationProperties.Name="Island"/>
          <StackPanel><TextBlock Text="Island" Foreground="White" FontSize="14"/><TextBlock Text="Pills at the top of the screen" Foreground="#8E8E93" FontSize="11.5"/></StackPanel></DockPanel>
        <Border Height="1" Background="#3A3A3C"/>
        <DockPanel Margin="0,8"><CheckBox x:Name="DockSw" DockPanel.Dock="Right" AutomationProperties.Name="Dock"/>
          <StackPanel><TextBlock Text="Dock" Foreground="White" FontSize="14"/><TextBlock Text="Off brings the Windows taskbar back" Foreground="#8E8E93" FontSize="11.5"/></StackPanel></DockPanel>
        <Border Height="1" Background="#3A3A3C"/>
        <DockPanel Margin="0,8"><CheckBox x:Name="SaverSw" DockPanel.Dock="Right" AutomationProperties.Name="Screen saver"/>
          <StackPanel><TextBlock Text="Screen saver" Foreground="White" FontSize="14"/><TextBlock x:Name="SaverT" Foreground="#8E8E93" FontSize="11.5"/></StackPanel></DockPanel>
      </StackPanel>
    </Border>
    <UniformGrid Columns="2" Margin="0,14,0,0">
      <Button x:Name="ShowBtn" Content="Show screen saver now" Margin="0,0,5,0"/>
      <Button x:Name="RestartBtn" Content="Restart DeskHub" Margin="5,0,0,0"/>
    </UniformGrid>
  </StackPanel>
</Window>
"@
$win = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
foreach ($n in 'Status', 'IslandSw', 'DockSw', 'SaverSw', 'SaverT', 'ShowBtn', 'RestartBtn') { Set-Variable $n $win.FindName($n) }
$win.Add_SourceInitialized({ [AppWin]::Dark((New-Object Windows.Interop.WindowInteropHelper $win).Handle) })

$script:loading = $false
function Update-View {
  $script:loading = $true
  $p = Get-Parts; $IslandSw.IsChecked = $p.island; $DockSw.IsChecked = $p.dock
  $d = Get-ItemProperty $deskKey
  $SaverSw.IsChecked = $d.ScreenSaveActive -eq '1' -and "$($d.'SCRNSAVE.EXE')" -match 'DeskHub\.scr$'
  $SaverT.Text = "Dashboard after $([int]([int]$d.ScreenSaveTimeOut / 60)) min idle"
  $Status.Text = if (Get-Desk) { 'Running' } elseif ($p.island -or $p.dock) { 'Not running' } else { 'Island and dock are off' }
  $script:loading = $false
}
function Invoke-Busy([scriptblock]$job) {
  $Status.Text = 'Applying…'; $win.IsEnabled = $false
  $win.Dispatcher.Invoke([Action] {}, 'Render')   # show "Applying…" before the work blocks the window
  try { & $job } finally { $win.IsEnabled = $true; Update-View }
}
# Checked/Unchecked, not Click: they also fire when a screen reader or keyboard flips the switch
foreach ($e in 'Add_Checked', 'Add_Unchecked') {
  $IslandSw.$e({ if (-not $script:loading) { Invoke-Busy { Set-Part 'island' ([bool]$IslandSw.IsChecked) } } })
  $DockSw.$e({ if (-not $script:loading) { Invoke-Busy { Set-Part 'dock' ([bool]$DockSw.IsChecked) } } })
  $SaverSw.$e({
  if ($script:loading) { return }
  if ($SaverSw.IsChecked) { Set-ItemProperty $deskKey -Name 'SCRNSAVE.EXE' -Value (New-Object -ComObject Scripting.FileSystemObject).GetFile("$dir\bin\DeskHub.scr").ShortPath }   # Windows wants no spaces here
  [AppWin]::Saver([bool]$SaverSw.IsChecked); Update-View
})
}
$ShowBtn.Add_Click({ Start-Hub; Start-Process "$dir\bin\DeskHub.scr" '/s' })   # the dashboard needs the data service, which start.ps1 makes sure of
$RestartBtn.Add_Click({ Invoke-Busy { $p = Get-Parts; Set-Part 'island' $p.island } })
$win.Add_Activated({ Update-View })
Update-View
[void]$win.ShowDialog()
