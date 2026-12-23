# Installing DeskHub (instructions for AI agents)

Follow these steps when a user asks you to install DeskHub on their Windows PC. Features are described in README.md.

## 0. Before you start

- DeskHub only runs on **Windows 10 or 11, 64-bit**. Stop and tell the user if the machine is anything else.
- Setup changes Windows settings. **Ask the user to confirm before installing**, and tell them it will:
  - hide the Windows taskbar while the dock runs (DeskHub's dock replaces it),
  - set a plain white wallpaper and make DeskHub the screen saver after 5 minutes,
  - add a PermissionRequest hook to `~/.claude/settings.json` if Claude Code is installed (it backs the file up first to `settings.json.before-deskhub`),
  - start DeskHub when they sign in.

  Uninstalling puts all of this back.
- No administrator rights are needed. Don't run anything elevated.

## 1. Download the installer

```powershell
$exe = Join-Path $env:TEMP 'DeskHub-Setup.exe'
Invoke-WebRequest 'https://github.com/shaadahmade/ai-agent-dynamic-island/releases/latest/download/DeskHub-Setup.exe' -OutFile $exe
```

Or, if GitHub CLI is signed in: `gh release download --repo shaadahmade/ai-agent-dynamic-island --pattern DeskHub-Setup.exe --dir $env:TEMP`.

## 2. Install silently

```powershell
$p = Start-Process $exe -ArgumentList '/quiet' -Wait -PassThru
$p.ExitCode   # 0 = installed
```

`/quiet` shows no dialogs and skips the optional GitHub setup. It installs to `%LOCALAPPDATA%\Programs\DeskHub`. Running it again updates an existing install and keeps the user's settings.

## 3. Check it's running

Wait about 10 seconds, then:

```powershell
$dir = Join-Path $env:LOCALAPPDATA 'Programs\DeskHub'
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object CommandLine -like "*$dir*" | Select-Object ProcessId, CommandLine
(Invoke-WebRequest 'http://localhost:47821/api/state' -UseBasicParsing).StatusCode   # 200
```

You should see `desk.ps1` (island and dock) and `server.ps1` (data service). If either is missing, look at the logs in `%TEMP%`: `deskhub-desk.log`, `deskhub-island.log`, `deskhub-dock.log`, `deskhub-server.log`.

## 4. Optional setup (only if the user asks)

- **GitHub pill**: run `powershell -ExecutionPolicy Bypass -File "$dir\github-setup.ps1"` in a visible window. It installs Git and GitHub CLI with winget if they're missing, then the user signs in through their browser. Agents can't finish the sign-in for them.
- **Weather, calendar and phone alerts**: edit `$dir\config.json` (`city`, `lat`, `lon`, `icsUrl`, `ntfyTopic`). The user must give you these values. The calendar link is a secret: never print it, log it or send it anywhere.
- **Gmail**: the user adds it on the island (Settings > Gmail) with a Google app password. **Never ask for the password in chat.**

## 5. Tell the user

- Open **DeskHub** from the Start menu to turn the island, dock or screen saver on and off.
- Island settings: hover the top pill, open the hub, then go to Settings.
- To uninstall: Settings > Apps > Installed apps > DeskHub.

## Uninstall (if asked)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\Programs\DeskHub\setup.ps1" -Remove
```

## Rules

- Never expose port 47821 beyond localhost (no firewall rules, no port forwarding, no tunnels). The service has no login and can type into terminals.
- Never commit, upload or paste `config.json`, `mail.json` or `backup.json`.
- Stop DeskHub only with `$dir\stop.ps1`. It restores the taskbar; killing processes by hand leaves the taskbar hidden.
