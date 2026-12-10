# dock-favorites: pin and unpin apps in Ubuntu's dock, leaving the rest of it
# (other pins, their order) alone. Run by ../ubuntu-desktop.nix on every hms.
#
#   dock-favorites +pin-me.desktop -unpin-me.desktop ...
#
# IDs are .desktop file names. New pins go at the end; drag them elsewhere and
# they stay there. Pinning an app that isn't installed yet is harmless: the
# dock shows it once it is. Without GNOME Shell (WSL, a server) it does nothing.

pin=()
unpin=()
for arg in "$@"; do
  case "$arg" in
    +?*) pin+=("${arg#+}") ;;
    -?*) unpin+=("${arg#-}") ;;
    *) echo "usage: dock-favorites +pin.desktop -unpin.desktop ..." >&2; exit 2 ;;
  esac
done

# The distro's gsettings and schemas, so a dock nobody has changed reads as
# Ubuntu's default list. (A shell from a Ghostty window opened before
# clean-child-env can still carry Nix's XDG_DATA_DIRS.) Local GIO: gsettings
# doesn't need gvfs, which only adds noise on a private bus (below).
export XDG_DATA_DIRS=/usr/local/share:/usr/share GIO_USE_VFS=local
gsettings=/usr/bin/gsettings
key=(org.gnome.shell favorite-apps)
if [ ! -x "$gsettings" ] || ! "$gsettings" writable "${key[@]}" >/dev/null 2>&1; then
  exit 0
fi

# No session bus (SSH without a desktop login): use a private one, as Home
# Manager does for dconf.settings. The write still lands in ~/.config/dconf.
if [ -z "${DBUS_SESSION_BUS_ADDRESS-}" ] && [ -x /usr/bin/dbus-run-session ]; then
  exec /usr/bin/dbus-run-session -- "$0" "$@"
fi

has() {  # has ITEM LIST...
  local x="$1" y
  shift
  for y in "$@"; do [ "$x" = "$y" ] && return 0; done
  return 1
}

# ['a.desktop', 'b.desktop'] (or @as []) -> one ID per element. Read it first
# so a failed read stops here instead of looking like an empty dock.
current="$("$gsettings" get "${key[@]}")"
mapfile -t old < <(grep -oE "'[^']+'" <<<"$current" | tr -d "'")

new=()
for app in "${old[@]}"; do
  if ! has "$app" "${unpin[@]}"; then new+=("$app"); fi
done
for app in "${pin[@]}"; do
  if ! has "$app" "${new[@]}"; then new+=("$app"); fi
done

if [ "${new[*]}" = "${old[*]}" ]; then
  exit 0
fi

value="@as []"
if [ "${#new[@]}" -gt 0 ]; then
  value="$(printf "'%s', " "${new[@]}")"
  value="[${value%, }]"
fi
"$gsettings" set "${key[@]}" "$value"

for app in "${pin[@]}"; do
  if ! has "$app" "${old[@]}"; then echo "Dock: pinned $app"; fi
done
for app in "${unpin[@]}"; do
  if has "$app" "${old[@]}"; then echo "Dock: unpinned $app"; fi
done
