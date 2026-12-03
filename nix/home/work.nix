# Work-only settings (my.work, set per username in ../flake.nix). Imported
# everywhere; everything here sits behind
# `lib.mkIf config.my.work`, so personal machines are unaffected.
#
# Empty for now: work machines get exactly the personal setup apart from the
# git email. Work laptops' tools (az, kubectl, VS Code, ...) are in
# ./work-tools.nix, behind their own per-host flag; Agency (every work
# login) is in ./agency.nix. Add divergences for every
# work login below, e.g.
#   programs.git.settings.credential.helper = "...";
{ config, lib, pkgs, ... }:
{
  config = lib.mkIf config.my.work {
  };
}
