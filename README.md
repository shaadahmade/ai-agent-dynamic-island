# DeskHub: Dynamic Island for AI coding agents on Windows

A dynamic island, a macOS-style dock and a dashboard screen saver for Windows. Built for people who run coding agents (Claude Code, Codex, Cursor) and want to see what they're doing without switching windows.

Everything runs on your PC. Nothing is sent anywhere unless you turn on Gmail, GitHub or phone alerts.

![The island: the Claude Code pill opens into every session, with its task, last reply, model and context use](docs/island-agents.gif)

![The dock: icons lift as the mouse passes over them](docs/dock.gif)

| Island | DeskHub app |
|---|---|
| ![Island bubbles for Gmail, GitHub and notifications](docs/island.png) | ![DeskHub app with switches for the island, dock and screen saver](docs/app.png) |

## Features

### Island (top of the screen)
- **Agent pills**: one per running coding agent, showing whether it's working or waiting, with its project, task, steps and changed files. Click one to jump to its window, or stop it.
- **Claude Code approvals**: permission requests, multiple-choice questions and plans appear on the island, and you answer them there.
- **Hub**: pop-ups, a focus timer, Claude usage and a Settings page.
- **Music**: now playing, with controls and synced lyrics. Optional "vibe" mode makes the wallpaper move with the song.
- **Gmail**: new mail at a glance (app password, stored encrypted).
- **GitHub**: build progress, failure reasons, pull requests waiting for review, and an "Ask Claude to fix" button for failed builds.
- **Calendar**: next events from a calendar link.
- **Phone alerts**: optional push to your phone through ntfy when an agent finishes while you're away.
- Hides over fullscreen games and videos, and over maximised windows until you need it.

### Dock (bottom of the screen)
- Pinned and open apps, taking over from the Windows taskbar (the taskbar comes back when the dock is off).
- macOS-style animations: icons zoom, bounce while an app launches, and slide in and out. Windows minimise with a Genie effect.
- Clock, tray, language and quick-settings buttons open Windows' own panels.
- Uses your Windows taskbar pins: "Pin to taskbar" in the Start menu adds an app to the dock.
- Centred on the gap between two screens, or on the only screen. Adjusts itself to any screen size and scale.

### Screen saver
- After the idle time you set, it shows a dashboard with PC stats, agents, music and calendar. It closes on any key or mouse move.

### DeskHub app
- Open **DeskHub** from the Start menu to turn the island, dock and screen saver on or off, show the screen saver now, or restart DeskHub.

## Install

1. Download `DeskHub-Setup.exe` from the [latest release](https://github.com/shaadahmade/ai-agent-dynamic-island/releases/latest).
2. Run it and click **Yes**. The island and dock appear a few seconds later.
3. Optional: when it asks, let it set up GitHub. It installs Git and GitHub CLI if needed and signs you in through your browser.

Windows may warn that the app isn't signed: click **More info**, then **Run anyway**.

DeskHub installs to `%LOCALAPPDATA%\Programs\DeskHub`, no administrator rights needed. It starts with Windows.

**What setup changes on your PC**
- The Windows taskbar is hidden while the dock runs.
- A plain white wallpaper, and DeskHub as the screen saver after 5 minutes.
- A DeskHub hook in Claude Code's `~/.claude/settings.json`, if Claude Code is installed, so approvals reach the island. A backup is saved next to it.

Your earlier settings are saved and put back on uninstall.

### Requirements
- Windows 11 (tested) or Windows 10, 64-bit. PowerShell 5.1 and .NET Framework 4.8 come with Windows.
- Optional: Claude Code, Codex or Cursor; GitHub CLI for the GitHub pill.

## Settings

Most settings are on the island: hover the main pill, open the hub and go to **Settings**. A few live in `config.json` in the install folder:

| Key | What it does |
|---|---|
| `city`, `lat`, `lon` | Weather location |
| `icsUrl` | Your calendar's secret iCal link |
| `ntfyTopic` | ntfy topic for phone alerts |
| `phoneApps` | Apps whose notifications are sent to your phone |

`config.json` holds private links. Don't share it or commit it.

## Uninstall

Go to **Settings > Apps > Installed apps > DeskHub > Uninstall**. This puts back your taskbar, wallpaper, screen saver and Claude Code settings, and deletes DeskHub's folder.

## Privacy and security

- DeskHub's data service listens only on `localhost:47821`. It has no login, and it can type into terminals, so never expose that port to a network.
- Gmail app passwords are stored encrypted for your Windows account only.
- Clipboard history is kept in memory only.

## Building from source

```powershell
git clone https://github.com/shaadahmade/ai-agent-dynamic-island
cd DeskHub
powershell -ExecutionPolicy Bypass -File package\build.ps1   # makes package\DeskHub-Setup.exe
```

`bin\media.dll` (now-playing info) needs the Windows 10 SDK. Build it first with the command at the top of `media.cs`. To run without installing, use `start.ps1`; to stop, use `stop.ps1`. Tests: `powershell -STA -File test.ps1`.

## Files

| File | Part |
|---|---|
| `island.ps1`, `island-more.ps1` | Island |
| `dock.ps1`, `dock.cs` | Dock and window animations |
| `desk.ps1` | Runs the island and dock in one process |
| `server.ps1` | Local data service |
| `app.ps1` | DeskHub app (on/off switches) |
| `saver.cs`, `www/dashboard.html` | Screen saver |
| `native.cs`, `vibe.cs`, `media.cs` | Native helpers, vibe wallpaper, now playing |
| `perm-hook.ps1` | Claude Code approvals hook |
| `package/` | Installer |
