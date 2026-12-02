# FIDO2 passkeys on smart cards (e.g. the IDEMIA FIDO badge) for browsers.
#
# Chromium/Edge and Firefox on Linux only talk to security keys over USB HID;
# a FIDO card in a contact or NFC reader is PC/SC and invisible to them.
# fido2-hid-bridge creates a virtual USB FIDO key through /dev/uhid and relays
# CTAP to the first PC/SC card with a FIDO applet. Cards without one (the
# Gemalto certificate badge) are skipped. Browsers see a security key with the
# card's own AAGUID; Company Portal's sign-in window has no WebAuthn at all,
# so this is for web sign-ins only.
#
# python-fido2 is patched: it probes CTAP2 with NFCCTAP_MSG P1=0x80, which the
# IDEMIA badge rejects (6A86), and then treats the card as U2F-only.
#
# Part of the Intune setup: imported by ./intune.nix, on with
# `my.intune.enable`.
#
# Two halves, like the rest of it:
#  - User (here, applied by `hms`): the bridge, as a systemd user service.
#  - System (needs root): `intune-setup` loads the uhid module (now and at
#    boot) and lets the logged-in user open /dev/uhid.
# The virtual key's /dev/hidraw* needs nothing extra: systemd's 60-fido-id
# rules tag it as a security token and uaccess gives the seat user access.
{ config, lib, pkgs, ... }:
let
  py = pkgs.python3Packages;

  uhid = py.buildPythonPackage rec {
    pname = "uhid";
    version = "0.0.1";
    format = "wheel";
    src = pkgs.fetchurl {
      url = "https://files.pythonhosted.org/packages/py3/u/uhid/uhid-${version}-py3-none-any.whl";
      sha256 = "c4cf5cbe6ab5a57ae4a21e2f79558a7a7af80c518903819fb00b370abc5c6d06";
    };
    pythonImportsCheck = [ "uhid" ];
  };

  fido2 = py.fido2.overridePythonAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./fido-bridge/python-fido2-pcsc-p1-fallback.patch ];
    doCheck = false;  # upstream's suite; the patch is exercised by the bridge
  });

  fido2-hid-bridge = py.buildPythonApplication {
    pname = "fido2-hid-bridge";
    version = "0.1.0-unstable-2026-06-29";
    pyproject = true;
    src = pkgs.fetchFromGitHub {
      owner = "BryanJacobs";
      repo = "fido2-hid-bridge";
      rev = "1f3cad668a37105ea7db484f2f15af88617fa5a7";
      hash = "sha256-DWxnMhGEfH/hDriFKZB3j4tImPUvKq2npG1ulf/Q2wo=";
    };
    build-system = [ py.poetry-core ];
    dependencies = [ uhid fido2 py.pyscard ];
    # Only used to build upstream's PyInstaller bundle.
    pythonRemoveDeps = [ "pyinstaller" ];
    pythonRelaxDeps = [ "pyscard" ];
    pythonImportsCheck = [ "fido2_hid_bridge.ctap_hid_device" ];
    # Keep the traffic out of the journal: upstream force-enables python-fido2's
    # APDU trace logger, and uhid logs every HID packet at INFO, so RP IDs,
    # credential IDs and user handles would be logged. Warnings only, unless
    # run with --debug.
    postPatch = ''
      substituteInPlace fido2_hid_bridge/ctap_hid_device.py \
        --replace-fail 'fido2.pcsc.logger.disabled = False' 'fido2.pcsc.logger.disabled = True'
      substituteInPlace fido2_hid_bridge/bridge.py \
        --replace-fail 'default=logging.INFO' 'default=logging.WARNING'
    '';
  };
in
{
  config = lib.mkIf config.my.intune.enable {
    # fido2-hid-bridge for `--debug`; fido2-token -L / -I to check the card.
    home.packages = [ fido2-hid-bridge pkgs.libfido2 ];

    systemd.user.services.fido2-hid-bridge = {
      Unit = {
        Description = "Virtual USB FIDO key relaying to PC/SC smart cards";
        Documentation = [ "https://github.com/BryanJacobs/fido2-hid-bridge" ];
      };
      Service = {
        # Skip quietly (not fail) until intune-setup has run.
        ExecCondition = "${pkgs.coreutils}/bin/test -w /dev/uhid";
        ExecStart = "${fido2-hid-bridge}/bin/fido2-hid-bridge";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
