# libinput settings that GNOME has no setting for (touchpad scroll speed),
# via libinput-config (../third_party/libinput-config). Imported by
# ./ubuntu-desktop.nix; set in my.libinputConfig there.
#
# A systemd drop-in for GNOME Shell's user unit (org.gnome.Shell@.service)
# LD_PRELOADs the library into GNOME Shell only. It sets nothing in /etc and
# needs no root. The library removes LD_PRELOAD again, so apps started from the
# shell don't get it.
#
# Takes effect at the next login: GNOME Shell reads the settings once, at
# startup, and can't be restarted under Wayland without logging out.
#
# If GNOME Shell ever fails to start because of it, switch to a text console
# (Ctrl+Alt+F3), log in, delete
# ~/.config/systemd/user/org.gnome.Shell@.service.d/libinput-config.conf, and
# log in again. Then drop my.libinputConfig so the next hms doesn't restore it.
# To check that it loaded:
# journalctl --user -b -u 'org.gnome.Shell@*' | grep libinput-config
{ config, lib, pkgs, ... }:
let
  cfg = config.my.libinputConfig;

  configFile = pkgs.writeText "libinput.conf" (lib.concatStrings
    (lib.mapAttrsToList (k: v: "${k}=${toString v}\n") cfg));
  libinput-config = pkgs.callPackage ../third_party/libinput-config { inherit configFile; };
in
{
  options.my.libinputConfig = lib.mkOption {
    type = with lib.types; attrsOf (oneOf [ str int float ]);
    default = { };
    example = { scroll-factor = 0.5; };
    description = ''
      libinput-config settings (key = value, as in its /etc/libinput.conf),
      applied to GNOME Shell. Empty: not installed. Keys are listed at
      https://gitlab.com/warningnonpotablewater/libinput-config#how-to-use'';
  };

  config = lib.mkIf (cfg != { }) {
    xdg.configFile."systemd/user/org.gnome.Shell@.service.d/libinput-config.conf".text = ''
      [Service]
      Environment=LD_PRELOAD=${libinput-config}/lib/libinput-config.so
    '';
  };
}
