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
#    the logged-in user /dev/uhid for the passkey bridge.
#    Run it once per machine; it's safe to re-run.
#  - User (here, applied by `hms`): a patched OpenSC (see below), registered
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

  # OpenSC with a fix for Gemalto IDPrime 930 badges. Each key container has
  # two key slots, key exchange (kxcNN certificates) at 0x10 + 2n and signature
  # (kscNN) at 0x11 + 2n, but OpenSC (0.27, and master as of 2026-12) always
  # uses 0x11. Microsoft badges hold a kxc00 certificate, so the card answers
  # the signature with 6A88 ("referenced data not found"), the TLS client-auth
  # handshake to certauth.login.microsoftonline.com fails, and sign-in loops
  # back to the start after the PIN.
  #
  # Nix-built, but it loads fine into Ubuntu processes: it needs glibc <= 2.38
  # and OpenSSL 3.0 symbols, and its pcsclite client talks to Ubuntu's pcscd.
  opensc = pkgs.opensc.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./intune/opensc-idprime-930-kxc.patch ];
  });
  # A fixed path for NSS, whose module list stores the library path.
  openscModule = "${home}/.local/lib/pkcs11/opensc-pkcs11.so";

  intune-setup = pkgs.writeShellApplication {
    name = "intune-setup";
    # opensc-tool for the reader check. Everything else (apt, systemctl, ...)
    # must be the distro's.
    runtimeInputs = [ opensc ];
    text = builtins.replaceStrings [ "@microsoftKey@" ] [ "${microsoftKey}" ]
      (builtins.readFile ./intune/intune-setup.sh);
  };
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
