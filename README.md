`.chezmoiignore` -> Ignore based on OS info from `chezmoi data`

## New Windows machine

[bootstrap.ps1](./bootstrap.ps1) installs git and chezmoi (winget), clones this
repo to `~/.dotfiles` and runs `chezmoi init --source ~/.dotfiles` and
`chezmoi apply`. The config template records `sourceDir`, so plain `chezmoi`
commands use `~/.dotfiles` from then on (no `~/.local/share/chezmoi`).

```powershell
irm https://raw.githubusercontent.com/DuncanBeard/dotfiles/main/bootstrap.ps1 | iex
# another branch, or other options (-Dest, -NoApply):
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/DuncanBeard/dotfiles/main/bootstrap.ps1))) -Branch some-branch
# from an existing checkout (used as-is):
powershell -ExecutionPolicy Bypass -File $HOME\.dotfiles\bootstrap.ps1
```

An existing machine on `~/.local/share/chezmoi` can switch by cloning to
`~/.dotfiles` and running the script from there; earlier answers are kept.

## Windows bootstrap

The [Windows bootstrap](./run_before_windows-install-packages.ps1.tmpl) checks the
packages and Nerd Fonts declared in [packages.yaml](./.chezmoidata/packages.yaml)
before updating configuration files on every `chezmoi apply`.

- Install App Installer (`winget`) first.
- Missing packages are installed using exact IDs from the `winget` source.
  Existing packages are not upgraded; use `winget upgrade` separately.
- Packages under `wingetOptional` (Dropbox, Insta360 Link Controller)
  and Logseq OG are installed only when `chezmoi init` is answered yes for
  `optionalApps`. Answering no also stops managing their configuration files.
  Machines initialized before this prompt existed keep installing them until
  `chezmoi init` is rerun.
- Logseq comes from [Logseq OG](https://github.com/logseq/og), which keeps
  graphs as Markdown files (Logseq 2.x is the database version). Its settings
  live in `~/.logseq-og`, not `~/.logseq`.
  [run_before_windows-logseq.ps1](./run_before_windows-logseq.ps1.tmpl) unpacks
  the release zip pinned under `logseq` in packages.yaml to
  `%LOCALAPPDATA%\Programs\LogseqPortable`, checking its SHA256, and adds a
  Start menu shortcut. OG has no winget package. A winget `Logseq.Logseq`
  install is uninstalled (one UAC prompt), because Intune's winget remediation
  runs as SYSTEM, ignores `winget pin`, and upgrades it to 2.x. Moving to
  another release means changing `version` and `sha256`, then closing Logseq
  before `chezmoi apply`.
- Packages under `wingetNonMicrosoft` (Tailscale) are installed only when the
  configured email does not end in `@microsoft.com` (case-insensitive).
- Packages under `wingetMicrosoft` (.NET 10 SDK, Node.js LTS) are installed
  only when it does. On those machines, npm packages under `npmMicrosoft`
  (TypeScript, for `tsc`, and pi, for `pi`) are then installed globally with
  Node.js LTS's npm (`C:\Program Files\nodejs`, put first on PATH so pi's own
  Node isn't used), only when their command is missing. pi.dev's installer
  copies of pi are taken off the script's PATH first so they don't count as
  already installed. Once pi is installed, those copies are removed: the
  `%LOCALAPPDATA%\pi-node` directory and its user PATH entry, and the managed
  install in `~\.pi\agent\install` with its `pi`, `pi.cmd`, `pi.ps1` and
  `pi-launcher.js` launchers (pi's `fd.exe` and `rg.exe` stay). A directory
  that a running process uses is left in place with a warning; close pi and
  run `chezmoi apply` again. The user PATH entry goes either way. TypeScript is
  not upgraded (use `npm update -g` separately); pi upgrades itself with
  `pi update`.
- Sources under `wingetSources` (rex) are added with `--explicit` if missing.
  Adding a source needs administrator rights, so the first apply on a machine
  shows one UAC prompt; later applies find the source and do not elevate.
- Rex comes from the rex source. `chezmoi init` asks for its release channel
  (`rexChannel`: `preview` or `snapshot`, mapped to package IDs under `rex` in
  packages.yaml). Switching channels uninstalls the other channel's package,
  since both provide `rex`.
- `rexServer` (asked by `chezmoi init`, default no) runs
  `rex server install --user`, so a Rex server starts at each sign-in. Turning
  it off removes that sign-in entry; a running server keeps running until
  `rex server stop`. The boot-time Windows service (`rex server install`,
  as administrator) is left to you.
- To change either answer later, edit `rexChannel`/`rexServer` in
  `~/.config/chezmoi/chezmoi.toml` and run `chezmoi apply`.
- WinGet package and source agreements are accepted automatically. Installers
  may still require elevation.
- After installing Oh My Posh, missing FiraCode and Hack Nerd Fonts are installed
  with `oh-my-posh font install`. Font families are checked again after installation.
- PowerShell modules under `psModules` (PSFzf) are installed for the current
  user, with `pwsh` so they land in PowerShell 7's module path, only when
  missing. They come from the PowerShell Gallery when it is registered;
  managed machines may replace it with a feed proxy (such as
  `azure-powershell`), so otherwise from the first registered repository, by
  priority, that has the module. They are not upgraded; use `Update-PSResource`
  separately.
- A failed step (a package, source, Rex channel switch, npm package, module,
  font, or the Rex sign-in entry) is reported as a warning and skipped, and the
  rest of the apply carries on; the warnings are listed again at the end. Steps
  that depend on a failed one are skipped: Rex without its source, fonts
  without Oh My Posh, and removing pi.dev's copies of pi unless every npm
  package installed. The script runs on every apply, so the next apply retries,
  including when a previously installed package is removed. Only a missing
  winget stops the apply. Logseq failures are reported the same way.

Restart existing terminals or VS Code after installing tools or fonts so they
pick up PATH and font changes.

## Windows settings

[run_onchange_after_windows-settings.ps1](./run_onchange_after_windows-settings.ps1.tmpl)
runs after files are applied, and again whenever the script changes. It sets:

- Mouse acceleration (Enhance pointer precision) off, applied immediately.
- Snap Assist suggestions off; Alt+Tab shows open windows only (no Edge tabs).
- Taskbar aligned left, small bar (`TaskbarSize`), small buttons
  (`IconSizePreference`), never combined on any display, Task View and search
  hidden; End task on right-click; the far corner shows the desktop.
- This PC shown on the desktop; desktop icons auto arranged and sorted by name
  (applied to the live desktop view, since Explorer overwrites its registry state).
- Dark mode for apps and Windows, transparency off.
- Classic Explorer right-click menu instead of the Windows 11 menu with
  "Show more options" (an empty per-user `InprocServer32` override for
  `{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}`).
- File Explorer with the Windows 10 ribbon: per-user overrides point the
  Windows 11 view classes in `Windows.UI.FileExplorer.dll` at a missing file.
  Hidden files and file extensions shown, opens to This PC, Recycle Bin in the
  navigation pane.
- No suggestions, tips, tailored experiences, personalised offers, "finish
  setting up" prompts or suggested notifications; no notifications on the lock
  screen; no device search history; Start doesn't track app launches.
- Background apps off, Game DVR background recording off, optimizations for
  windowed games on (only `SwapEffectUpgradeEnable` in
  `DirectXUserGlobalSettings` changes), wallpaper JPEGs kept at full quality.

Only values that differ are written. Explorer restarts only when a taskbar,
File Explorer, or theme value changed.

[run_after_windows-admin-settings.ps1](./run_after_windows-admin-settings.ps1.tmpl)
sets the machine-wide settings. It checks on every apply, without admin, and
only when something differs runs itself again elevated (one UAC prompt). If
that fails or the prompt is cancelled, it warns and the apply carries on; the
next apply tries again. Something that keeps resetting one of these (such as
Intune) would bring the prompt back on every apply. It sets:

- Diagnostic data at the minimum (`AllowTelemetry` 0), the DiagTrack service
  and the Microsoft Compatibility Appraiser Exp task disabled, no feedback
  prompts or Application Impact Telemetry.
- Recall removed (`AllowRecallEnablement` 0, after a restart).
- Settings without its Home page or online tips, no lock screen camera, apps
  can't sync with unpaired devices, an on-screen notice when the camera turns on.

These apply on every Windows machine, Microsoft-managed ones included.

The per-user and machine-wide settings came from WinToys, captured by diffing
registry, service and scheduled task snapshots before and after changing it.

Validate the bootstrap and profile templates without installing anything using Pester 5:

```powershell
Invoke-Pester -Path .\tests -Output Detailed
```

## Git config

[git.toml](./.chezmoidata/git.toml) holds the git settings, both email addresses
and the global ignores. chezmoi renders it into `.gitconfig` and
`.config/git/ignore` on Windows; Home Manager reads it on macOS/Linux
(`nix/home/common.nix`). Work machines get the work address: on Windows, an
`email` answer ending in `@microsoft.com`; under Nix, `my.work`, set per username
in `nix/flake.nix`.

On work machines chezmoi also writes Git Credential Manager's Azure DevOps
settings (`git.work` in git.toml): the account and Entra tenant for each
organization. Credential Manager only adds these to `.gitconfig` when they're
missing, so with them there chezmoi doesn't find the file changed. If `chezmoi
apply` reports `.gitconfig` changed after signing in to a new organization,
copy its new `[credential "azrepos:org/..."]` section into `git.work`.

## PowerShell profile

The [managed profile](./dot_powershell/profile.ps1.tmpl) saves history under
`$HOME\OneDrive - Microsoft\PowerShell\history.txt` when the configured email ends
in `@microsoft.com` (case-insensitive), otherwise under
`$HOME\OneDrive\PowerShell\history.txt`.

On `@microsoft.com` machines the profile also sets `PI_LEGACY_INSTALL=1`. chezmoi
installs pi there (see Windows bootstrap), so the variable only matters if someone
runs pi.dev's installer anyway: Microsoft's npm feed lags pi.dev releases, so its
default managed install fails with 404s, and legacy mode installs with npm
instead of creating a managed install. The next `chezmoi apply` removes
whatever that installer leaves behind.

Also on `@microsoft.com` machines: `Share-SmartCardReader` shares USB smart card
readers with Hyper-V VMs over USB/IP, for badge sign-in in the Ubuntu Intune VM.
It installs [usbipd-win](https://github.com/dorssel/usbipd-win) if missing and
runs `usbipd bind` for every plugged-in USB smart card reader (or only
`-HardwareId 076b:3031`, ...), behind one UAC prompt. Run it once per reader:
binding survives reboots. The VM attaches the readers itself (`intune-setup`; see
[nix/README.md](./nix/README.md#intune-enrollment)). A built-in reader is shared
too; while the VM holds a reader, Windows can't use it. Undo with
`usbipd unbind --hardware-id <VID:PID>`.

The profile sets up fzf and zoxide when they're installed:

- Ctrl+T fuzzy-finds a file into the command line and Ctrl+R fuzzy-searches
  history (PSFzf). Up/Down stay the prefix history search.
- `z <name>` jumps to the best-matching directory you've visited, and `zi` picks
  one with fzf. zoxide learns directories as you `cd`, so it starts out empty.
- `Invoke-FuzzySetLocation [dir]` (PSFzf) picks any directory below `dir`, visited
  or not.

To get PowerShell to use the .posh folder:
1. `$profile | select *` to get all $profile locations
2. `code "C:\Program Files\PowerShell\7\profile.ps1"` as administrator
3. Contents should be:
```posh
 $profile = "C:\Users\duncanbeard\.powershell\profile.ps1"
. $profile
```
4. Open a new terminal and the new settings should be applied

## PowerShell modules

pwsh keeps CurrentUser modules in `%LOCALAPPDATA%\PowerShell\Modules`, not the
OneDrive-synced Documents folder. Policy redirects Documents and OneDrive refuses
junctions, so [the script](./run_after_windows-powershell-modules.ps1.tmpl) uses
pwsh's own settings instead. Each `chezmoi apply` it copies modules missing from
the new folder out of `Documents\PowerShell\Modules` (never overwriting or
deleting), then sets `PSModulePath` in `powershell.config.json`, keeping its other
keys.

The config syncs through OneDrive, so another PC picks up the path but needs its
own `chezmoi apply` to get the module copies.

Install with `Install-PSResource` (the profile sets `$PSUserContentPath` for it).
PowerShellGet v2 only installs into Documents, so the profile blocks
`Install-Module` and `Update-Module`. For feeds PSResourceGet can't use, run
`Save-Module -Path $env:LOCALAPPDATA\PowerShell\Modules`.

Once happy, remove the old copy:
`Remove-Item "$([Environment]::GetFolderPath('MyDocuments'))\PowerShell\Modules" -Recurse`.
The deletion syncs to other PCs, so only do it after they have applied.

## repowise

[provider_config.json](./dot_repowise/modify_private_provider_config.json) makes
the underclass proxy repowise's machine-wide LLM default: provider `openai`, model
`claude-haiku-5.5`, base URL `$UNDERCLASS_URL/v1`, and the key, all read from
the `underclass` entry in pi's `~/.pi/agent/auth.json`. Nothing needs to be
exported first. It is a modify template, so `trusted_base_urls`, `repos` and other
provider keys that repowise writes are kept. A machine without that auth entry
keeps the file unchanged. A repo's `.repowise/config.yaml` (`repowise config set
provider|model`) still overrides it.
