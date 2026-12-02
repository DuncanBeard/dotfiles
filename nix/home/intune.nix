# Intune enrollment for Ubuntu work laptops: Microsoft Edge, Company Portal
# (intune-portal + microsoft-identity-broker) and smart card sign-in to Entra
# (pcscd + CCID + OpenSC, registered in the NSS database Edge reads).
#
# Gate: `my.intune.enable`, set only on named hosts in ../flake.nix. It's
# separate from `my.work`, so WSL on an already-enrolled Windows box (or any
# other work login) never gets it.
#
# Home Manager can't touch apt or systemd, so this just installs
# `intune-setup`. Run it once per machine (it uses sudo and is safe to re-run):
#   intune-setup            # install everything, then offer to open Company Portal
#   intune-setup --no-enroll
{ config, lib, pkgs, ... }:
let
  cfg = config.my.intune;

  # Microsoft's apt signing key (BC52 8686 B50D 79E3 39D3 721C EB3E 94AD BE12 29CF),
  # pinned here rather than piped from curl at setup time.
  microsoftKey = pkgs.fetchurl {
    url = "https://packages.microsoft.com/keys/microsoft.asc";
    sha256 = "1ip384wxji0nxvm61kqas1dfjqn2g0j2fxm2mflq458sb5fw1a9g";
  };

  intune-setup = pkgs.writeShellApplication {
    name = "intune-setup";
    # Everything else (apt, systemctl, modutil, ...) must be the distro's.
    runtimeInputs = [ ];
    text = builtins.replaceStrings [ "@microsoftKey@" ] [ "${microsoftKey}" ]
      (builtins.readFile ./intune/intune-setup.sh);
  };
in
{
  options.my.intune.enable = lib.mkEnableOption ''
    Intune enrollment tooling (Edge, Company Portal, smart card sign-in) via
    the `intune-setup` command. Ubuntu desktops only; set per host in flake.nix'';

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.my.work;
      message = "my.intune.enable is for work machines; set my.work too.";
    }];
    home.packages = [ intune-setup ];
  };
}
