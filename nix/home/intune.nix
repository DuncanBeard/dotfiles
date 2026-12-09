# Intune enrollment for Ubuntu work laptops: Microsoft Edge, Company Portal
# (intune-portal + microsoft-identity-broker) and smart card sign-in to Entra.
#
# Gate: `my.intune.enable`, set only on named hosts in ../flake.nix. It's
# separate from `my.work`, so WSL on an already-enrolled Windows box (or any
# other work login) never gets it.
#
# Two halves:
#  - System (needs root, so not Home Manager): `intune-setup` adds Microsoft's
#    apt repos and installs Edge, Company Portal, pcscd and the CCID driver,
#    sets the PAM password policy Intune's compliance check reads, and gives
#    the logged-in user /dev/uhid for the passkey bridge. On Hyper-V VMs it
#    also installs usbip-smartcard.service, which attaches the smart card
#    readers the host shares (./intune/usbip-smartcard.sh). It ends by checking
#    that eng.ms isn't behind "VPN REQUIRED". There's nothing to install for
#    Azure VPN: the Linux client retired on 2026-08-31, so a VM uses the
#    Windows host's MSFT-AzVPN-Manual (see the Azure VPN step).
#    Run it once per machine; it's safe to re-run.
#  - User (here, applied by `hms`): a fixed OpenSC (see below), registered
#    with p11-kit for the broker/Company Portal and with NSS for Edge; and
#    fido2-hid-bridge (./fido-bridge.nix), so Edge can use passkeys on FIDO
#    smart cards.
#
# New machine: hms, intune-setup, reboot, then open Company Portal and sign in
# with the badge.
{ config, lib, pkgs, ... }:
let
  cfg = config.my.intune;
  home = config.home.homeDirectory;

  # Microsoft's apt signing keys, pinned here rather than piped from curl at
  # setup time. Repos differ: Edge and Ubuntu <= 24.04 use the 2015 key,
  # Ubuntu 26.04 the 2025 one. One combined keyring covers all of them.
  microsoftKeys = {
    # BC52 8686 B50D 79E3 39D3  721C EB3E 94AD BE12 29CF
    "microsoft.asc" = "1ip384wxji0nxvm61kqas1dfjqn2g0j2fxm2mflq458sb5fw1a9g";
    # AA86 F75E 427A 19DD 3334  6403 EE4D 7792 F748 182B
    "microsoft-2025.asc" = "1l9xdghpcnpgmbbn5hv4v6lh59ccqnbszsid4f2g0sfrjkaj8lnl";
  };
  microsoftKey = pkgs.runCommand "microsoft-apt-keyring.gpg"
    { nativeBuildInputs = [ pkgs.gnupg ]; } ''
      ${lib.concatStrings (lib.mapAttrsToList (name: sha256: ''
        gpg --dearmor < ${pkgs.fetchurl {
          url = "https://packages.microsoft.com/keys/${name}"; inherit sha256;
        }} >> $out
      '') microsoftKeys)}
    '';

  # OpenSC with a fix for Gemalto IDPrime 930 badges (sign-in looped back to
  # the start after the PIN): ../overlay.nix builds it from Duncan's fork, see
  # ../third_party/opensc.
  #
  # Nix-built, but it loads fine into Ubuntu processes: it needs glibc <= 2.38
  # and OpenSSL 3.0 symbols, and its pcsclite client talks to Ubuntu's pcscd.
  opensc = pkgs.opensc;
  # A fixed path for NSS, whose module list stores the library path.
  openscModule = "${home}/.local/lib/pkcs11/opensc-pkcs11.so";

  intune-setup = pkgs.writeShellApplication {
    name = "intune-setup";
    # opensc-tool for the reader check. Everything else (apt, systemctl, ...)
    # must be the distro's.
    runtimeInputs = [ opensc ];
    text = builtins.replaceStrings
      [ "@microsoftKey@" "@usbipSmartcard@" ]
      [ "${microsoftKey}" "${usbipSmartcard}" ]
      (builtins.readFile ./intune/intune-setup.sh);
  };

  # Hyper-V VMs: the service script that attaches the host's smart card
  # readers over USB/IP. intune-setup copies it to /usr/local/libexec, so the
  # root service never runs from the Nix store (or a path the user owns); it
  # runs on the distro's bash and usbip. Shellchecked here, since
  # writeShellApplication would point it at Nix's bash.
  usbipSmartcard = pkgs.runCommand "usbip-smartcard"
    { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
      shellcheck ${./intune/usbip-smartcard.sh}
      install -m 755 ${./intune/usbip-smartcard.sh} $out
    '';
in
{
  imports = [ ./fido-bridge.nix ];

  options.my.intune.enable = lib.mkEnableOption ''
    Intune enrollment tooling (Edge, Company Portal, smart card sign-in) via
    the `intune-setup` command. Ubuntu desktops only; set per host in flake.nix'';

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = config.my.work;
      message = "my.intune.enable is for work machines; set my.work too.";
    }];

    home.packages = [ intune-setup ];

    home.file.".local/lib/pkcs11/opensc-pkcs11.so".source =
      "${opensc}/lib/pkcs11/opensc-pkcs11.so";

    # The identity broker and Company Portal find smart cards through p11-kit.
    # A user module with the same name as the distro's
    # (/usr/share/p11-kit/modules/opensc-pkcs11.module) replaces it.
    # Restart the broker to pick up a change:
    #   pkill -f '^/opt/microsoft/identity-broker/bin/microsoft-identity-broker$'
    xdg.configFile."pkcs11/modules/opensc-pkcs11.module".text = ''
      module: ${openscModule}
    '';

    # Edge reads smart cards from the NSS database in ~/.pki/nssdb. Register the
    # same OpenSC there (replacing any other path, e.g. the distro's). Restart
    # Edge to pick it up.
    home.activation.nssOpenSC = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      nssdb="sql:${home}/.pki/nssdb"
      modutil=${pkgs.nss.tools}/bin/modutil
      if [ ! -e "${home}/.pki/nssdb/cert9.db" ]; then
        run mkdir -p "${home}/.pki/nssdb"
        run ${pkgs.nss.tools}/bin/certutil -N -d "$nssdb" --empty-password
      fi
      current="$($modutil -dbdir "$nssdb" -list OpenSC 2>/dev/null \
        | sed -n 's/^Library file: //p' || true)"
      if [ "$current" != "${openscModule}" ]; then
        if [ -n "$current" ]; then
          run $modutil -dbdir "$nssdb" -delete OpenSC -force >/dev/null
        fi
        run $modutil -dbdir "$nssdb" -add OpenSC -libfile "${openscModule}" -force >/dev/null
        verboseEcho "Registered OpenSC in ~/.pki/nssdb; restart Edge to use it"
      fi
    '';
  };
}
