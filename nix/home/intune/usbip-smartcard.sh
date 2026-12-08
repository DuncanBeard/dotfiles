#!/bin/bash
# usbip-smartcard: attach the smart card readers the Hyper-V host shares with
# usbipd-win (`Share-SmartCardReader` in the PowerShell profile), and attach
# them again after they drop (host sleep, VM network change, reader replugged).
#
# Installed by intune-setup (dotfiles nix/home/intune/) on Hyper-V VMs as
# /usr/local/libexec/usbip-smartcard; usbip-smartcard.service runs it as root.
# Optional settings, in /etc/default/usbip-smartcard:
#   USBIP_HOST=1.2.3.4   the host (default: the default gateway, which is the
#                        host on Hyper-V's Default Switch)
#   USBIP_INTERVAL=10    seconds between checks
#
# Only devices with a smart card interface (USB class 0b) are attached, so
# other devices bound on the host (e.g. for WSL) are left alone.
set -u

USBIP_HOST="${USBIP_HOST:-}"
USBIP_INTERVAL="${USBIP_INTERVAL:-10}"

modprobe vhci-hcd || exit 1

# Log a message for KEY only when it differs from the last one, so a host
# that stays unreachable doesn't fill the journal every few seconds.
declare -A last=()
say() {
  local key="$1"; shift
  if [ "${last[$key]-}" != "$*" ]; then
    echo "$*"
    last[$key]="$*"
  fi
}

# Remote bus IDs attached here. `usbip attach` records each vhci port it uses
# in /run/vhci_hcd/port<N> ("host port busid"); only count ports still in use
# (status 006, VDEV_ST_USED), since a dropped connection leaves the record.
attached_busids() {
  local f n
  for f in /sys/devices/platform/vhci_hcd.*/status*; do
    [ -r "$f" ] || continue
    awk 'NR > 1 && $3 == "006" { print $2 + 0 }' "$f"
  done | while read -r n; do
    if [ -r "/run/vhci_hcd/port$n" ]; then
      awk '{ print $3 }' "/run/vhci_hcd/port$n"
    fi
  done
}

# Bus IDs in `usbip list -r` output whose device has a smart card interface:
#    11-3: OmniKey AG : 3x21 Smart Card Reader (076b:3031)
#        : ...
#        :  0 - Chip/SmartCard / unknown subclass / unknown protocol (0b/00/00)
smartcard_busids() {
  awk '
    /^ *[0-9]+-[0-9.]+: / { busid = $1; sub(/:$/, "", busid); next }
    busid != "" && /\(0b\/[0-9a-f][0-9a-f]\/[0-9a-f][0-9a-f]\) *$/ { print busid; busid = "" }'
}

while :; do
  host="$USBIP_HOST"
  if [ -z "$host" ]; then
    host="$(ip -4 route show default | awk '{ print $3; exit }')"
  fi
  if [ -z "$host" ]; then
    say host "no default route yet; waiting for the network"
  elif ! list="$(timeout 15 usbip list -r "$host" 2>&1)"; then
    say host "can't reach usbipd on $host:3240 (host asleep, or usbipd-win not installed?): ${list##*$'\n'}"
  else
    say host "talking to usbipd on $host"
    readers="$(smartcard_busids <<<"$list")"
    if [ -z "$readers" ]; then
      say readers "$host shares no smart card readers; run Share-SmartCardReader there"
    else
      say readers "$host shares smart card readers: ${readers//$'\n'/ }"
    fi
    attached=" $(attached_busids | tr '\n' ' ') "
    for busid in $readers; do
      case "$attached" in *" $busid "*) continue;; esac
      if out="$(timeout 30 usbip attach -r "$host" -b "$busid" 2>&1)"; then
        echo "attached $busid from $host"
        unset "last[$busid]"
      else
        # e.g. already attached to WSL or another VM
        say "$busid" "can't attach $busid from $host: ${out##*$'\n'}"
      fi
    done
  fi
  sleep "$USBIP_INTERVAL"
done
