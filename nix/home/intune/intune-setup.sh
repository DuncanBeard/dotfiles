# intune-setup: system packages and smart card setup for Intune on Ubuntu.
# Installed by ../intune.nix; @microsoftKey@ is substituted with a Nix store path.
# Idempotent: re-running only fills in what's missing.

usage() {
  cat <<EOF
Usage: intune-setup [--no-enroll]

Installs Microsoft Edge, Intune Company Portal and smart card support
(pcscd, libccid), then offers to open Company Portal to enroll this device.
OpenSC comes from Home Manager (hms), patched for IDPrime badges.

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
# OpenSC itself is Home Manager's (patched for IDPrime badges; ../intune.nix):
# registered with p11-kit for Company Portal and with ~/.pki/nssdb for Edge.
[ -e "$HOME/.config/pkcs11/modules/opensc-pkcs11.module" ] \
  || die "OpenSC isn't registered with p11-kit; run hms first"

MS_REPO="https://packages.microsoft.com/ubuntu/${VERSION_ID}/prod"
curl -fsS -o /dev/null "$MS_REPO/dists/$VERSION_CODENAME/Release" \
  || die "Microsoft has no repo for Ubuntu $VERSION_ID ($VERSION_CODENAME) yet: $MS_REPO"

step "sudo"
sudo -v

# ------------------------------------------------------------ apt repos
step "Microsoft apt repos"
# Binary keyring with both Microsoft keys (2015 and 2025); see ../intune.nix.
sudo install -D -o root -g root -m 644 "@microsoftKey@" /etc/apt/keyrings/microsoft.gpg
sudo rm -f /etc/apt/keyrings/microsoft.asc  # earlier versions of this script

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
Signed-By: /etc/apt/keyrings/microsoft.gpg
EOF

write_root /etc/apt/sources.list.d/microsoft-edge.sources <<EOF
Types: deb
URIs: https://packages.microsoft.com/repos/edge
Suites: stable
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/microsoft.gpg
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
  pcscd libccid pcsc-tools

# ---------------------------------------------------------- smart cards
step "pcscd"
# libccid's udev rule (92-libccid.rules) hands CCID readers to the pcscd group,
# but only on "add". Readers already plugged in when libccid was installed (and
# the built-in one, always) stay root-owned and pcscd gets LIBUSB_ERROR_ACCESS,
# so replay "add" for smart card class (0b) devices.
sudo udevadm trigger --action=add --subsystem-match=usb \
  --property-match='ID_USB_INTERFACES=*:0b0000:*'
sudo udevadm settle
sudo systemctl enable pcscd.socket
sudo systemctl restart pcscd.socket
sudo systemctl stop pcscd.service 2>/dev/null || true  # socket restarts it with access
info "readers:"
if ! opensc-tool -l 2>&1 | sed 's/^/      /' | tee /dev/stderr | grep -q '^      [0-9]'; then
  info "WARNING: pcscd sees no readers; see: journalctl -u pcscd -b"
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
  # systemd-run: start it with the session's environment, not this shell's.
  # Terminals wrapped by nixGL (Ghostty, see ../linux-desktop.nix) export
  # LD_LIBRARY_PATH/__EGL_* for Nix's Mesa, which makes the distro's WebKit
  # abort ("Could not create default EGL display").
  [yY]*) systemd-run --user --collect --quiet intune-portal
         info "Company Portal launched";;
  *)     info "skipped; run intune-portal to enroll later";;
esac
