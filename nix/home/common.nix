# Shared by every machine (macOS and Linux).
{ config, lib, pkgs, ... }:
let
  # Shared with chezmoi (Windows), so there's one copy of the git settings.
  git = (builtins.fromTOML (builtins.readFile ../../.chezmoidata/git.toml)).git;
in
{
  imports = [
    ./packages.nix
    ./shell.nix
    ./work.nix
  ];

  options.my.repoPath = lib.mkOption {
    type = lib.types.str;
    default = "${config.home.homeDirectory}/.dotfiles";
    description = ''
      Where the dotfiles repo is checked out (the flake is in nix/). Machines that
      also use chezmoi symlink ~/.local/share/chezmoi to it.
    '';
  };

  # Work machine: the git work email, plus anything in ./work.nix. Set per
  # username in ../flake.nix (see `users`); chezmoi's equivalent is an
  # @microsoft.com answer to its `email` prompt.
  options.my.work = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = "Work machine. Gate work-only settings on this with lib.mkIf.";
  };

  options.my.email = lib.mkOption {
    type = lib.types.str;
    default = if config.my.work then git.email.work else git.email.personal;
    defaultText = lib.literalMD "`git.email.work` or `git.email.personal` from .chezmoidata/git.toml";
    description = "Git identity.";
  };

  config = {
    # Set once at first install; don't bump it (see the HM release notes first).
    home.stateVersion = "26.11";

    home.sessionVariables.EDITOR = "vim";

    # ------------------------------------------------------------------ git
    # From .chezmoidata/git.toml (Windows' .gitconfig uses it too).
    programs.git = {
      enable = true;
      settings = git.settings // {
        user.name = git.name;
        user.email = config.my.email;
      };
      # -> ~/.config/git/ignore
      inherit (git) ignores;
    };

    # ----------------------------------------------------------------- tmux
    programs.tmux = {
      enable = true;
      mouse = true;
      historyLimit = 100000;
      # HM writes every setting explicitly; match tmux's own defaults
      # (HM would otherwise use "screen" and a 12-hour clock).
      terminal = "tmux-256color";
      clock24 = true;
    };

    # ------------------------------------------------------------- tealdeer
    # `tldr` pages. tealdeer refreshes its own cache on use (and fetches it on
    # first run), so skip HM's launchd agent / systemd timer for updates.
    programs.tealdeer = {
      enable = true;
      enableAutoUpdates = false;
      settings.updates.auto_update = true;
    };

    # ------------------------------------------------------------------ ssh
    # Marker: "Home Manager runs here". ../../.chezmoiignore checks for it and
    # leaves the files HM owns (shells, git, ssh) alone, so machines with
    # chezmoi only, on the same branch, still get them from chezmoi.
    xdg.configFile."dotfiles/home-manager".text =
      "Home Manager manages this machine; chezmoi skips the files it owns.\n";

    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      # The host list stays out of this public repo, in ~/.ssh/config.local.
      # Missing file = no-op, so fresh boxes are fine.
      includes = [ "config.local" ];
    };

    # ----------------------------------------------------- first-switch takeover
    # Files HM doesn't write itself but that would shadow what it does write.
    # Runs before HM checks for conflicts. `run` honours --dry-run.
    home.activation.retireShadowingDotfiles = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
      # ~/.gitconfig overrides ~/.config/git/config, and
      # ~/.tmux.conf is read instead of ~/.config/tmux/tmux.conf.
      for f in "$HOME/.gitconfig" "$HOME/.tmux.conf"; do
        if [ -f "$f" ] && [ ! -L "$f" ]; then
          if [ -e "$f.pre-hm" ]; then
            warnEcho "$f shadows Home Manager's config but $f.pre-hm exists; move it aside manually"
          else
            run mv $VERBOSE_ARG "$f" "$f.pre-hm"
          fi
        fi
      done
      # Keep your existing hosts: ~/.ssh/config becomes ~/.ssh/config.local,
      # which the managed ~/.ssh/config Includes.
      if [ -f "$HOME/.ssh/config" ] && [ ! -L "$HOME/.ssh/config" ] && [ ! -e "$HOME/.ssh/config.local" ]; then
        run mv $VERBOSE_ARG "$HOME/.ssh/config" "$HOME/.ssh/config.local"
      fi
    '';
  };
}
