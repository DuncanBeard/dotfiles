# intune-setup: system packages and smart card setup for Intune on Ubuntu.
# Installed by ../intune.nix; @microsoftKey@ and @usbipSmartcard@ are
# substituted with Nix store paths.
# Idempotent: re-running only fills in what's missing.

usage() {
  cat <<EOF
Usage: intune-setup [--no-enroll]

Installs Microsoft Edge, Intune Company Portal and smart card support
(pcscd, libccid), sets the password policy Intune's compliance check wants,
sets up /dev/uhid for the passkey bridge. On a Hyper-V VM, it also installs
usbip-smartcard.service, which attaches the smart card readers the Windows
host shares with usbipd-win (Share-SmartCardReader there). It checks that
Engineering Hub (eng.ms) is reachable, i.e. not behind "VPN REQUIRED": a VM
gets through on the host's Azure VPN (MSFT-AzVPN-Manual); there's no Linux
Azure VPN client to install. Then, unless this device is
enrolled: if Company Portal was installed or upgraded since this boot, it
says to reboot first; otherwise it offers to open Company Portal to enroll.
OpenSC comes from Home Manager (hms), fixed for IDPrime badges.

  --no-enroll   set everything up but don't offer to open Company Portal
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
# "microsoft" on a Hyper-V VM: smart card readers and Azure VPN come from the
# Windows host.
VIRT="$(systemd-detect-virt --vm 2>/dev/null || true)"
# OpenSC itself is Home Manager's (fixed for IDPrime badges; ../intune.nix):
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

write_root() {  # write_root PATH [MODE]: stdin -> PATH, only if it changed
  local tmp; tmp="$(mktemp)"; cat >"$tmp"
  if ! sudo cmp -s "$tmp" "$1" 2>/dev/null; then
    sudo install -D -o root -g root -m "${2:-644}" "$tmp" "$1"; info "wrote $1"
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
  pcscd libccid pcsc-tools \
  libpam-pwquality

# ------------------------------------------------------ password policy
step "Password policy"
# Intune's Linux compliance policy wants passwords of 12+ characters with at
# least one digit, lowercase, uppercase and symbol (a negative credit means "at
# least that many"). intune-agent checks this by parsing the pam_pwquality.so
# options in /etc/pam.d/common-password, not /etc/security/pwquality.conf, so
# they have to be on that line. pam-auth-update owns that file and stops
# managing it after a hand edit, so swap the stock pwquality profile for ours.
PWQUALITY="retry=3 minlen=12 dcredit=-1 ucredit=-1 lcredit=-1 ocredit=-1"
write_root /usr/share/pam-configs/intune-pwquality <<EOF
Name: Pwquality password strength checking (Intune compliance)
Default: yes
Priority: 1024
Conflicts: pwquality, cracklib
Password-Type: Primary
Password:
    requisite pam_pwquality.so $PWQUALITY
Password-Initial:
    requisite pam_pwquality.so $PWQUALITY
EOF
sudo pam-auth-update --enable intune-pwquality --disable pwquality
# pam-auth-update exits 0 even when it leaves a hand-edited file alone.
grep -qF "pam_pwquality.so $PWQUALITY" /etc/pam.d/common-password \
  || die "/etc/pam.d/common-password wasn't updated (local edits?); review it, then: sudo pam-auth-update --force"
info "existing passwords aren't re-checked; the rules apply from the next change"
# Already enrolled: report the new state now rather than at the next timer run.
if [ -e "$HOME/.config/intune/registration.toml" ]; then
  systemctl --user start --no-block intune-agent.service
  info "started an Intune check-in (journalctl --user -u intune-agent)"
fi

# ---------------------------------------------------------- smart cards
if [ "$VIRT" = microsoft ]; then
  step "Smart card readers from the Hyper-V host (USB/IP)"
  # Hyper-V has no USB passthrough. The host shares readers with usbipd-win
  # (Share-SmartCardReader in the PowerShell profile), and this service
  # attaches them, and attaches them again whenever they drop.
  # /usr/bin/usbip is a wrapper for the running kernel's linux-tools; the
  # flavour's metapackage (linux-tools-generic) keeps it there across kernel
  # upgrades.
  kernel="$(uname -r)"
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "linux-tools-${kernel##*-}"
  usbip version >/dev/null 2>&1 || die "usbip doesn't run for kernel $kernel (linux-tools-${kernel##*-} installed?)"
  write_root /etc/modules-load.d/usbip-smartcard.conf <<EOF
# usbip-smartcard.service (dotfiles nix/home/intune/usbip-smartcard.sh)
vhci-hcd
EOF
  write_root /usr/local/libexec/usbip-smartcard 755 <"@usbipSmartcard@"
  write_root /etc/systemd/system/usbip-smartcard.service <<EOF
# Installed by intune-setup (dotfiles nix/home/intune/usbip-smartcard.sh)
[Unit]
Description=Attach smart card readers shared by the Hyper-V host (usbipd-win)
Wants=network-online.target
After=network-online.target

[Service]
EnvironmentFile=-/etc/default/usbip-smartcard
ExecStart=/usr/local/libexec/usbip-smartcard
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  sudo systemctl enable usbip-smartcard.service
  sudo systemctl restart usbip-smartcard.service
  # Give it a moment, so the reader check below sees what it attached.
  sleep 5
  sudo journalctl -u usbip-smartcard.service -b -o cat --since=-10s | sed 's/^/    /'
fi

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

# ------------------------------------------------------- passkey bridge
step "Passkey bridge (/dev/uhid)"
# fido2-hid-bridge (../fido-bridge.nix) presents FIDO smart cards to Edge as a
# virtual USB security key, through /dev/uhid. /dev/uhid exists from boot as a
# static node, but udev only applies rules (and so uaccess) once the module is
# loaded. uaccess: an ACL for whoever is active on the local seat, like other
# input devices; it also lets that user create other virtual HID devices.
write_root /etc/modules-load.d/fido2-hid-bridge.conf <<EOF
# fido2-hid-bridge (dotfiles nix/home/fido-bridge.nix)
uhid
EOF
write_root /etc/udev/rules.d/70-fido2-hid-bridge.rules <<EOF
# fido2-hid-bridge (dotfiles nix/home/fido-bridge.nix): virtual FIDO key
KERNEL=="uhid", SUBSYSTEM=="misc", TAG+="uaccess"
EOF
sudo modprobe uhid
sudo udevadm control --reload
sudo udevadm trigger --action=change --sysname-match=uhid --subsystem-match=misc
sudo udevadm settle
# The bridge's ExecCondition (test -w /dev/uhid) skipped it until now.
if [ ! -w /dev/uhid ]; then
  info "WARNING: /dev/uhid isn't writable (not on the local seat, e.g. SSH?); log in at the machine and re-run"
elif systemctl --user restart fido2-hid-bridge.service; then
  info "fido2-hid-bridge running"
else
  info "WARNING: fido2-hid-bridge didn't start; see: journalctl --user -u fido2-hid-bridge"
fi

# ------------------------------------------------------------ Azure VPN
step "Azure VPN (Engineering Hub, CloudWiki)"
# eng.ms and the CloudWiki sites only answer Corpnet, Azure VPN
# (MSFT-AzVPN-Manual/-Auto) and GSA with Private Access; anything else gets a
# "VPN REQUIRED" page. Nothing to install: the Azure VPN Client for Linux
# (aka.ms/MSFT-AzVPN-Manual-Linux) retired on 2026-08-31, and
# packages.microsoft.com only has an empty 4.0.0 microsoft-azurevpnclient.
# MSFT-AzVPN-* sign in with Entra ID, which OpenVPN and strongSwan can't do,
# and GSA has no Linux client yet. A Hyper-V VM on the Default Switch is NATed
# through the host, so it uses the host's Azure VPN. Report only: enrolling
# doesn't need it.
if ! eng="$(curl -sS --max-time 15 https://eng.ms/ 2>&1)"; then
  info "WARNING: couldn't reach https://eng.ms/: $eng"
elif ! grep -qi 'vpn required' <<<"$eng"; then
  info "eng.ms is reachable"
elif [ "$VIRT" = microsoft ]; then
  info "eng.ms says VPN REQUIRED: connect MSFT-AzVPN-Manual on the Windows host"
  info "(this VM uses the host's VPN), then reload the page"
else
  info "eng.ms says VPN REQUIRED, and Linux has no Azure VPN client any more:"
  info "use a Dev Box or SAW, or Ubuntu in a Hyper-V VM on a Windows host"
fi

# ------------------------------------------------------------- enroll
step "Done"
if [ -e "$HOME/.config/intune/registration.toml" ]; then
  info "this device is already enrolled"
  exit 0
fi
# Microsoft's install steps end with a reboot, and Company Portal can't enroll
# until then. So no offer to open it if it or the identity broker was installed
# or upgraded since this boot (dpkg rewrites a package's .list file each time).
boot="$(awk '/^btime/ { print $2 }' /proc/stat)"
for pkg in intune-portal microsoft-identity-broker; do
  if [ "$(stat -c %Y "/var/lib/dpkg/info/$pkg.list" 2>/dev/null || echo 0)" -ge "$boot" ]; then
    info "$pkg was installed or upgraded since this boot:"
    info "reboot, then open Company Portal from the app menu and sign in with the badge"
    exit 0
  fi
done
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
