# intune-setup: system packages and smart card setup for Intune on Ubuntu.
# Installed by ../intune.nix; @microsoftKey@ is substituted with a Nix store path.
# Idempotent: re-running only fills in what's missing.

usage() {
  cat <<EOF
Usage: intune-setup [--no-enroll]

Installs Microsoft Edge, Intune Company Portal and smart card support
(pcscd, libccid, OpenSC), registers OpenSC with Edge's NSS database, then
offers to open Company Portal to enroll this device.

  --no-enroll   set everything up but don't open Company Portal
EOF
}

ENROLL=1
while [ $# -gt 0 ]; do
  case "$1" in
    --no-enroll) ENROLL=0;;
    -h|--help) usage; exit 0;;
    *) usage >&2; exit 2;;
  esac
  shift
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --------------------------------------------------------------- guards
# Belt and braces on top of the my.intune.enable gate in flake.nix.
[ "$(id -u)" != 0 ] || die "run as your user, not root (it uses sudo itself)"
if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
  die "this is WSL: the Windows host is the enrolled device"
fi
# shellcheck source=/dev/null
. /etc/os-release
[ "${ID:-}" = ubuntu ] || die "Intune on Linux supports Ubuntu only (this is ${ID:-unknown})"
[ "$(dpkg --print-architecture)" = amd64 ] || die "Intune on Linux is amd64 only"

MS_REPO="https://packages.microsoft.com/ubuntu/${VERSION_ID}/prod"
curl -fsS -o /dev/null "$MS_REPO/dists/$VERSION_CODENAME/Release" \
  || die "Microsoft has no repo for Ubuntu $VERSION_ID ($VERSION_CODENAME) yet: $MS_REPO"

step "sudo"
sudo -v

# ------------------------------------------------------------ apt repos
step "Microsoft apt repos"
sudo install -D -o root -g root -m 644 "@microsoftKey@" /etc/apt/keyrings/microsoft.asc

write_root() {  # write_root PATH: stdin -> PATH, only if it changed
  local tmp; tmp="$(mktemp)"; cat >"$tmp"
  if ! sudo cmp -s "$tmp" "$1" 2>/dev/null; then
    sudo install -o root -g root -m 644 "$tmp" "$1"; info "wrote $1"
  fi
  rm -f "$tmp"
}

write_root /etc/apt/sources.list.d/microsoft-prod.sources <<EOF
Types: deb
URIs: $MS_REPO
Suites: $VERSION_CODENAME
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/microsoft.asc
EOF

write_root /etc/apt/sources.list.d/microsoft-edge.sources <<EOF
Types: deb
URIs: https://packages.microsoft.com/repos/edge
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/microsoft.asc
EOF

# Stop Edge's package from adding its own microsoft-edge.list, which would
# clash with the source above ("Conflicting values set for option Signed-By").
write_root /etc/default/microsoft-edge <<EOF
repo_add_once="false"
repo_reenable_on_distupgrade="false"
EOF
if [ -e /etc/apt/sources.list.d/microsoft-edge.list ]; then
  sudo rm -f /etc/apt/sources.list.d/microsoft-edge.list
  info "removed Edge's own microsoft-edge.list"
fi

# ------------------------------------------------------------- packages
step "Packages"
sudo apt-get update
sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
  microsoft-edge-stable \
  intune-portal \
  pcscd libccid pcsc-tools \
  opensc libnss3-tools

# ---------------------------------------------------------- smart cards
step "pcscd"
sudo systemctl enable --now pcscd.socket
info "readers:"
if command -v pcsc_scan >/dev/null; then
  timeout 3 pcsc_scan -r 2>/dev/null | sed 's/^/      /' || true
fi

step "OpenSC in Edge's NSS database (~/.pki/nssdb)"
OPENSC=""
for f in /usr/lib/x86_64-linux-gnu/opensc-pkcs11.so \
         /usr/lib/x86_64-linux-gnu/pkcs11/opensc-pkcs11.so; do
  [ -e "$f" ] && { OPENSC="$f"; break; }
done
[ -n "$OPENSC" ] || die "opensc-pkcs11.so not found"

NSSDB="sql:$HOME/.pki/nssdb"
if [ ! -e "$HOME/.pki/nssdb/cert9.db" ]; then
  mkdir -p "$HOME/.pki/nssdb"
  certutil -N -d "$NSSDB" --empty-password
  info "created $HOME/.pki/nssdb"
fi
if modutil -dbdir "$NSSDB" -list 2>/dev/null | grep -q 'OpenSC'; then
  info "OpenSC already registered"
else
  # -force: skip modutil's "close your browser" prompt. Restart Edge after.
  modutil -dbdir "$NSSDB" -add OpenSC -libfile "$OPENSC" -force
  info "registered $OPENSC (restart Edge if it's open)"
fi

# ------------------------------------------------------------- enroll
step "Done"
if [ "$ENROLL" = 0 ]; then
  info "open Company Portal (intune-portal) when you're ready to enroll"
  exit 0
fi
printf '    Open Company Portal now to enroll this device? [y/N] '
read -r ans
case "$ans" in
  [yY]*) setsid intune-portal >/dev/null 2>&1 & info "Company Portal launched";;
  *)     info "skipped; run intune-portal to enroll later";;
esac
