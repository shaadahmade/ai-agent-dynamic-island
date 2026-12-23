# Sets up GitHub on this PC in one go, for git and DeskHub's GitHub pill: installs Git and GitHub CLI (gh) if missing,
# signs in through the browser, lets git use that sign-in, and sets a commit name and email if none is set.
# Runs in a window you can see. Started by DeskHub-Setup.exe and by the island's Settings > GitHub button.
$Host.UI.RawUI.WindowTitle = 'DeskHub: GitHub setup'
function Write-Step([string]$t) { Write-Host "`n$t" -ForegroundColor Cyan }
function Update-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User') }
function Stop-Setup([string]$t) { Write-Host "`n$t" -ForegroundColor Yellow; Read-Host 'Press Enter to close'; exit 1 }

foreach ($app in @(@('git', 'Git.Git', 'Git'), @('gh', 'GitHub.cli', 'GitHub CLI'))) {
  if (Get-Command $app[0] -ErrorAction SilentlyContinue) { continue }
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Stop-Setup "$($app[2]) is missing and winget isn't available. Install App Installer from the Microsoft Store, then run this again." }
  Write-Step "Installing $($app[2])..."
  winget install --id $app[1] -e --source winget --accept-package-agreements --accept-source-agreements
  Update-Path
  if (-not (Get-Command $app[0] -ErrorAction SilentlyContinue)) { Stop-Setup "$($app[2]) didn't install. Run this again, or install it from https://github.com" }
}

gh auth status --hostname github.com *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Step 'Signing in to GitHub. Copy the code shown below, then press Enter: your browser opens to paste it.'
  gh auth login --hostname github.com --git-protocol https --web
  gh auth status --hostname github.com *> $null
  if ($LASTEXITCODE -ne 0) { Stop-Setup 'Not signed in. Run this again to retry.' }
} else { Write-Step 'Already signed in to GitHub.' }

Write-Step 'Letting git use this sign-in...'
gh auth setup-git --hostname github.com

# commit name and email, only if none is set; GitHub's private noreply address keeps your real email out of commits
$login = gh api user --jq .login; $id = gh api user --jq .id; $name = gh api user --jq .name
if (-not (git config --global user.name)) { git config --global user.name $(if ($name) { $name } else { $login }); Write-Host "Commit name set to: $(git config --global user.name)" }
if (-not (git config --global user.email) -and $id -and $login) { git config --global user.email "$id+$login@users.noreply.github.com"; Write-Host "Commit email set to GitHub's private address: $(git config --global user.email)" }

Write-Host "`nGitHub is ready, signed in as $login. The island's GitHub pill fills in within a few minutes." -ForegroundColor Green
Read-Host 'Press Enter to close'
