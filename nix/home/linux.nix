# Linux user config (standalone Home Manager; see mkHome in ../flake.nix).
{ config, lib, pkgs, ... }:
{
  imports = [ ./common.nix ./rex.nix ./intune.nix ./work-tools.nix ./workstation-setup.nix ./agency.nix ];

  options.my.hmConfigName = lib.mkOption {
    type = lib.types.str;
    description = "This machine's homeConfigurations name (set by mkHome).";
  };

  config = {
    # Non-NixOS fixes: XDG_DATA_DIRS, Nix env in shells, distro zsh functions.
    targets.genericLinux.enable = true;

    # Upstream's GPU module is on by default. It needs a root setup step
    # (/run/opengl-driver) and costs every server ~1 GiB (mesa). Desktops use
    # nixGL instead, which needs no root (see linux-desktop.nix).
    targets.genericLinux.gpu.enable = lib.mkDefault false;

    # Puts the pinned `home-manager` command on PATH.
    programs.home-manager.enable = true;

    # GitHub CLI, plus git's credential helper for github.com (HTTPS pushes
    # after `gh auth login`). The token stays in ~/.config/gh/hosts.yml, which
    # gh owns; config.yml is managed here, so `gh config set` won't stick.
    # macOS keeps Homebrew's gh (Hermes runs it; see ../darwin.nix).
    programs.gh = {
      enable = true;
      settings = {
        git_protocol = "https";
        aliases.co = "pr checkout";  # gh's default alias
      };
    };

    # Quoted: the config name can be a glob pattern (hosts in ../flake.nix).
    home.shellAliases.hms = "home-manager switch --flake "
      + lib.escapeShellArg "${config.my.repoPath}/nix#${config.my.hmConfigName}";

    # Small disks (Pis): collect old generations and garbage weekly.
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };

    # dbus-broker (SteamOS, Arch) reads D-Bus service files only at startup or
    # on ReloadConfig. Without this, an app HM just installed (e.g. Ghostty)
    # fails to launch from the menu with "The name is not activatable" until
    # the next login. Activation has an empty PATH, hence the absolute paths.
    home.activation.reloadDbusServices = lib.mkIf (config.dbus.packages != [ ])
      (lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        for b in /usr/bin/busctl /bin/busctl; do
          if [ -x "$b" ]; then
            run "$b" --user call org.freedesktop.DBus /org/freedesktop/DBus \
              org.freedesktop.DBus ReloadConfig \
              || verboseEcho "No user D-Bus session to reload; new apps appear after the next login"
            break
          fi
        done
      '');
  };
}
