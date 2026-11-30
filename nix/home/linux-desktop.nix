# Linux machines with a screen: Ghostty, Nerd Fonts, and graphics drivers for
# Nix-built GUI apps. Added in ../flake.nix (work logins on x86_64, i.e. the
# Ubuntu desktop) and by ./steamdeck.nix.
{ pkgs, ... }:
{
  # Ghostty from nixpkgs. The app menu picks it up after logging out and in.
  imports = [ ./ghostty.nix ];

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

  # Graphics drivers for Nix-built GUI apps (Ghostty). Needs a one-time root
  # setup: bootstrap.sh runs it, and if a later `hms` updates the drivers, it
  # prints the command to run again.
  targets.genericLinux.gpu.enable = true;
}
