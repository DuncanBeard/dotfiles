# Agent notes for this repo

## Temporary reminder: OpenSC from Duncan's fork, IDPrime 930 kxc key slot (from 2026-12-02)

On or after 2027-01-02, check whether nixpkgs-unstable's OpenSC picks the key
exchange slot (0x10 + 2n) for kxc certificates on Gemalto IDPrime 930 cards,
i.e. carries an upstream equivalent of commit `61caf30` on
github.com/DuncanBeard/OpenSC (branch `idprime-930-kxc-keyref-0.27.1`). No
upstream OpenSC PR was filed as of 2026-12-02; if one exists now, note its
number here and look for its merge commit in OpenSC, then for an OpenSC release
containing it in nixpkgs. Check:

```sh
src=$(nix build --no-link --print-out-paths --refresh github:NixOS/nixpkgs/nixpkgs-unstable#opensc.src)
sed -n '/case SC_CARD_TYPE_IDPRIME_930:/,/break;/p' "$src/src/libopensc/card-idprime.c" | grep -q kxc && echo fixed
```

(Upstream could fix it differently; if this says no, also skim
`git log -- src/libopensc/card-idprime.c` in OpenSC for an IDPrime key
reference fix.) If it isn't fixed, check again 30 days later. A nixpkgs bump
past OpenSC 0.27.1 also forces the question: `nix/third_party/opensc` throws
until it's either backed out or rebased onto the new version.

Once it's fixed, back out the workaround:

1. `nix flake update nixpkgs --flake ~/.dotfiles/nix` to a revision with the fix.
2. Delete `nix/third_party/opensc/` and the `opensc` entry in `nix/overlay.nix`.
   If that leaves the overlay empty, also delete `nix/overlay.nix` and its
   wiring: `overlays.default` and the `overlays = [ self.overlays.default ]`
   line in `mkHome` (`nix/flake.nix`), and `nixpkgs.overlays` in
   `nix/darwin.nix`.
3. Delete `nix/checks/opensc-idprime-kxc.nix` and its `checks` entry in
   `nix/flake.nix` (it greps for the fork's exact line).
4. Docs: the `overlay.nix` / `third_party/` / `checks/` rows in
   `nix/README.md`'s file table, the "OpenSC comes from a fork" note in its
   Intune section, and the fork mention in the OpenSC comment in
   `nix/home/intune.nix`.
5. Verify on the Intune laptop, with the Gemalto badge in a reader (no PIN
   needed): `hms`, then
   `printf 'app default { debug = 9; debug_file = /tmp/osc.log; }\n' > /tmp/osc.conf; OPENSC_CONF=/tmp/osc.conf p11-kit list-modules >/dev/null; grep -o 'key_ref=[0-9]*' /tmp/osc.log`
   must print `key_ref=16`, now from stock nixpkgs OpenSC (`readlink -f
   ~/.local/lib/pkcs11/opensc-pkcs11.so` has no `-idprime-kxc`). Then sign in
   to Company Portal with the badge.
6. Delete this section (and this file, if it's the only one), and the
   `AGENTS.md` line in `.chezmoiignore`. Optionally delete the fork branch.

Keep: the rest of `nix/home/intune.nix`, i.e. Nix's OpenSC registered with
p11-kit (`~/.config/pkcs11/modules/`) and NSS (`~/.pki/nssdb`), and
`intune-setup`. Ubuntu's apt OpenSC lags nixpkgs, so the Nix build stays the
one the broker and Edge load; only its source changes back to upstream.

## Temporary reminder: python-fido2 from Duncan's fork, PC/SC P1=0x00 fallback (from 2026-12-02)

On or after 2027-01-02, check whether nixpkgs-unstable's python-fido2 handles
cards that reject NFCCTAP_MSG with P1=0x80 (6A86) but accept P1=0x00, i.e.
carries an upstream equivalent of commit `74ae63c` on
github.com/DuncanBeard/python-fido2 (branch `pcsc-p1-fallback-2.2.1`). No
upstream PR to Yubico/python-fido2 was filed as of 2026-12-02; if one exists
now, note its number here and look for a python-fido2 release containing its
merge in nixpkgs. Check (behavioural, so it also catches a different upstream
fix; prints `fixed` or `not fixed`):

```sh
nix shell --refresh --impure --expr 'with (builtins.getFlake "github:NixOS/nixpkgs/nixpkgs-unstable").legacyPackages.${builtins.currentSystem}; python3.withPackages (ps: [ ps.fido2 ps.pyscard ])' -c python3 -c '
from unittest import mock
from fido2.hid import CAPABILITY
from fido2.pcsc import CtapPcscDevice
c = mock.Mock()
c.transmit.side_effect = [(b"U2F_V2", 0x90, 0), (b"", 0x6A, 0x86), (b"", 0x90, 0)]
print("fixed" if CAPABILITY.CBOR in CtapPcscDevice(c, "x").capabilities else "not fixed")'
```

If it isn't fixed, check again 30 days later. A nixpkgs bump past
python-fido2 2.2.1 also forces the question: `nix/third_party/python-fido2`
throws until it's either backed out or rebased onto the new version.

Once it's fixed, back out the workaround:

1. `nix flake update nixpkgs --flake ~/.dotfiles/nix` to a revision with the fix.
2. Delete `nix/third_party/python-fido2/` and the `pythonPackagesExtensions`
   entry for `fido2` in `nix/overlay.nix` (the whole `pythonPackagesExtensions`
   attribute if it's the only one). If that leaves the overlay empty, remove
   the overlay wiring as in the OpenSC reminder above.
3. Delete `nix/checks/python-fido2-pcsc-p1.nix` and its `checks` entry in
   `nix/flake.nix`, or keep it: unlike the OpenSC check it tests behaviour, so
   it should pass against an upstream fix too.
4. Docs: the `third_party/python-fido2` row in `nix/README.md`'s file table,
   the python-fido2 sentence in its passkey note, and the fork mention in the
   header comment of `nix/home/fido-bridge.nix`.
5. Verify on the Intune laptop, with the IDEMIA FIDO card in a reader: `hms`,
   then `fido2-token -I /dev/hidraw*` on the "FIDO2 Virtual USB Device" must
   show `version strings: U2F_V2, FIDO_2_0` and `caps: 0x0c (nowink, cbor,
   nomsg)` (stock python-fido2 without a fix gives no `FIDO_2_0`/`cbor`), and
   `nix flake check` passes. Then sign in with the passkey in Edge.
6. Delete this section (and this file, if it's the only one left), and the
   `AGENTS.md` line in `.chezmoiignore` if the file is gone.

Keep: `nix/home/fido-bridge.nix` (the bridge, its logging fix and the
`intune-setup` uhid step); only python-fido2's source changes back to upstream.

## Temporary reminder: Ghostty touchscreen scroll patch (from 2026-12-06)

On or after 2027-01-06, check whether nixpkgs-unstable's Ghostty scrolls on a
touchscreen on Linux (GTK). Stock 1.4.0 has no touch handling there: a swipe
is reported as a left click at the last mouse position. The workaround is a
local patch, `nix/third_party/ghostty/touchscreen-scroll.patch` (a touch-only
GestureDrag in `src/apprt/gtk/class/surface.zig` and `ui/1.0/surface.blp`). No
upstream issue for GTK was filed as of 2026-12-06; the macOS equivalent is
ghostty-org/ghostty#15296. If a GTK issue or PR exists now, note its number
here. Check (prints the touch handling in nixpkgs' Ghostty, if any):

```sh
src=$(nix build --no-link --print-out-paths --refresh github:NixOS/nixpkgs/nixpkgs-unstable#ghostty.src)
grep -n -i 'touch' "$src/src/apprt/gtk/ui/1.0/surface.blp" "$src/src/apprt/gtk/class/surface.zig"
```

If that shows nothing touch-related beyond the on-screen keyboard, it isn't
fixed; check again 30 days later. A nixpkgs bump past Ghostty 1.4.0 also
forces the question: `nix/third_party/ghostty` throws until it's either backed
out or the patch is rebased onto the new version.

Once it's fixed, back out the workaround:

1. `nix flake update nixpkgs --flake ~/.dotfiles/nix` to a revision with the fix.
2. Delete `nix/third_party/ghostty/` and the `ghostty` entry in
   `nix/overlay.nix` (if that leaves the overlay empty, remove its wiring as
   in the OpenSC reminder above).
3. Delete `nix/checks/ghostty-touch-scroll.nix` and its `checks` entry in
   `nix/flake.nix`.
4. Docs: the `third_party/ghostty` row in `nix/README.md`'s file table and
   the touchscreen paragraph in its Ubuntu desktops section.
5. Verify on the touchscreen laptop: `hms`, close every Ghostty window, open a
   new one, run `pi`, and swipe up and down on the transcript: it scrolls, and
   tool calls don't expand or collapse. A tap on a tool call still toggles it.
6. Delete this section (and this file, if it's the only one left), and the
   `AGENTS.md` line in `.chezmoiignore` if the file is gone.
