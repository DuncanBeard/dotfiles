# Linux machines with a screen: Ghostty, Nerd Fonts, and graphics drivers for
# Nix-built GUI apps. Imported by ./ubuntu-desktop.nix (added in ../flake.nix
# for work logins on x86_64) and ./steamdeck.nix.
{ config, lib, nixgl, pkgs, ... }:
let
  cleanChildEnv = import ./lib/clean-child-env.nix { inherit lib pkgs; };

  # nixGL, then cleanChildEnv outside it (./lib/clean-child-env.nix): Ghostty
  # gets Nix's Mesa and GTK environment, the programs it starts don't.
  ghostty = cleanChildEnv (config.lib.nixGL.wrap pkgs.ghostty);
  restoreEnv = ''
    # Nix GUI apps' wrappers (Ghostty, VS Code) set up Nix's Mesa and GTK for
    # the app itself; put back the environment it was started with
    # (home/lib/clean-child-env.nix).
    if [ -n "''${__NIXWRAP_ORIG_PATH-}" ]; then
      . ${cleanChildEnv.restoreScript}
    fi
  '';
in
{
  # Ghostty from nixpkgs. The app menu picks it up after logging out and in.
  imports = [ ./ghostty.nix ];

  # Graphics drivers, with no root setup. nixGL wraps Ghostty (its binary,
  # .desktop and D-Bus files) so it loads Mesa from the Nix store, pinned by
  # flake.lock. Nothing goes in /etc or /run, so `hms` alone sets it up and
  # updates it.
  # Mesa covers Intel and AMD GPUs. NVIDIA's proprietary driver would need
  # nixGL's "nvidia" wrapper, which only builds with --impure.
  targets.genericLinux.nixGL.packages = nixgl.packages;
  programs.ghostty.package = ghostty;

  # Plain Ctrl+V pastes too, as in other Linux apps. Unbound, Ghostty sends ^V,
  # which the shell reads as quoted-insert: it silently waits, then inserts the
  # next paste's ESC[200~ start marker as text, so the paste lands with
  # ^[[200~ / ~ junk around it. Costs the shell's Ctrl+V (quoted-insert).
  programs.ghostty.settings.keybind = [ "ctrl+v=paste_from_clipboard" ];

  # Restore first thing in every shell Ghostty starts, so nothing run from it
  # inherits LD_LIBRARY_PATH and friends: Ubuntu's WebKit aborts on Nix's Mesa
  # (Company Portal's sign-in), snap Firefox can't find its image loaders.
  # zsh: the top of .zshenv, ahead of hm-session-vars. bash: the top of
  # .bashrc (login bash reads .profile first, but hm-session-vars only runs
  # once per session anyway).
  home.file."./.zshenv".text = lib.mkBefore restoreEnv;
  programs.bash.bashrcExtra = lib.mkBefore restoreEnv;

  # Fonts from home.packages, registered with fontconfig. The distro's
  # fontconfig reads them too (via ~/.config/fontconfig/conf.d), so the
  # distro's own terminals can use them.
  fonts.fontconfig.enable = true;
  home.packages = [
    pkgs.nerd-fonts.hack          # Ghostty's font (./ghostty.nix)
    # Just the icons. Terminals set to a non-Nerd font (GNOME Terminal,
    # Ptyxis) fall back to it for the prompt's icons instead of drawing boxes.
    pkgs.nerd-fonts.symbols-only
  ];
}
