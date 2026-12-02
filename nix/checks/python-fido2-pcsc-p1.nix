# The python-fido2 PC/SC fix (../third_party/python-fido2) is in what the
# Intune laptop's passkey bridge runs.
#   python3: the host's Python (its pkgs.python3, so its overlaid fido2).
#            With stock nixpkgs python-fido2 the first test fails.
#   bridge:  the host's fido2-hid-bridge (home/fido-bridge.nix); must load that
#            same fido2.
# No card needed: a mock connection answers like the IDEMIA badge (6A86 to
# NFCCTAP_MSG with P1=0x80, success with P1=0x00).
{ runCommand, python3, bridge }:
let
  inherit (python3.pkgs) fido2;
  env = python3.withPackages (ps: [ ps.fido2 ps.pyscard ]);
in
runCommand "check-python-fido2-pcsc-p1" { } ''
  ${env}/bin/python - <<'EOF'
  import sys
  from unittest import mock
  from fido2.hid import CAPABILITY
  from fido2.pcsc import CtapPcscDevice

  conn = mock.Mock()
  conn.transmit.side_effect = [
      (b"U2F_V2", 0x90, 0x00),  # SELECT FIDO applet
      (b"", 0x6A, 0x86),        # GET_INFO, P1=0x80: wrong P1/P2
      (b"", 0x90, 0x00),        # GET_INFO, P1=0x00
  ]
  dev = CtapPcscDevice(conn, "IDEMIA-like")
  if CAPABILITY.CBOR not in dev.capabilities:
      sys.exit("FAIL: ${fido2.name} treats a card that rejects NFCCTAP_MSG P1=0x80 as U2F-only")
  print("ok: ${fido2.name} retries NFCCTAP_MSG with P1=0x00 and sees CTAP2")
  EOF

  if ! grep -qF '${fido2}' ${bridge}/bin/.fido2-hid-bridge-wrapped; then
    echo "FAIL: ${bridge.name} doesn't load ${fido2}"
    exit 1
  fi
  echo "ok: ${bridge.name} loads it"
  touch $out
''
