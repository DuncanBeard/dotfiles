# Work-only settings (machines where my.email is @microsoft.com; see
# ./common.nix). Imported everywhere; everything here sits behind
# `lib.mkIf config.my.work`, so personal machines are unaffected.
#
# Empty for now: work machines get exactly the personal setup apart from the
# git email. Add divergences below, e.g.
#   home.packages = [ pkgs.azure-cli ];
#   programs.git.settings.credential.helper = "...";
{ config, lib, pkgs, ... }:
{
  config = lib.mkIf config.my.work {
  };
}
