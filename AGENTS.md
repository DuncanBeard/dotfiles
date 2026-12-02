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
