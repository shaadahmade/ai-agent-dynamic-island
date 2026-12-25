# Builds DeskHub-Setup.exe, the one file to give to other people. Only the files listed here go in: never config.json, which holds your private calendar link.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot; $csc = "$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"; $stage = Join-Path $env:TEMP "deskhub-build-$PID"
. "$root\lib.ps1"; foreach ($n in 'native', 'dock', 'vibe') { Import-Native $n }   # brings the dlls up to date
& $csc /nologo /target:winexe /r:System.Windows.Forms.dll /r:System.Drawing.dll "/out:$root\bin\DeskHub.scr" "$root\saver.cs"; if ($LASTEXITCODE) { throw 'screen saver' }
try {
  foreach ($f in 'desk.ps1', 'app.ps1', 'island.ps1', 'island-more.ps1', 'dock.ps1', 'server.ps1', 'lib.ps1', 'start.ps1', 'stop.ps1', 'perm-hook.ps1', 'github-setup.ps1', 'orchestrate.ps1', 'orchestrator.md', 'assets\claude.png', 'assets\codex.png', 'assets\antigravity.png', 'native.cs', 'dock.cs', 'vibe.cs', 'bin\native.dll', 'bin\vibe.dll', 'bin\dock.dll', 'bin\media.dll', 'bin\DeskHub.scr', 'www\dashboard.html', 'package\setup.ps1') {
    $to = Join-Path "$stage\files" ($f -replace '^package\\'); $null = New-Item -ItemType Directory -Force (Split-Path $to); Copy-Item "$root\$f" $to
  }
  [IO.File]::WriteAllText("$stage\files\config.default.json", "{`r`n  `"city`": `"`",`r`n  `"lat`": null,`r`n  `"lon`": null,`r`n  `"icsUrl`": `"`",`r`n  `"ntfyTopic`": `"`",`r`n  `"phoneApps`": []`r`n}`r`n")
  Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::CreateFromDirectory("$stage\files", "$stage\payload.zip")
  & $csc /nologo /target:winexe /codepage:65001 /r:System.Windows.Forms.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Core.dll "/resource:$stage\payload.zip,payload.zip" "/out:$PSScriptRoot\DeskHub-Setup.exe" "$PSScriptRoot\setup.cs"; if ($LASTEXITCODE) { throw 'setup' }
} finally { if (Test-Path $stage) { Remove-Item $stage -Recurse -Force } }
Get-Item "$PSScriptRoot\DeskHub-Setup.exe"