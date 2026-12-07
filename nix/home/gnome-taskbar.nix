# Windows 11-style GNOME for Ubuntu desktops: a bottom taskbar (Dash to Panel)
# instead of the Ubuntu Dock, a Start menu on the Super key (ArcMenu's
# "Windows 11" layout), clipboard history, blur, and Windows' window buttons
# and shortcuts.
#
# Gate: `my.gnomeTaskbar.enable`, set per host in ../flake.nix. Imported by
# ./ubuntu-desktop.nix, so the option only exists on Ubuntu desktops. Separate
# from `my.workTools.enable`: it's about the desktop, not work.
#
# The extensions come from nixpkgs (programs.gnome-shell), into
# ~/.nix-profile/share/gnome-shell/extensions, which GNOME Shell finds through
# XDG_DATA_DIRS (targets.genericLinux's ~/.config/environment.d). GNOME Shell
# only loads new extensions at login, so log out and back in after the first
# `hms` with this on. Copies of the same extensions in
# ~/.local/share/gnome-shell/extensions (Extension Manager, extensions.gnome.org)
# would win over these, so remove them.
#
# Like ./ubuntu-desktop.nix's settings, these are written with dconf on every
# `hms`: changes made in the extensions' preferences to keys set here are
# overwritten, and turning the flag off resets them, which also brings the
# Ubuntu Dock back. enabled-extensions and the custom shortcut list are owned
# here too, so extensions enabled or shortcuts added by hand are dropped on
# the next `hms`; add them below instead.
{ config, lib, pkgs, ... }:
let
  shortcuts = {
    files = { name = "Files"; command = "nautilus --new-window"; binding = "<Super>e"; };
    system-monitor = { name = "System Monitor"; command = "gnome-system-monitor"; binding = "<Primary><Shift>Escape"; };
  };
  shortcutPath = id: "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/${id}/";
in
{
  options.my.gnomeTaskbar.enable = lib.mkEnableOption ''
    Windows 11-style GNOME: Dash to Panel taskbar instead of the Ubuntu Dock,
    ArcMenu Start menu on Super, clipboard history, Blur my Shell, minimize and
    maximize buttons, Super+E and Ctrl+Shift+Esc. Ubuntu desktops; set per host
    in flake.nix'';

  config = lib.mkIf config.my.gnomeTaskbar.enable {
    programs.gnome-shell = {
      enable = true;
      extensions = with pkgs.gnomeExtensions; [
        { package = dash-to-panel; }        # taskbar (bottom; settings below)
        { package = arcmenu; }              # Start menu
        { package = clipboard-indicator; }  # clipboard history in the top-right
        { package = blur-my-shell; }        # blurred panel and overview
      ];
    };

    dconf.settings = {
      # Ubuntu's own extensions (desktop icons, tray icons, Tiling Assistant)
      # are on by default and stay on; only its dock goes, since Dash to Panel
      # replaces it.
      "org/gnome/shell".disabled-extensions = [ "ubuntu-dock@ubuntu.com" ];

      # ArcMenu opens on Super by default (instead of the Activities overview).
      "org/gnome/shell/extensions/arcmenu".menu-layout = "11";

      # Dash to Panel, like Windows' "Never combine taskbar buttons": one
      # button per window, labelled with its title (capped at 80 px, default
      # 160), and a 32 px panel (default 48). panel-size is deprecated but is
      # still the size of any monitor with no entry of its own in panel-sizes,
      # which Dash to Panel keys by monitor ID; resizing a panel in its
      # preferences writes such an entry, which then wins over this.
      "org/gnome/shell/extensions/dash-to-panel" = {
        group-apps = false;
        group-apps-label-max-width = 80;
        panel-size = 32;
      };

      # Window menu plus minimize/maximize/close on the right (GNOME: close only).
      "org/gnome/desktop/wm/preferences".button-layout = "appmenu:minimize,maximize,close";

      # Ubuntu 26.04's defaults already, pinned because the setup relies on
      # them: Alt+Tab cycles windows, not apps (Super+Tab does apps); new
      # windows open centred; no top-left hot corner. Super+D (show desktop)
      # is in Ubuntu's default show-desktop list, so it isn't set here.
      "org/gnome/desktop/wm/keybindings" = {
        switch-windows = [ "<Alt>Tab" ];
        switch-windows-backward = [ "<Shift><Alt>Tab" ];
        switch-applications = [ "<Super>Tab" ];
        switch-applications-backward = [ "<Shift><Super>Tab" ];
      };
      "org/gnome/mutter".center-new-windows = true;
      "org/gnome/desktop/interface".enable-hot-corners = false;

      # Windows shortcuts: Super+E opens Files, Ctrl+Shift+Esc System Monitor.
      "org/gnome/settings-daemon/plugins/media-keys".custom-keybindings =
        map shortcutPath (lib.attrNames shortcuts);
    } // lib.mapAttrs' (id: s: lib.nameValuePair
      (lib.removePrefix "/" (lib.removeSuffix "/" (shortcutPath id))) s) shortcuts;
  };
}
