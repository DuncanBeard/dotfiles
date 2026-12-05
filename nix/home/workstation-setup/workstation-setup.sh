# workstation-setup: the root half of my.workTools, my.localLLM and
# my.energyCounters on Ubuntu.
# Installed by ../workstation-setup.nix, which substitutes @docker@,
# @lemonade@ and @rapl@ (1 or 0, from those flags) and @lemonadeKey@ (a Nix
# store path).
# Idempotent: re-running only fills in what's missing. Turning a flag off
# later doesn't uninstall anything; see the README for how.

DOCKER="@docker@"      # my.workTools.enable
LEMONADE="@lemonade@"  # my.localLLM.enable
RAPL="@rapl@"          # my.energyCounters.enable

usage() {
  cat <<EOF
Usage: workstation-setup

Installs the system parts of this machine's work tools (sudo):
EOF
  [ "$DOCKER" = 1 ] && echo "  - Docker daemon (Ubuntu's docker.io) and the docker group"
  [ "$LEMONADE" = 1 ] && echo "  - Lemonade Server (local LLMs) from ppa:lemonade-team/stable"
  [ "$RAPL" = 1 ] && echo "  - read access to the CPU's RAPL energy counters for the rapl group"
  cat <<EOF
The CLIs (docker, az, kubectl, ...) come from Home Manager (hms).
EOF
}

case "${1-}" in
  "") ;;
  -h|--help) usage; exit 0;;
  *) usage >&2; exit 2;;
esac

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }

# --------------------------------------------------------------- guards
[ "$(id -u)" != 0 ] || die "run as your user, not root (it uses sudo itself)"
if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
  die "this is WSL: use Docker Desktop or WSL's own setup instead"
fi
# shellcheck source=/dev/null
. /etc/os-release
[ "${ID:-}" = ubuntu ] || die "Ubuntu only (this is ${ID:-unknown})"
[ "$(dpkg --print-architecture)" = amd64 ] || die "amd64 only"

write_root() {  # write_root PATH: stdin -> PATH, only if it changed
  local tmp; tmp="$(mktemp)"; cat >"$tmp"
  if ! sudo cmp -s "$tmp" "$1" 2>/dev/null; then
    sudo install -o root -g root -m 644 "$tmp" "$1"; info "wrote $1"
  fi
  rm -f "$tmp"
}

step "sudo"
sudo -v

# --------------------------------------------------------------- docker
if [ "$DOCKER" = 1 ]; then
  step "Docker daemon"
  # Ubuntu's own package: no extra repo or key. It brings a docker CLI too,
  # but Nix's (with compose and buildx) is first on PATH.
  sudo apt-get update
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io
  sudo systemctl enable --now docker.socket docker.service
  # Membership of docker is root-equivalent (that's how Docker works); the
  # alternative is sudo for every docker command.
  if id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
    info "$USER is already in the docker group"
  else
    sudo usermod -aG docker "$USER"
    info "added $USER to the docker group: log out and back in (or run 'newgrp docker')"
  fi
fi

# ------------------------------------------------------------- lemonade
if [ "$LEMONADE" = 1 ]; then
  step "Lemonade Server"
  PPA="https://ppa.launchpadcontent.net/lemonade-team/stable/ubuntu"
  curl -fsS -o /dev/null "$PPA/dists/$VERSION_CODENAME/Release" \
    || die "the Lemonade PPA has no packages for Ubuntu $VERSION_ID ($VERSION_CODENAME) yet: $PPA"

  # Key pinned in the dotfiles (workstation-setup/lemonade-ppa.asc), rather
  # than fetched by add-apt-repository.
  sudo install -D -o root -g root -m 644 "@lemonadeKey@" /etc/apt/keyrings/lemonade.gpg
  write_root /etc/apt/sources.list.d/lemonade.sources <<EOF
Types: deb
URIs: $PPA
Suites: $VERSION_CODENAME
Components: main
Architectures: amd64
Signed-By: /etc/apt/keyrings/lemonade.gpg
EOF
  # The PPA also carries rebuilt Node packages, NPU drivers (amdxdna-dkms,
  # XRT) and the like. Take only Lemonade from it, so it never replaces one
  # of Ubuntu's packages.
  write_root /etc/apt/preferences.d/lemonade <<EOF
Package: lemonade-server lemonade-desktop
Pin: release o=LP-PPA-lemonade-team-stable
Pin-Priority: 500

Package: *
Pin: release o=LP-PPA-lemonade-team-stable
Pin-Priority: 100
EOF

  sudo apt-get update
  # No recommends: those are Podman and crun, for container backends only.
  # llama.cpp (Vulkan, on the iGPU) is downloaded by Lemonade itself.
  sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    lemonade-server

  # The package enables and starts lemond.service (system, user lemonade). It
  # listens on localhost only, so its UDP discovery broadcast would only
  # advertise a server nobody else can reach; turn that off on a work network.
  # config.json only holds overrides; keep any others.
  conf=/var/lib/lemonade/config.json
  current="$(sudo cat "$conf" 2>/dev/null || echo '{}')"
  if [ "$(jq -r '.broadcast' <<<"$current")" != false ]; then
    tmp="$(mktemp)"
    jq '.broadcast = false' <<<"$current" >"$tmp"
    sudo install -o lemonade -g lemonade -m 640 "$tmp" "$conf"
    rm -f "$tmp"
    sudo systemctl restart lemond.service
    info "set broadcast=false in $conf"
  fi
  sudo systemctl enable --now lemond.service
  info "Lemonade: http://localhost:13305 (journalctl -u lemond)"
fi

# ------------------------------------------------------ energy counters
if [ "$RAPL" = 1 ]; then
  step "CPU energy counters (RAPL) for the rapl group"
  # energy_uj is root-only (0400) since Linux 5.10, against PLATYPUS
  # (CVE-2020-8694/8695): fine-grained energy readings can leak secrets being
  # processed elsewhere on the CPU. Open it to one group rather than everyone.
  # sysfs permissions don't survive a reboot or a driver reload, so a udev
  # rule reapplies them whenever a powercap zone appears.
  if ! getent group rapl >/dev/null; then
    sudo groupadd --system rapl
    info "created the rapl group"
  fi
  write_root /etc/udev/rules.d/70-rapl-energy.rules <<'EOF'
# Installed by workstation-setup (dotfiles, my.energyCounters.enable): let the
# rapl group read the CPU's RAPL energy counters. See workstation-setup.sh.
SUBSYSTEM=="powercap", KERNEL=="intel-rapl*:*", ACTION=="add|change", \
  RUN+="/usr/bin/chgrp rapl /sys%p/energy_uj", RUN+="/usr/bin/chmod 0440 /sys%p/energy_uj"
EOF
  sudo udevadm control --reload
  sudo udevadm trigger --subsystem-match=powercap --action=change
  sudo udevadm settle
  found=0
  for f in /sys/class/powercap/intel-rapl*:*/energy_uj; do
    [ -e "$f" ] || continue
    found=1
    info "$(stat -c '%A %U:%G' "$f") $f"
  done
  [ "$found" = 1 ] || info "no RAPL zones on this machine (powercap driver not loaded?)"
  if id -nG "$USER" | tr ' ' '\n' | grep -qx rapl; then
    info "$USER is already in the rapl group"
  else
    sudo usermod -aG rapl "$USER"
    info "added $USER to the rapl group: log out and back in (or run 'newgrp rapl')"
  fi
fi

step "Done"
