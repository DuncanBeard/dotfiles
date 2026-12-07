# The touchscreen scroll patch (../third_party/ghostty) is in the Ghostty the
# Ubuntu desktops run.
#   ghostty:     the package to test; flake.nix passes the host's (overlaid) one.
#                Stock nixpkgs Ghostty fails the first test.
#   hostGhostty: what the host installs (programs.ghostty.package: nixGL and
#                cleanChildEnv wrappers around Ghostty); must wrap that same
#                package.
{ runCommand, closureInfo, ghostty, hostGhostty }:
runCommand "check-ghostty-touch-scroll" { } ''
  if ! printf '%s\n' ${toString (ghostty.patches or [ ])} | grep -q touchscreen-scroll; then
    echo "FAIL: ${ghostty.name} doesn't have the touchscreen scroll patch"
    exit 1
  fi
  echo "ok: ${ghostty.name} has the touchscreen scroll patch"

  if ! grep -qxF '${ghostty}' ${closureInfo { rootPaths = [ hostGhostty ]; }}/store-paths; then
    echo "FAIL: the host's Ghostty (${hostGhostty}) doesn't wrap ${ghostty.name}"
    exit 1
  fi
  echo "ok: the host runs ${ghostty.name}"
  touch $out
''
