# Ubuntu desktops (GNOME): ./linux-desktop.nix (Ghostty, Nerd Fonts, GPU
# drivers) plus GNOME settings and dock pins, and the opt-in Windows-style
# taskbar (./gnome-taskbar.nix, `my.gnomeTaskbar.enable`). Not work-specific; the work-only
# dock changes and default browser below sit behind my.work. Added in ../flake.nix (work logins on
# x86_64); add it to a personal Ubuntu desktop's `modules` there too.
{ config, lib, pkgs, ... }:
let
  # Dock pins, by .desktop file name. Only these are touched: anything else
  # pinned or unpinned by hand, and the order, stays as it is. See
  # ./ubuntu-desktop/dock-favorites.sh.
  pin = [
    "com.mitchellh.ghostty.desktop"
  ] ++ lib.optionals config.my.work [
    "microsoft-edge.desktop"            # installed by intune-setup
  ] ++ lib.optionals config.my.workTools.enable [
    "code.desktop"                      # ./work-tools.nix
  ];
  unpin = [
    "snap-store_snap-store.desktop"     # App Center
    "org.gnome.Yelp.desktop"            # Help
  ] ++ lib.optionals config.my.work [
    "firefox_firefox.desktop"
  ];

  dock-favorites = pkgs.writeShellApplication {
    name = "dock-favorites";
    # gsettings and dbus-run-session are the distro's (/usr/bin), so the
    # script sees Ubuntu's schemas and its default dock.
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
    text = builtins.readFile ./ubuntu-desktop/dock-favorites.sh;
  };
in
{
  imports = [ ./linux-desktop.nix ./libinput-config.nix ./gnome-taskbar.nix ];

  # Written with dconf on every hms. Dropping a key here resets it to GNOME's
  # default on the next hms. Changes made in Settings are overwritten.
  dconf.settings = {
    # No pointer acceleration for mice, touchpads or the TrackPoint (GNOME's
    # "pointingstick"). Settings only shows the mouse one ("Mouse
    # Acceleration"). GNOME has no scroll acceleration setting: libinput moves
    # a fixed amount per wheel click.
    # Natural (macOS-style) scrolling on touchpads only; mouse wheels scroll
    # the traditional way. The TrackPoint has no key of its own; it follows
    # the mouse's.
    "org/gnome/desktop/peripherals/mouse" = {
      accel-profile = "flat";
      natural-scroll = false;  # GNOME's default, pinned
    };
    "org/gnome/desktop/peripherals/touchpad" = {
      accel-profile = "flat";
      natural-scroll = true;  # GNOME's default, pinned
      # Click by pressing the pad, not by tapping it.
      tap-to-click = false;
      # Right click: press with two fingers, not in the bottom-right corner.
      # (Ubuntu's default is "default", i.e. the hardware's choice: corners on
      # most clickpads.)
      click-method = "fingers";
    };
    "org/gnome/desktop/peripherals/pointingstick".accel-profile = "flat";
    # Ubuntu's Tiling Assistant: after snapping a window to one side, don't
    # offer the other open windows to fill the rest. Snapping itself stays.
    "org/gnome/shell/extensions/tiling-assistant".enable-tiling-popup = false;
  };

  # Touchpad scrolling at a quarter speed. GNOME has no setting for this, so it
  # goes through libinput-config (./libinput-config.nix) and takes effect at the
  # next login. Touchpad only: mutter reads mouse wheels through a different
  # call, which discrete-scroll-factor would scale.
  # The touchpad speed (Settings, or the dconf `speed` key) scales scrolling too.
  # With the flat profile it is (1 + speed) / 0.9 times libinput's default
  # (1.68x at Settings' current 0.51), and this factor multiplies that. At
  # 0.5, scrolling measured 0.84x the default (wev against libinput
  # debug-events), which still felt unchanged.
  my.libinputConfig.scroll-factor = 0.25;

  # Ghostty scrolls in whole lines. A mouse wheel click is 3 lines by default,
  # which jumps; make it 1. Touchpads ("precision") keep the default.
  # macOS keeps Ghostty's defaults (./ghostty.nix is shared).
  programs.ghostty.settings.mouse-scroll-multiplier = "precision:1,discrete:1";

  # Re-applied on every hms, so hand-pinning an app unpinned here (or the
  # reverse) only lasts until the next one.
  home.activation.dockFavorites = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${dock-favorites}/bin/dock-favorites ${lib.escapeShellArgs
      (map (a: "+${a}") pin ++ map (a: "-${a}") unpin)}
  '';

  # Work: Edge (installed by intune-setup) is the default browser, as in
  # Settings > Apps > Default Apps. `gio mime` writes the same user defaults
  # to ~/.config/mimeapps.list, which beat Ubuntu's Firefox defaults; other
  # associations in it stay. (HM's xdg.mimeApps would own the whole file,
  # read-only.) The types are xdg-settings' for GNOME. Re-applied on every
  # hms, like the dock pins; skipped until Edge is installed.
  home.activation.defaultBrowser = lib.mkIf config.my.work
    (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -e /usr/share/applications/microsoft-edge.desktop ] && [ -x /usr/bin/gio ]; then
        for t in text/html application/xhtml+xml x-scheme-handler/http \
                 x-scheme-handler/https x-scheme-handler/about x-scheme-handler/unknown; do
          # Distro dirs only (see dock-favorites.sh); gio just needs to find Edge.
          run ${pkgs.coreutils}/bin/env XDG_DATA_DIRS=/usr/local/share:/usr/share \
            GIO_USE_VFS=local /usr/bin/gio mime "$t" microsoft-edge.desktop >/dev/null
        done
      else
        verboseEcho "Edge isn't installed yet (intune-setup); default browser unchanged"
      fi
    '');
}
