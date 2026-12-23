# Sets DeskHub up in the folder this file is in, or with -Remove puts everything back and deletes it. Run by DeskHub-Setup.exe and by Windows' "Installed apps".
param([switch]$Remove)
$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot; $saved = Join-Path $dir 'backup.json'
$links = @((Join-Path ([Environment]::GetFolderPath('Startup')) 'DeskHub.lnk'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub.lnk'), (Join-Path ([Environment]::GetFolderPath('Programs')) 'DeskHub settings.lnk'))
$appKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\DeskHub'
Add-Type @"
using System; using System.Runtime.InteropServices;
public class Setup {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfo(uint a, uint n, string s, uint f);
  [DllImport("user32.dll")] static extern bool SetSysColors(int n, int[] i, int[] c);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint f, uint ms, out IntPtr r);
  public static void Wallpaper(string file) { SystemParametersInfo(0x14, 0, file, 3); }
  public static void Colour(int r, int g, int b) { SetSysColors(1, new int[] { 1 }, new int[] { r | g << 8 | b << 16 }); }
  public static void Saver(uint on, uint seconds) { SystemParametersInfo(0x0F, seconds, null, 2); SystemParametersInfo(0x11, on, null, 2); }
  public static void Taskbar() { IntPtr r; SendMessageTimeout(new IntPtr(0xFFFF), 0x1A, IntPtr.Zero, "TraySettings", 2, 2000, out r); }
}
"@
# every Windows setting that is changed: name, where, kind, DeskHub's value
$desk = 'HKCU:\Control Panel\Desktop'; $explorer = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'
$settings = @(
  @('Background', 'HKCU:\Control Panel\Colors', 'String', '255 255 255'),
  @('BackgroundType', "$explorer\Wallpapers", 'DWord', 1),
  @('SCRNSAVE.EXE', $desk, 'String', (New-Object -ComObject Scripting.FileSystemObject).GetFile("$dir\bin\DeskHub.scr").ShortPath),   # Windows wants no spaces here
  @('ScreenSaveActive', $desk, 'String', '1'),
  @('ScreenSaveTimeOut', $desk, 'String', '300'),
  @('MMTaskbarEnabled', "$explorer\Advanced", 'DWord', 0))   # the dock replaces the taskbar, so no second one on other screens
function Set-Setting($s, $value) {
  if ($null -eq $value) { Remove-ItemProperty $s[1] -Name $s[0] -ErrorAction SilentlyContinue; return }
  if (-not (Test-Path $s[1])) { $null = New-Item $s[1] -Force }
  Set-ItemProperty $s[1] -Name $s[0] -Value $value -Type $s[2]
}
# Claude Code's permission prompts, questions and plans on the island: DeskHub's hook in Claude's settings, everything else in the file kept.
# Only when Claude Code is installed, and the file is left alone if it can't be read.
function Set-ClaudeHook([string]$file, [string]$hook, [bool]$on) {
  if (-not (Test-Path (Split-Path $file))) { return }
  $j = if (Test-Path $file) { try { Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return } } else { New-Object PSObject }
  if (-not $j) { $j = New-Object PSObject }
  if (-not $j.hooks) { if (-not $on) { return }; $j | Add-Member hooks (New-Object PSObject) -Force }
  $keep = @($j.hooks.PermissionRequest | Where-Object { $_ -and -not @($_.hooks | Where-Object { "$($_.command)" -like '*perm-hook.ps1*' }).Count })   # an older DeskHub entry goes too
  if ($on) { $keep += [pscustomobject]@{ hooks = @([pscustomobject]@{ type = 'command'; command = "powershell -NoProfile -ExecutionPolicy Bypass -File `"$hook`""; timeout = 60 }) } }
  if ($keep.Count) { $j.hooks | Add-Member PermissionRequest $keep -Force } else { $j.hooks.PSObject.Properties.Remove('PermissionRequest') }
  if ((Test-Path $file) -and -not (Test-Path "$file.before-deskhub")) { Copy-Item $file "$file.before-deskhub" }
  [IO.File]::WriteAllText($file, ($j | ConvertTo-Json -Depth 32), (New-Object Text.UTF8Encoding $false))
}
$claudeSettings = Join-Path $HOME '.claude\settings.json'
function Update-Windows([string]$wallpaper, [string]$colour, $on, $seconds) {
  [Setup]::Wallpaper($wallpaper); if ($colour -match '^(\d+) (\d+) (\d+)$') { [Setup]::Colour($Matches[1], $Matches[2], $Matches[3]) }
  [Setup]::Saver([uint32]$on, [uint32]$seconds); [Setup]::Taskbar()
}

if ($Remove) {
  & "$dir\stop.ps1"
  if (Test-Path $saved) {
    $old = Get-Content $saved -Raw -Encoding UTF8 | ConvertFrom-Json
    Update-Windows "$($old.WallPaper)" "$($old.Background)" $(if ($null -ne $old.ScreenSaveActive) { $old.ScreenSaveActive } else { 1 }) $(if ($null -ne $old.ScreenSaveTimeOut) { $old.ScreenSaveTimeOut } else { 0 })
    foreach ($s in $settings) { Set-Setting $s $old.($s[0]) }   # last, so values that weren't there before are gone again
    [Setup]::Taskbar()
  }
  $links | Where-Object { Test-Path $_ } | Remove-Item -Force
  try { Set-ClaudeHook $claudeSettings "$dir\perm-hook.ps1" $false } catch {}
  if (Test-Path $appKey) { Remove-Item $appKey -Recurse }
  Get-ChildItem (Join-Path $env:LOCALAPPDATA 'DeskHub') -Directory -Filter 'edge-saver-*' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue   # screenshots on the shelf are left alone
  'look.json', 'parts.json', 'day.json', 'reminders.json', 'mail.json' | ForEach-Object { Remove-Item (Join-Path $env:LOCALAPPDATA "DeskHub\$_") -Force -ErrorAction SilentlyContinue }
  Set-Location $HOME
  foreach ($i in 1..20) { try { Remove-Item -LiteralPath $dir -Recurse -Force; break } catch { Start-Sleep -Milliseconds 250 } }   # a stopped program can hold its files a moment longer
  exit 0
}

if (-not (Test-Path "$dir\config.json")) { Copy-Item "$dir\config.default.json" "$dir\config.json" }
# first time only: an update keeps the settings saved then, and whatever was chosen since
if (-not (Test-Path $saved)) {
  $old = [ordered]@{ WallPaper = (Get-ItemProperty $desk).WallPaper }
  foreach ($s in $settings) { $old[$s[0]] = (Get-ItemProperty $s[1] -ErrorAction SilentlyContinue).($s[0]) }
  [IO.File]::WriteAllText($saved, ($old | ConvertTo-Json))
  foreach ($s in $settings) { Set-Setting $s $s[3] }
  Update-Windows '' '255 255 255' 1 300
}
$ps = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"; $run = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File'
$sh = New-Object -ComObject WScript.Shell
foreach ($l in $links) {
  $k = $sh.CreateShortcut($l); $k.TargetPath = $ps; $k.Arguments = "$run `"$dir\start.ps1`""; $k.WindowStyle = 7; $k.IconLocation = "$env:windir\System32\imageres.dll,-109"
  if ($l -eq $links[1]) { $k.Arguments = "$run `"$dir\app.ps1`"" }   # the Start menu opens the app with the on/off switches
  if ($l -like '*settings.lnk') { $k.TargetPath = "$env:windir\notepad.exe"; $k.Arguments = "`"$dir\config.json`"" }
  $k.Save()
}
try { Set-ClaudeHook $claudeSettings "$dir\perm-hook.ps1" $true } catch {}   # never stops the install
if (-not (Test-Path $appKey)) { $null = New-Item $appKey -Force }
foreach ($v in @('DisplayName', 'DeskHub'), @('DisplayVersion', '1.1'), @('Publisher', 'DeskHub'), @('InstallLocation', $dir), @('UninstallString', "`"$ps`" $run `"$dir\setup.ps1`" -Remove")) { Set-ItemProperty $appKey -Name $v[0] -Value $v[1] }
foreach ($v in 'NoModify', 'NoRepair') { Set-ItemProperty $appKey -Name $v -Value 1 -Type DWord }
& "$dir\start.ps1"