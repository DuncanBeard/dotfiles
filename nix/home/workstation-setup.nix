# `workstation-setup`: the root half of ./work-tools.nix (Docker daemon), of
# my.localLLM (Lemonade Server) and of my.energyCounters (RAPL access), for
# Ubuntu. Like `intune-setup`
# (./intune.nix): Home Manager installs the command, you run it once per
# machine (sudo), and re-running is safe. Installed when either flag is on;
# each flag adds its own steps.
{ config, lib, pkgs, ... }:
let
  docker = config.my.workTools.enable;
  lemonade = config.my.localLLM.enable;
  rapl = config.my.energyCounters.enable;

  # Lemonade's Launchpad PPA key, pinned in this repo rather than fetched from
  # a keyserver at setup time. The build fails if the file holds anything but
  # this key.
  lemonadeFingerprint = "881CF4B40B0BFA288D6776E83BF36CFA0BD50AEC";
  lemonadeKey = pkgs.runCommand "lemonade-ppa-keyring.gpg"
    { nativeBuildInputs = [ pkgs.gnupg ]; } ''
      export GNUPGHOME="$(mktemp -d)"
      fprs="$(gpg --show-keys --with-colons ${./workstation-setup/lemonade-ppa.asc} \
        | awk -F: '$1 == "fpr" { print $10 }')"
      [ "$fprs" = "${lemonadeFingerprint}" ] \
        || { echo "lemonade-ppa.asc: expected only ${lemonadeFingerprint}, got: $fprs" >&2; exit 1; }
      gpg --dearmor < ${./workstation-setup/lemonade-ppa.asc} > $out
    '';

  workstation-setup = pkgs.writeShellApplication {
    name = "workstation-setup";
    # jq for Lemonade's config. Everything else (apt, systemctl, ...) must be
    # the distro's.
    runtimeInputs = [ pkgs.jq ];
    text = builtins.replaceStrings
      [ "@docker@" "@lemonade@" "@rapl@" "@lemonadeKey@" ]
      [ (if docker then "1" else "0") (if lemonade then "1" else "0")
        (if rapl then "1" else "0") "${lemonadeKey}" ]
      (builtins.readFile ./workstation-setup/workstation-setup.sh);
  };
in
{
  options.my.localLLM.enable = lib.mkEnableOption ''
    local LLMs: Lemonade Server (http://localhost:13305), installed from its
    PPA by `workstation-setup`. Ubuntu only; set per host in flake.nix'';

  options.my.energyCounters.enable = lib.mkEnableOption ''
    read access to the CPU's RAPL energy counters (powercap energy_uj) for
    the `rapl` group, set up by `workstation-setup`: for power/energy
    benchmarking without root. Root-only by default because of PLATYPUS
    (CVE-2020-8694/8695). Ubuntu only; set per host in flake.nix'';

  config = lib.mkIf (docker || lemonade || rapl) {
    home.packages = [ workstation-setup ];
  };
}
