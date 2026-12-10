# Work-only settings (my.work, set per username in ../flake.nix). Imported
# everywhere; everything here sits behind
# `lib.mkIf config.my.work`, so personal machines are unaffected.
#
# Work machines get the personal setup plus the git email and the GitHub work
# account below. Work laptops' tools (az, kubectl, VS Code, ...) are in
# ./work-tools.nix, behind their own per-host flag; Agency (every work
# login) is in ./agency.nix. Add divergences for every work login below.
{ config, lib, pkgs, ... }:
let
  # GitHub work account, an Enterprise Managed User (EMU). Its repos 404 for
  # the personal account, which stays gh's active account and so git's for
  # the rest of github.com. For `owners`, git gets the work account's token
  # from gh instead, whichever account is active. Add the enterprise's orgs
  # to `owners`. Sign-in: "GitHub work account" in ../README.md.
  emu = {
    user = "duncanbeard_microsoft";
    owners = [ "duncanbeard_microsoft" ];
  };

  # Git credential helper: answers `get` with that account's token from gh's
  # keyring. store/erase are no-ops; gh owns the token.
  ghEmuCredential = pkgs.writeShellScript "git-credential-gh-${emu.user}" ''
    [ "$1" = get ] || exit 0
    if token=$(${config.programs.gh.package}/bin/gh auth token --hostname github.com --user ${emu.user}); then
      printf 'username=%s\npassword=%s\n' ${emu.user} "$token"
    else
      echo "git: sign in to gh as ${emu.user}: gh auth login --hostname github.com --git-protocol https --web, then gh auth switch --hostname github.com --user DuncanBeard" >&2
    fi
  '';
in
{
  config = lib.mkIf config.my.work {
    # https://github.com/<owner>/... only. The "" drops gh's github.com-wide
    # helper (the active account), which would otherwise answer first.
    programs.git.settings.credential = lib.genAttrs
      (map (owner: "https://github.com/${owner}") emu.owners)
      (_: { helper = [ "" "${ghEmuCredential}" ]; });
  };
}
