# OpenSC from github.com/DuncanBeard/OpenSC, branch
# idprime-930-kxc-keyref-0.27.1: upstream 0.27.1 plus one commit fixing
# Gemalto IDPrime 930 badges.
#
# Each IDPrime 930 key container has two key slots: key exchange (kxcNN
# certificates) at 0x10 + 2n and signature (kscNN) at 0x11 + 2n. Upstream
# (0.27.1, and master as of 2026-12) always uses 0x11 + 2n. Microsoft badges
# hold a kxc00 certificate, so the card answers every signature with 6A88
# ("referenced data not found"), the TLS client-auth handshake to
# certauth.login.microsoftonline.com fails, and Entra sign-in loops back to
# the start after the PIN.
#
# nixpkgs' own patches (old.patches) still apply on top. Temporary: see the
# backout reminder in ../../../AGENTS.md.
{ opensc, fetchFromGitHub }:
let
  # The fork branch is upstream's tag plus the fix. Rebase it before following
  # a nixpkgs bump, rather than silently building an older OpenSC.
  base = "0.27.1";
in
if opensc.version != base then
  throw ''
    nixpkgs now has OpenSC ${opensc.version}, but the overlay's fork
    (DuncanBeard/OpenSC idprime-930-kxc-keyref-${base}) is based on ${base}.
    If ${opensc.version} has the IDPrime 930 kxc fix, back the overlay out (AGENTS.md);
    otherwise rebase the fix onto ${opensc.version}, push it as a new branch, and update
    nix/third_party/opensc/default.nix.''
else
  opensc.overrideAttrs (old: {
    # Shows in the store path, so the fork build is easy to spot.
    version = "${base}-idprime-kxc";
    src = fetchFromGitHub {
      owner = "DuncanBeard";
      repo = "OpenSC";
      rev = "61caf30de858feaf58aeb22fa4687b206723dd44";
      hash = "sha256-jqUy8etEoT/GF9+27Mhc2cx8PayQtGUvQqnPkyXZrHc=";
    };
  })
