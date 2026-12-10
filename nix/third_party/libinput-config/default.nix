# libinput-config (not in nixpkgs): adds settings to libinput that the
# compositor doesn't expose, by being LD_PRELOADed into it and wrapping
# libinput's functions. ../../home/libinput-config.nix uses it for touchpad
# scroll speed, which GNOME has no setting for.
#
# Changes from upstream, all so it can be preloaded into Ubuntu's
# GNOME Shell alone, from Nix, with no root setup:
#  - Reads `configFile` (a store path) instead of /etc/libinput.conf.
#  - `ninja install` doesn't add the library to /etc/ld.so.preload, which
#    would load it into every process on the machine.
#  - A constructor removes LD_PRELOAD from the environment once the library is
#    loaded, so GNOME Shell's library is not passed on to the apps it launches.
#    It assumes that LD_PRELOAD contains only this library.
#  - No RUNPATH, so libc.so.6 comes from the host (Ubuntu's glibc in
#    GNOME Shell), never from Nix's. libinput's symbols are left unresolved by
#    design (upstream links with --unresolved-symbols=ignore-all) and bind to
#    the host's libinput at run time. nixpkgs' libinput is only used for its
#    headers.
#
# Upstream is deprecated in favour of libinput's Lua plugins, but Ubuntu's
# libinput (1.31) is built without Lua. Mutter (GNOME 50) already loads
# plugins from ~/.config/libinput/plugins. If Ubuntu ever links libinput
# against Lua, replace this with a plugin.
{
  lib,
  stdenv,
  fetchFromGitLab,
  meson,
  ninja,
  pkg-config,
  libinput,
  udev,
  patchelf,
  configFile ? "/etc/libinput.conf",
}:
stdenv.mkDerivation {
  pname = "libinput-config";
  version = "0-unstable-2025-11-25";

  src = fetchFromGitLab {
    owner = "warningnonpotablewater";
    repo = "libinput-config";
    rev = "6f359b8b3910a0658960c81004eb7779fbde4568";
    hash = "sha256-flIjDFikwYMshCWEqXVaxSncSXCebCG3T4K0REIo2mY=";
  };

  nativeBuildInputs = [ meson ninja pkg-config patchelf ];
  buildInputs = [ libinput udev ];

  postPatch = ''
    substituteInPlace src/main.c \
      --replace-fail '"/etc/libinput.conf"' '"${configFile}"'
    substituteInPlace meson.build \
      --replace-fail "meson.add_install_script('scripts/preload.sh', libdir, project_name)" "" \
      --replace-fail "'src/override.c'" "'src/override.c', 'src/unset-preload.c'"
    cat > src/unset-preload.c <<'EOF'
    #include <stdlib.h>
    __attribute__((constructor)) static void libinput_config_unset_preload(void) {
        unsetenv("LD_PRELOAD");
    }
    EOF
  '';

  postFixup = ''
    patchelf --remove-rpath $out/lib/libinput-config.so
  '';

  # The library must load into a non-Nix process. It may depend only on libc, and
  # only on glibc symbol versions that Ubuntu 22.04 (glibc 2.35) and later
  # provide.
  doInstallCheck = true;
  installCheckPhase = ''
    so=$out/lib/libinput-config.so
    needed=$(patchelf --print-needed $so | tr '\n' ' ')
    [ "$needed" = "libc.so.6 " ] || { echo "unexpected NEEDED: $needed" >&2; exit 1; }
    [ -z "$(patchelf --print-rpath $so)" ] || { echo "RUNPATH left in $so" >&2; exit 1; }
    newest=$($NM -D --undefined-only $so | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)
    [ "$(printf '%s\n' "$newest" GLIBC_2.35 | sort -V | tail -1)" = GLIBC_2.35 ] \
      || { echo "$so needs $newest" >&2; exit 1; }
  '';

  meta = {
    description = "Configure libinput options the compositor doesn't expose (LD_PRELOAD)";
    homepage = "https://gitlab.com/warningnonpotablewater/libinput-config";
    license = lib.licenses.isc;
    platforms = lib.platforms.linux;
  };
}
