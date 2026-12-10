# python-fido2 from github.com/DuncanBeard/python-fido2, branch
# pcsc-p1-fallback-2.2.1: upstream 2.2.1 plus one commit, for the passkey
# bridge (../../home/fido-bridge.nix).
#
# CtapPcscDevice sends NFCCTAP_MSG with P1=0x80; the IDEMIA FIDO badge rejects
# that with 6A86 but answers P1=0x00. Without the fix the bridge's GET_INFO
# probe fails and the card is treated as U2F-only, so Edge can't use the
# passkey. The fork retries with P1=0x00 on 6A86 only, and adds regression
# tests that nixpkgs' pytest run (doCheck) picks up.
#
# Built from the git tag rather than nixpkgs' PyPI sdist; same poetry-core
# build. Temporary: see the backout reminder in ../../../AGENTS.md.
{ fido2, fetchFromGitHub }:
let
  # The fork branch is upstream's tag plus the fix. Rebase it before following
  # a nixpkgs bump, rather than silently building an older python-fido2.
  base = "2.2.1";
in
if fido2.version != base then
  throw ''
    nixpkgs now has python-fido2 ${fido2.version}, but the overlay's fork
    (DuncanBeard/python-fido2 pcsc-p1-fallback-${base}) is based on ${base}.
    If ${fido2.version} has the PC/SC P1=0x00 fallback, back the overlay out (AGENTS.md);
    otherwise rebase the fix onto ${fido2.version}, push it as a new branch, and update
    nix/third_party/python-fido2/default.nix.''
else
  fido2.overridePythonAttrs (old: {
    # version stays ${base}: the Python builder checks it against the wheel's
    # metadata. The fork shows in `src` (and the flake check).
    src = fetchFromGitHub {
      owner = "DuncanBeard";
      repo = "python-fido2";
      rev = "74ae63ce846066564b1b101957a7b927641fe217";
      hash = "sha256-8tORodoAptG/N2/91hoIRfJ2lQXeeTH/Y/+qsLP++co=";
    };
  })
