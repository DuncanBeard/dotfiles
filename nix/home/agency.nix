# Agency (Microsoft's internal agent CLI), for work logins: every `my.work`
# login (WSL included) and the `my.workTools.enable` laptops.
#
# Not packaged in Nix: Microsoft's PathInstaller puts it in
# ~/.config/agency/<version>, points ~/.config/agency/CurrentVersion at it
# and updates it itself. Home Manager only:
#  - puts CurrentVersion on PATH (the installer tries to edit ~/.zshrc, which
#    is read-only here, so it warns; ignore that), and
#  - installs it on `hms` if it's missing, via `agency-install` (the same
#    steps as https://aka.ms/InstallTool.sh). Run `agency-install` yourself to
#    reinstall. A failed install only warns; `hms` carries on.
#
# WSL with Global Secure Access: aka.ms and the installer's config service
# (ecs.office.com, config.edge.skype.com) resolve to 6.6.x.x addresses that
# only Windows can reach, so the install times out. See the README.
{ config, lib, pkgs, ... }:
let
  enable = config.my.work || config.my.workTools.enable;

  dir = "${config.home.homeDirectory}/.config/agency/CurrentVersion";

  arch = {
    x86_64-linux = "linux-x64";
    aarch64-linux = "linux-arm64";
    x86_64-darwin = "osx-x64";
    aarch64-darwin = "osx-arm64";
  }.${pkgs.stdenv.hostPlatform.system};

  agency-install = pkgs.writeShellApplication {
    name = "agency-install";
    runtimeInputs = with pkgs; [ coreutils curl gnutar gzip unzip ];
    text = ''
      name="PathInstaller-${arch}"
      tmp="$(mktemp -d)"
      trap 'rm -rf "$tmp"' EXIT

      echo "Downloading https://aka.ms/$name ..."
      curl -fsSL --connect-timeout 20 -o "$tmp/pkg" "https://aka.ms/$name"
      mkdir "$tmp/$name"
      case "$name" in
        *osx*) unzip -q "$tmp/pkg" -d "$tmp/$name" ;;
        *)     tar -xzf "$tmp/pkg" -C "$tmp/$name" ;;
      esac
      chmod 755 "$tmp/$name/PathInstaller"
      "$tmp/$name/PathInstaller" Install agency "$@"
    '';
  };
in
{
  config = lib.mkIf enable {
    home.packages = [ agency-install ];

    home.sessionPath = [ dir ];

    home.activation.agency = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ ! -x "${dir}/agency" ]; then
        verboseEcho "Agency not found; running agency-install"
        run ${pkgs.coreutils}/bin/timeout 300 ${agency-install}/bin/agency-install \
          || warnEcho "agency-install failed; run it again later (see home/agency.nix)"
      fi
    '';
  };
}
