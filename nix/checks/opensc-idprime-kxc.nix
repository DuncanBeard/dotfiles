# The IDPrime 930 kxc key-slot fix (../third_party/opensc) is in the OpenSC
# the Intune laptop loads.
#   opensc:     the package to test; flake.nix passes the host's (overlaid) one.
#               Stock nixpkgs OpenSC fails the first test.
#   hostModule: the PKCS#11 module the host registers with p11-kit and NSS
#               (home/intune.nix); must come from that same package.
{ runCommand, opensc, hostModule }:
runCommand "check-opensc-idprime-kxc" { } ''
  f=${opensc.src}/src/libopensc/card-idprime.c
  if ! grep -qF 'memcmp(&start[4], "kxc", 3) == 0 ? 0x10 : 0x11' "$f"; then
    echo "FAIL: ${opensc.name} uses key slot 0x11 + 2n for every IDPrime 930 certificate"
    exit 1
  fi
  echo "ok: ${opensc.name} uses key slot 0x10 + 2n for kxc certificates"

  if [ "${hostModule}" != "${opensc}/lib/pkcs11/opensc-pkcs11.so" ]; then
    echo "FAIL: the host's PKCS#11 module is ${hostModule}, not ${opensc.name}'s"
    exit 1
  fi
  echo "ok: the host registers ${opensc.name}"
  touch $out
''
