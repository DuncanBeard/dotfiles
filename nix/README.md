# nix/

Nix config for macOS (nix-darwin + Home Manager) and Linux (standalone Home
Manager). Chezmoi ignores this directory (see `../.chezmoiignore`).

```
flake.nix          inputs; darwinConfigurations; homeConfigurations (mkHome); overlays; checks
darwin.nix         macOS system: Homebrew brews/casks, fonts, Touch ID, HM wiring
overlay.nix        package fixes for every package set (mkHome, darwin.nix); one dir each in third_party/
third_party/opensc OpenSC from Duncan's fork, fixed for IDPrime 930 badges (temporary; see ../AGENTS.md)
third_party/python-fido2  python-fido2 from Duncan's fork, for the IDEMIA passkey card (temporary; see ../AGENTS.md)
third_party/libinput-config  libinput-config (not in nixpkgs), patched to preload into GNOME Shell alone (home/libinput-config.nix)
third_party/ghostty  Ghostty with a local patch for touchscreen scrolling on Linux (temporary; see ../AGENTS.md)
checks/            `nix flake check`: each overlay fix reaches the hosts that use it
PLAN-nix-packages.md  plan: move these fixes to a packages repo with a GitHub Pages binary cache (not started)
home/common.nix    every machine: git, tmux, tealdeer, ssh, first-switch takeover
home/shell.nix     zsh (oh-my-zsh + oh-my-posh), bash, readline, nvm
home/bash/prompt.sh  bash prompt, history, nvm (plain shell, no Nix escaping)
home/packages.nix  CLI packages (incl. pi); `my.workstation` adds dev tools (on for the Mac)
home/darwin.nix    macOS user bits: Apple git, brew shellenv, 1Password agent, Ghostty, Rex config and zsh completion, mac aliases
home/ghostty.nix   Ghostty settings shared by macOS and Linux desktops
home/linux-desktop.nix  Linux with a screen: Ghostty (nixGL), Nerd Fonts (Steam Deck; Ubuntu desktops via ubuntu-desktop.nix)
home/ubuntu-desktop.nix  Ubuntu (GNOME) desktops: linux-desktop.nix, pointer/tiling settings, touchpad scroll speed, dock pins, no screen lock on VMs, Edge as default browser at work (work logins on x86_64)
home/libinput-config.nix  `my.libinputConfig`: libinput settings GNOME lacks, preloaded into GNOME Shell (see Ubuntu desktops below)
home/gnome-taskbar.nix  `my.gnomeTaskbar.enable` (Ubuntu desktops, opt-in): Windows 11-style taskbar, Start menu and shortcuts (see Ubuntu desktops below)
home/ubuntu-desktop/dock-favorites.sh  pins/unpins dock apps, leaving other pins alone
home/lib/clean-child-env.nix  keeps Nix GUI apps' wrapper environment (Ghostty, VS Code) out of the programs they start
home/steamdeck.nix Steam Deck: linux-desktop.nix, Konsole profile, bash -> zsh
home/linux.nix     non-NixOS fixes, `home-manager` CLI, gh, weekly GC
home/rex.nix       Linux: Rex from the rex-<channel> inputs; `my.rex.channel`, `my.rex.server`
home/intune.nix    `my.intune.enable`: `intune-setup`, fixed OpenSC for badge sign-in, passkey bridge, USB/IP readers on Hyper-V VMs (see below)
home/fido-bridge.nix  fido2-hid-bridge, so Edge can use passkeys on FIDO smart cards (part of intune.nix)
home/work.nix      `my.work` (every work login): the GitHub work (EMU) account for git (see below)
home/work-tools.nix  `my.workTools.enable`: az, bicep, kubectl/k9s/kubelogin/helm, devenv, PowerShell, Docker CLI and Docker Sandboxes (`sbx`), VS Code, Remmina, Git Credential Manager (see below)
home/workstation-setup.nix  `workstation-setup` (sudo): Docker daemon for work-tools; Lemonade Server for `my.localLLM.enable`; RAPL energy-counter access for `my.energyCounters.enable`
home/workstation-setup/  the script, and the Lemonade PPA's pinned signing key
home/agency.nix    `my.work` or `my.workTools.enable`: Agency on PATH, installed on `hms` if missing (`agency-install`; see below)
bootstrap.sh       new-machine setup (see below)
```

## Branches

One branch, `main`, for every machine. Running `bootstrap.sh` is the opt-in:
without it, a machine is chezmoi only, exactly as before.

Home Manager writes `~/.config/dotfiles/home-manager`, and `.chezmoiignore`
checks for it: where it exists, chezmoi stops managing `.zshrc`,
`.bash_profile`, `.inputrc`, `.gitconfig`, `.config/git` and `.ssh/config`,
because Home Manager owns them. Everything else (oh-my-posh theme, Logseq,
Claude, herdr, Windows) stays with chezmoi.

After pulling on a Home Manager machine, run `hms` before `chezmoi apply`, so a
missing marker can't let chezmoi write over Home Manager's files.

## Opting a machine in

The repo lives at `~/.dotfiles` on every machine.

```sh
git clone https://github.com/DuncanBeard/dotfiles.git ~/.dotfiles
~/.dotfiles/nix/bootstrap.sh       # --help for options
```

`bootstrap.sh` uses an existing checkout exactly as it is. It never pulls or
switches branches.

Only if the machine also uses chezmoi, point chezmoi's default folder at the
repo. Move aside any old checkout there first:

```sh
ln -s ~/.dotfiles ~/.local/share/chezmoi
```

### What the first switch does to existing files

| File | Becomes |
|---|---|
| `.zshrc` `.zprofile` `.bash_profile` `.bashrc` `.profile` `.inputrc` `.config/git/ignore` | renamed `*.pre-hm`; HM's version is linked in its place |
| `.gitconfig`, `.tmux.conf` | renamed `*.pre-hm` (they'd shadow HM's `~/.config/...` files) |
| `.ssh/config` | renamed `.ssh/config.local`; HM's `.ssh/config` Includes it, so all hosts keep working |
| macOS: Ghostty's `config` and `config.ghostty` in `~/Library/Application Support/com.mitchellh.ghostty/` | renamed `*.pre-hm` (Ghostty would load them on top of HM's `~/.config/ghostty/config`) |
| macOS: the `~/.local/bin/pi` symlink (pi's self-updating install) | renamed `pi.pre-hm`, so Nix's `pi` is found first. `~/.pi/agent` is untouched |
| `.nvm/nvm.sh`, `.nvm/nvm-exec`, `.nvm/bash_completion` | replaced (no backup) by links to the pinned nvm. Installed Node versions and aliases are untouched |

Nothing is deleted. To undo on macOS, switch back to the old flake, restore the
`*.pre-hm` files, and move `config.local` back:

```sh
sudo darwin-rebuild switch --flake ~/.config/nix   # the pre-HM system
for f in ~/.*.pre-hm ~/.config/git/ignore.pre-hm; do mv "$f" "${f%.pre-hm}"; done
mv ~/.ssh/config.local ~/.ssh/config
G=~/Library/Application\ Support/com.mitchellh.ghostty; for f in "$G"/*.pre-hm; do mv "$f" "${f%.pre-hm}"; done
mv ~/.local/bin/pi.pre-hm ~/.local/bin/pi
```

### This Mac specifically

Already set up: the repo is at `~/.dotfiles`, and
`~/.local/share/chezmoi` is a symlink to it. To opt in:

```sh
sudo darwin-rebuild switch --flake ~/.dotfiles/nix
```

`~/.config/nix` (the old flake) can be deleted once you're happy.

## Steam Deck

Config `deck@steamdeck` (`home/steamdeck.nix`). Nix lives in `/home/nix` (the
installer's Steam Deck mode), so it survives SteamOS updates. Game Mode is
unaffected. The Deck gets standard Nix, not Determinate Nix: the installer puts
Determinate's daemon in `/usr/local/bin`, which is read-only on SteamOS.

1. Desktop Mode, then Konsole. SteamOS ships without a password, and the
   installer needs `sudo`:
   ```sh
   passwd
   sudo systemctl enable --now sshd   # optional: do the rest over SSH from the Mac
   ```
2. In Konsole, or `ssh deck@steamdeck` from the Mac:
   ```sh
   git clone https://github.com/DuncanBeard/dotfiles.git ~/.dotfiles
   ~/.dotfiles/nix/bootstrap.sh
   ```
   With no `git` on the system, use
   `bash <(curl -fsSL https://raw.githubusercontent.com/DuncanBeard/dotfiles/main/nix/bootstrap.sh)`
   instead; it clones the repo using Nix's git.
3. Log out of Desktop Mode and back in (or reboot) so the menu picks up Ghostty.

What you get:
- Konsole: a "Nix" profile (Hack Nerd Font, 10 pt) set as the default. Change
  it in `steamdeck.nix`; the profile file is read-only to Konsole.
- Ghostty from nixpkgs, sharing `home/ghostty.nix` with the Mac, and set as
  KDE's default terminal (Dolphin's "Open Terminal Here" etc.). Ctrl+Alt+T is
  still bound to Konsole.
- GPU drivers for Nix GUI apps: nixGL wraps Ghostty so it loads Mesa from the
  Nix store. No root setup; `hms` installs and updates it.
- The login shell stays SteamOS's bash. Interactive bash (Konsole, SSH)
  switches to zsh, and stays in bash if `/nix` is ever missing.

Renamed the Deck? Pass `--config deck@steamdeck`. Remove Nix entirely with
`/nix/nix-installer uninstall`.

## Ubuntu desktops

`home/ubuntu-desktop.nix` is the Ubuntu (GNOME) desktop setup. It isn't
work-specific, but today only the work login uses it: the
`duncanbeard@x86_64-linux` config adds it. For a personal Ubuntu desktop, add
`./home/ubuntu-desktop.nix` to that host's `modules` in `flake.nix`.

It brings in `home/linux-desktop.nix`: Ghostty
(nixGL-wrapped, so no root setup), Hack Nerd Font, and Symbols Nerd Font,
which GNOME Terminal and Ptyxis fall back to for the prompt's icons. After
the first `hms` with it, log out and back in so the app menu shows Ghostty
and open terminals pick up the fonts.

GNOME settings (dconf, reapplied by every `hms`):

- Pointer acceleration off (`accel-profile` `flat`) for mice, touchpads and
  the TrackPoint. GNOME has no scroll acceleration setting to turn off.
- Natural (macOS-style) scrolling on touchpads only; mouse wheels scroll the
  traditional way. The TrackPoint follows the mouse setting.
- Touchpad: tap to click off; right click is a two-finger press, not the
  bottom-right corner.
- Touchpad scrolling at a quarter speed (`my.libinputConfig.scroll-factor`).
  GNOME has no setting for this, so `home/libinput-config.nix` adds a systemd
  drop-in that LD_PRELOADs libinput-config into GNOME Shell. It needs no
  root and only affects GNOME Shell, not the apps it starts. Takes effect at
  the next login. Mouse wheels are unaffected. If GNOME Shell won't start,
  see the recovery steps at the top of that file.
- Tiling Assistant's popup off: snapping a window to one side no longer offers
  the other windows to fill the rest. Edge snapping still works.
- Dock: Ghostty pinned; App Center and Help unpinned. Work logins also swap
  Firefox for Edge (Edge comes from `intune-setup`). Only these apps are
  touched; other pins and the order stay as you leave them, and new pins go at
  the end.
- Work logins: Edge is the default browser (links and HTML files), set with
  `gio mime` in `~/.config/mimeapps.list` like Settings > Default Apps. Other
  associations there are left alone; skipped until `intune-setup` installs
  Edge.
- VMs, i.e. "vm" anywhere in the hostname (`ubuntu-zbook-vm`, `vm-test`):
  Automatic Screen Lock and Lock Screen on Suspend off; Super+L still locks.
  `hms` checks the hostname itself (flake evaluation can't see it), so a VM
  needs no config of its own. Other hosts' lock settings are left alone.

Ghostty, Ubuntu only: one line per mouse wheel click instead of three
(`mouse-scroll-multiplier`). Ghostty scrolls by whole lines, so a wheel jumps
more than in other apps.

Ghostty on Linux (Ubuntu and the Steam Deck) is patched for touchscreens
(`third_party/ghostty`): a finger drag scrolls, and a tap clicks where you
touched. Stock Ghostty has no touch support on Linux. A touch arrived as a
click at the last mouse position, so in pi's fullscreen mode a swipe expanded
or collapsed a tool call instead of scrolling. Building it from source takes
a few minutes on the first `hms` after a nixpkgs update. Newly opened Ghostty
windows pick it up only after every Ghostty window is closed (one process
serves them all).

### Windows-style taskbar (opt-in)

`my.gnomeTaskbar.enable` (`home/gnome-taskbar.nix`), on for the Intune
laptops in `flake.nix`. The option only exists where `ubuntu-desktop.nix` is
imported, so it can't be set on other machines. What it does:

- GNOME Shell extensions from nixpkgs: Dash to Panel (a bottom taskbar, which
  replaces the Ubuntu Dock, now disabled), ArcMenu (Start menu on the Super
  key, "Windows 11" layout), Clipboard Indicator (clipboard history) and Blur
  my Shell. Ubuntu's desktop icons, tray icons and Tiling Assistant stay on.
- Taskbar buttons never combined (one per window, with its title, like
  Windows' "Never combine"), on a 32 px panel.
- Minimize and maximize buttons, and the window menu, on every window.
- Alt+Tab cycles windows (Super+Tab cycles apps), new windows open centred,
  no hot corner. These are Ubuntu 26.04's defaults, pinned here.
- Super+E opens Files; Ctrl+Shift+Esc opens System Monitor.

Log out and back in after the first `hms` with it, since GNOME Shell only
loads new extensions at login. `hms` owns the list of enabled extensions and
custom shortcuts, so add extra ones in the module, not in Extension Manager
or Settings. Settings in the extensions' preferences stick unless the module
sets them (ArcMenu's layout; Dash to Panel's grouping, label width and panel
size). Turning the flag off brings the stock
Ubuntu Dock and settings back at the next login.

### Ghostty's environment

Ghostty's wrappers (nixGL's Mesa, nixpkgs' GTK setup) export variables such
as `LD_LIBRARY_PATH` and `GDK_PIXBUF_MODULE_FILE` that distro programs break
on: Ubuntu's WebKit aborts, snap Firefox can't load images.
`home/lib/clean-child-env.nix` adds an outer wrapper that saves the original
values, and the top of `.zshenv`/`.bashrc` restores them, so programs run
from Ghostty see the session's environment. The variable list is read from
the wrappers at build time. VS Code (work tools) gets the same wrapper, and
one shared `restore.sh` undoes whichever app saved the environment. To check
from a Ghostty or VS Code shell:
`env | grep -E 'LD_LIBRARY_PATH|GDK_PIXBUF|__NIXWRAP'` should print nothing.
Ghostty windows opened before the change keep the old environment until
Ghostty restarts.

### Intune enrollment

Only the `duncanbeard@*ubuntu*` config in `flake.nix` sets `my.intune.enable`:
`bootstrap.sh` picks it for the `duncanbeard` login on any x86_64 host with
`ubuntu` in its hostname (`ubuntu-thinkpad`, `zbook-ubuntu`, ...). Other
`duncanbeard` logins (WSL takes the Windows hostname) use the generic config
and never get it. To add a laptop, give it a hostname containing `ubuntu`,
then:

```sh
~/.dotfiles/nix/bootstrap.sh   # even if Nix is set up: hms keeps the config it was set up with
intune-setup                   # sudo: Microsoft repos, Edge, Company Portal, pcscd, /dev/uhid (+ USB/IP readers on Hyper-V), eng.ms check
# reboot, then open Company Portal from the app menu and sign in with the badge
```

Notes, learned the hard way:

- **OpenSC comes from a fork**
  ([DuncanBeard/OpenSC](https://github.com/DuncanBeard/OpenSC/tree/idprime-930-kxc-keyref-0.27.1),
  upstream 0.27.1 plus one commit), via `overlay.nix` and
  `third_party/opensc/`. On Gemalto IDPrime 930 badges, stock OpenSC signs
  with the wrong key slot (the signature slot, for a key-exchange `kxc00`
  certificate), so sign-in loops back to the start after the PIN. `hms`
  registers the fixed build with p11-kit (`~/.config/pkcs11/modules/`, used
  by Company Portal) and NSS (`~/.pki/nssdb`, used by Edge). Ubuntu's own
  `opensc` isn't needed. `nix flake check` fails if the hosts lose the fix;
  `../AGENTS.md` says when to drop the fork.
- **Ghostty used to leak Nix's Mesa** (`LD_LIBRARY_PATH`, `__EGL_*`) into
  everything it started, and the distro's WebKit aborts on it, so Company
  Portal crashed when started from a terminal. Fixed by
  `home/lib/clean-child-env.nix` (see above); `intune-setup` still launches it
  with `systemd-run --user` to be safe.
- `intune-setup` replays udev "add" for card readers, because `libccid`'s rule
  only fixes permissions on plug-in. Without that, `pcscd` can't open readers
  that were already connected (or built in), and Company Portal says "no
  certificate detected".
- The Ubuntu 26.04 Intune repo is signed with Microsoft's 2025 key; Edge's
  repo still uses the 2015 one. Both are pinned in `home/intune.nix`.
- **Password compliance**: `intune-agent` reads the `pam_pwquality.so` options
  in `/etc/pam.d/common-password` (not `pwquality.conf`). Without them the
  device reports non-compliant ("Enforce a secure password"). `intune-setup`
  swaps the stock `pwquality` pam-auth-update profile for
  `/usr/share/pam-configs/intune-pwquality` (12+ characters, at least one
  digit, lowercase, uppercase and symbol), rather than hand-editing a file
  pam-auth-update owns.
- **Passkeys on FIDO smart cards** (e.g. the IDEMIA badge): Edge, like every
  Linux browser, only talks to security keys over USB HID, and a card in a
  reader is PC/SC. `home/fido-bridge.nix` runs
  [fido2-hid-bridge](https://github.com/BryanJacobs/fido2-hid-bridge) as a
  user service: a virtual USB FIDO key (`/dev/uhid`) relaying to the first
  card with a FIDO applet, so pick "Security key" in Edge. `intune-setup`
  loads `uhid` and gives the seat user `/dev/uhid`; systemd's `60-fido-id`
  rules already give the virtual `/dev/hidraw*` to the seat user.
  `python-fido2` comes from a fork
  ([DuncanBeard/python-fido2](https://github.com/DuncanBeard/python-fido2/tree/pcsc-p1-fallback-2.2.1),
  via `overlay.nix` and `third_party/python-fido2/`) because the IDEMIA card
  rejects its CTAP2 probe (`NFCCTAP_MSG` with P1=0x80, `6A86`); the fork
  retries with P1=0x00. Web sign-ins only: Company Portal's
  sign-in window has no WebAuthn, so enrollment still uses the badge
  certificate. Check with `fido2-token -L` (libfido2); debug with
  `systemctl --user stop fido2-hid-bridge; fido2-hid-bridge --debug`.
- **Hyper-V VMs** (`systemd-detect-virt --vm` says `microsoft`): Hyper-V
  has no USB passthrough, so the badge reader comes over USB/IP. On the
  Windows host, run `Share-SmartCardReader` once (PowerShell profile; installs
  usbipd-win and binds the readers, see `../README.md`). In the VM,
  `intune-setup` installs `linux-tools-<flavour>` (for `usbip`), loads
  `vhci-hcd` at boot, and runs `usbip-smartcard.service`
  (`home/intune/usbip-smartcard.sh`, copied to `/usr/local/libexec`). Every
  10 s it attaches any shared device with a smart card interface that isn't
  attached yet, so readers come back after the host sleeps or a replug, and
  devices bound for WSL are left alone. The host is the default gateway
  (Hyper-V's Default Switch); set `USBIP_HOST=` in
  `/etc/default/usbip-smartcard` for another switch. Check with
  `journalctl -u usbip-smartcard -b`, `lsusb` and `pcsc_scan`. usbipd has
  no authentication: anything that can reach port 3240 on the host can
  attach a bound reader.
- **Azure VPN** (for eng.ms and CloudWiki, which show "VPN REQUIRED" off
  Corpnet): there's no Linux client to set up. The Azure VPN Client for
  Linux retired on 2026-08-31 (packages.microsoft.com only has an empty
  4.0.0 `microsoft-azurevpnclient`; `aka.ms/MSFT-AzVPN-Manual-Linux`
  predates that), `MSFT-AzVPN-Manual` needs Entra ID sign-in, which OpenVPN
  and strongSwan can't do, and Global Secure Access has no Linux client yet.
  A Hyper-V VM on the Default Switch is NATed through the Windows host, so
  connecting `MSFT-AzVPN-Manual` there covers the VM too. `intune-setup`
  ends by checking `https://eng.ms/` and says which of these applies;
  check by hand with `curl -s https://eng.ms/ | grep -c 'VPN REQUIRED'`
  (`0` means through).
- Debugging: the broker logs to `journalctl --user -b | grep identity-broker`.
  For TLS detail, run it with `systemd-run --user -E GNUTLS_DEBUG_LEVEL=3 ...`;
  for card traffic, point `OPENSC_CONF` at a config with `debug = 9`.

### Work tools and local LLMs

Two more per-host flags, both on for the Intune laptops in `flake.nix`:

- `my.workTools.enable` (`home/work-tools.nix`, needs `my.work`): `az`,
  `bicep`, `kubectl` (aliased to `kubecolor`; oh-my-zsh's `kubectl` plugin
  adds `k`, `kgp`, ...), Azure's `kubelogin`, `kubectx`/`kubens`,
  `kustomize`, `k9s`, `helm` (Helm 4 in current nixpkgs), `devenv`,
  `pwsh`, the Docker CLI (compose and buildx included), Docker Sandboxes
  (`sbx`: agents in microVMs, self-contained, needs `/dev/kvm`), VS Code (nixGL and
  clean-child-env, like Ghostty, and pinned to the dock) and Remmina/FreeRDP.
  No global .NET: each repo's `devenv.nix` brings its SDK. `devenv allow` in
  a repo once, then zsh's devenv hook opens its shell on `cd`. The Azure
  Artifacts credential provider stays global (`NUGET_PLUGIN_PATHS`).
  `AZURE_BICEP_USE_BINARY_FROM_PATH=true` makes `az` use Nix's bicep
  rather than downloading its own. Git Credential Manager handles Azure Repos
  (`dev.azure.com`, `*.visualstudio.com`) only, with Entra sign-in in Edge
  (whatever the default browser) and tokens in GNOME Keyring; gh stays the
  github.com helper.
- `my.localLLM.enable` (`home/workstation-setup.nix`): Lemonade Server.
- `my.energyCounters.enable` (`home/workstation-setup.nix`): lets the `rapl`
  group read the CPU's RAPL energy counters, for power benchmarking.

All have a root half in `workstation-setup` (run once, safe to re-run):

```sh
hms
workstation-setup   # sudo: docker.io + docker group; Lemonade from its PPA; rapl group + udev rule
# log out and back in for the docker and rapl groups
```

- **Docker**: the daemon is Ubuntu's `docker.io` (it needs root, so it can't
  come from Home Manager). Its own CLI lands in `/usr/bin`, but Nix's is first
  on PATH. The docker group is root-equivalent.
- **Lemonade** comes from `ppa:lemonade-team/stable`, with its signing key
  pinned in `home/workstation-setup/lemonade-ppa.asc` (the build checks the
  fingerprint). An apt pin takes only `lemonade-server`/`lemonade-desktop` from
  the PPA, which also carries rebuilt Node packages and NPU drivers. It runs
  as the system `lemond.service` (user `lemonade`, models in
  `/var/lib/lemonade`) on http://localhost:13305; `workstation-setup` turns off
  its UDP discovery broadcast. No NPU here: Lemonade's NPU backends need XDNA2
  (Strix and later), and this ThinkPad's Phoenix is XDNA1, so models run on
  the iGPU (Vulkan) or the CPU.
- **Energy counters**: Linux makes the RAPL counters
  (`/sys/class/powercap/intel-rapl*/energy_uj`) root-only, because
  fine-grained energy readings let a process infer secrets being processed
  elsewhere on the CPU (PLATYPUS, CVE-2020-8694/8695; AMD Zen too).
  `workstation-setup` opens them to a `rapl` system group rather than to
  everyone, via `/etc/udev/rules.d/70-rapl-energy.rules` (sysfs permissions
  reset on reboot, so a udev rule reapplies them). Membership is the
  trade-off: anything running as you can read them.
- **Not available on Linux**: the Windows App (Remote Desktop; use Remmina,
  or https://windows.cloud.microsoft in Edge for Cloud PCs and AVD) and a
  Teams client (use the web app in Edge and install it as an app;
  `teams-for-linux` is a community wrapper, not Microsoft's).
- Turning a flag off removes the Nix half on the next `hms`, but not what
  `workstation-setup` installed: `sudo apt purge docker.io` /
  `sudo apt purge lemonade-server`, then delete
  `/etc/apt/{sources.list.d/lemonade.sources,preferences.d/lemonade,keyrings/lemonade.gpg}`;
  for the energy counters, `sudo rm /etc/udev/rules.d/70-rapl-energy.rules`,
  `sudo gpasswd -d $USER rapl` and reboot.

### Agency

On for every work login (`my.work`, WSL included) and the `my.workTools.enable`
laptops (`home/agency.nix`, Linux only). It isn't in Nix: Microsoft's
installer puts it in `~/.config/agency/<version>` and updates it itself. Home
Manager puts `~/.config/agency/CurrentVersion` on PATH and, if `agency` is
missing, runs `agency-install` during `hms`. That's the same as
`curl -sSfL https://aka.ms/InstallTool.sh | sh -s agency`, but without the
`.zshrc` edit (read-only here). A failed install only warns; run
`agency-install` again later. Uninstall: `rm -rf ~/.config/agency`.

WSL with Global Secure Access on: `aka.ms` and the installer's config service
(`ecs.office.com`, `config.edge.skype.com`) resolve to `6.6.x.x` addresses
that only Windows can reach, so the install times out ("ECS client
initialization timed out"). Workaround: temporary `/etc/hosts` entries with
those hosts' public addresses (look them up again, they change), removed once
Agency is installed.

### GitHub work account

`duncanbeard_microsoft` is an Enterprise Managed User: its repos 404 for the
personal account, which stays gh's active account (and so git's) for the rest
of github.com. On every work login (`my.work`, `home/work.nix`), git gets the
work account's token from gh for `https://github.com/duncanbeard_microsoft/...`,
whichever account is active. Sign it in to gh once per machine, then make the
personal account active again:

```sh
gh auth login --hostname github.com --git-protocol https --web   # authorize as duncanbeard_microsoft
gh auth switch --hostname github.com --user DuncanBeard
```

If the browser is signed in to github.com as `DuncanBeard`, switch accounts
there before authorizing, or gh signs the personal account in again. The
enterprise's orgs go in `emu.owners` in `home/work.nix`.

## Day to day

| | |
|---|---|
| Apply | `hms` (alias: darwin-rebuild on macOS, home-manager on Linux) |
| Update pins | `nix flake update --flake ~/.dotfiles/nix`, then commit `flake.lock` |
| Roll back | `sudo darwin-rebuild --rollback` / `home-manager switch --rollback` |
| Add a Linux host | add it to `hosts` in `flake.nix` (the name can be a glob, like the Intune laptops' `duncanbeard@*ubuntu*`; `my.workstation = true` for dev tools; `my.workTools.enable` / `my.localLLM.enable` for a work laptop; `./home/ubuntu-desktop.nix` in `modules` for an Ubuntu desktop, plus `my.gnomeTaskbar.enable` for the Windows-style taskbar; `./home/linux-desktop.nix` for just Ghostty and fonts) |
| Rex channel / server | `my.rex.channel = "preview"` (default `"snapshot"`), `my.rex.server = true` (systemd user service; default off), in that user's or host's `modules` in `flake.nix` |

Flakes only see files git knows about, so `git add` new files before switching.

## Never commit

Tokens (`.npmrc`), `gh/hosts.yml`, cloud and kube credentials, SSH keys, or the
SSH host list (`~/.ssh/config.local`). This repo is public.

## Not migrated yet

VS Code, Zed, LaunchAgents, `system.defaults`, Mac App Store apps.
On macOS, CLI tools that the Hermes and OpenClaw LaunchAgents run still come
from Homebrew, because those agents hard-code `/opt/homebrew`. Homebrew's
`bin` is also first on PATH, so when moving a tool to Nix, `brew uninstall` it
too (dropping it from `brews` doesn't).
