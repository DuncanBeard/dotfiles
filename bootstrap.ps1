# bootstrap.ps1: set up a Windows machine with chezmoi from ~/.dotfiles.
#
# From a checkout (uses that checkout as-is: no pull, no branch switch):
#   powershell -ExecutionPolicy Bypass -File $HOME\.dotfiles\bootstrap.ps1
#
# Without one (clones -Branch to -Dest first):
#   irm https://raw.githubusercontent.com/DuncanBeard/dotfiles/main/bootstrap.ps1 | iex
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/DuncanBeard/dotfiles/main/bootstrap.ps1))) -Branch some-branch
#
# Works in Windows PowerShell 5.1 (what a fresh install has) and PowerShell 7.
# Safe to re-run: every step checks before acting.
#
# Steps:
#   1. git and chezmoi via winget
#   2. Use the existing checkout, or clone -Branch to -Dest
#   3. chezmoi init --source -Dest: prompts once (email, optional apps) and
#      records sourceDir, so plain `chezmoi apply` uses -Dest from then on
#   4. chezmoi apply (the repo's run_ scripts install the rest from winget)
[CmdletBinding()]
param(
  [string]$Branch = $(if ($env:DOTFILES_BRANCH) { $env:DOTFILES_BRANCH } else { 'main' }),
  [string]$Dest = $env:DOTFILES_DEST,
  [string]$Repo = 'https://github.com/DuncanBeard/dotfiles.git',
  [string]$PushUrl = 'git@github.com:DuncanBeard/dotfiles.git',
  [switch]$NoApply
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false  # 7.3+: exit codes are checked below
Set-StrictMode -Version 2.0

function Write-Step([string]$Message) { Write-Host "`n==> $Message" -ForegroundColor Cyan }
function Write-Info([string]$Message) { Write-Host "    $Message" }
function Test-Command([string]$Name) { [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

# Native commands don't throw on failure; check the exit code. Takes a
# scriptblock so flags like git's -C aren't bound as PowerShell parameters.
function Invoke-Native([scriptblock]$Block) {
  & $Block
  if ($LASTEXITCODE -ne 0) { throw "failed with exit code ${LASTEXITCODE}: $($Block.ToString().Trim())" }
}

# Installers update the registry PATH, not this running process.
function Update-SessionPath {
  $env:Path = [Environment]::ExpandEnvironmentVariables((@(
    [Environment]::GetEnvironmentVariable('Path', 'Machine')
    [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path
  ) -join ';'))
}

if ($env:OS -ne 'Windows_NT') { throw 'bootstrap.ps1 is for Windows. macOS/Linux: nix/bootstrap.sh' }

# --------------------------------------------------------------- 1. tools
Write-Step 'git and chezmoi'
$tools = [ordered]@{ git = 'Git.Git'; chezmoi = 'twpayne.chezmoi' }
foreach ($command in $tools.Keys) {
  if (Test-Command $command) { Write-Info "$command already installed"; continue }
  if (-not (Test-Command winget)) {
    throw 'winget is not installed. Install App Installer from the Microsoft Store, then re-run.'
  }
  Write-Info "installing $($tools[$command]) (may prompt for elevation)"
  winget install --id $tools[$command] --exact --source winget --no-upgrade `
    --accept-package-agreements --accept-source-agreements --disable-interactivity
  $packageAlreadyInstalled = -1978335135  # APPINSTALLER_CLI_ERROR_PACKAGE_ALREADY_INSTALLED
  if ($LASTEXITCODE -notin @(0, $packageAlreadyInstalled)) {
    throw "winget failed to install $($tools[$command]) with exit code $LASTEXITCODE"
  }
  Update-SessionPath
  if (-not (Test-Command $command)) {
    throw "$command isn't on PATH after installing; open a new terminal and re-run"
  }
}

# ---------------------------------------------------------------- 2. repo
# Run from a checkout (this script sits at the repo root): use that checkout,
# like nix/bootstrap.sh. Piped through iex, $PSScriptRoot is empty.
if (-not $Dest -and $PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot '.chezmoi.toml.tmpl'))) {
  $Dest = $PSScriptRoot
}
if (-not $Dest) { $Dest = Join-Path $HOME '.dotfiles' }
$Dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dest).TrimEnd('\', '/')

Write-Step "Config repo: $Dest"
if (Test-Path (Join-Path $Dest '.git')) {
  # Existing checkout: what's checked out is your decision. No pull, no switch.
  $current = git -C $Dest symbolic-ref --short -q HEAD
  if (-not $current) { $current = 'detached HEAD' }
  Write-Info "using checkout as-is: $current @ $(git -C $Dest log -1 --format='%h %s')"
} elseif ((Test-Path $Dest) -and (Get-ChildItem -Force $Dest | Select-Object -First 1)) {
  throw "$Dest exists and isn't a git checkout; move it aside and re-run"
} else {
  Write-Info "cloning $Repo ($Branch)"
  Invoke-Native { git clone --quiet --branch $Branch $Repo $Dest }
  # pull anonymously over https, push over ssh (1Password agent)
  Invoke-Native { git -C $Dest remote set-url --push origin $PushUrl }
}
if (-not (Test-Path (Join-Path $Dest '.chezmoi.toml.tmpl'))) {
  throw "$Dest has no .chezmoi.toml.tmpl; is it the dotfiles repo?"
}
if (-not (Select-String -Quiet -Pattern '^\s*sourceDir\s*=' -Path (Join-Path $Dest '.chezmoi.toml.tmpl'))) {
  throw "this branch's .chezmoi.toml.tmpl doesn't set sourceDir, so chezmoi would forget $Dest after init. Use a branch that has it (e.g. main)."
}

# ------------------------------------------------------------ 3-4. chezmoi
$defaultSource = Join-Path $HOME '.local\share\chezmoi'
if ((Test-Path $defaultSource) -and ($defaultSource -ne $Dest)) {
  Write-Warning "$defaultSource exists but is no longer used after this; delete it once you're happy"
}

Write-Step 'chezmoi init'
# Prompts only for answers it doesn't have yet (promptStringOnce etc.).
Invoke-Native { chezmoi init --source $Dest }
# Plain chezmoi (no --source) must now find the repo via the config's sourceDir.
$recorded = chezmoi source-path
if (($recorded -replace '[\\/]', '/') -ne ($Dest -replace '[\\/]', '/')) {
  throw "chezmoi's source is $recorded, not $Dest; check sourceDir in ~\.config\chezmoi\chezmoi.toml"
}
Write-Info "source: $recorded"

if ($NoApply) {
  Write-Info 'skipping apply (-NoApply). Preview with: chezmoi diff'
} else {
  Write-Step 'chezmoi apply'
  Invoke-Native { chezmoi apply }
}

Write-Step 'Done'
Write-Info 'Open a new terminal so PATH, fonts and the PowerShell profile take effect.'
Write-Info 'Day to day: chezmoi apply (or cz apply), from any directory.'
