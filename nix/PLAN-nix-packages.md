# Plan: a packages repo with a binary cache on GitHub Pages

Status: **not started** (recorded 2026-12-02). The current setup works and
stays until this is done.

## Why

Today two fixes come from forks, applied through `overlay.nix`:

| Package | Source today | Used by |
|---|---|---|
| `opensc` | `DuncanBeard/OpenSC` branch `idprime-930-kxc-keyref-0.27.1` (0.27.1 + `61caf30`) | `home/intune.nix` (p11-kit and NSS module for badge sign-in) |
| `python3Packages.fido2` | `DuncanBeard/python-fido2` branch `pcsc-p1-fallback-2.2.1` (2.2.1 + `74ae63c`) | `home/fido-bridge.nix` (passkey bridge) |

Two problems with that:

1. **Divergent forks.** The fix lives as commits on full copies of upstream
   repos, which aren't meant to be maintained.
2. **Every machine builds them.** Nothing is prebuilt, so `hms` compiles
   OpenSC, python-fido2, `uhid` and `fido2-hid-bridge` on each laptop.

## Goals

- A source for these packages that Duncan controls, holding only the delta
  from upstream (patch files), not forks.
- Machines download prebuilt, signed binaries; `hms` builds nothing bespoke.
- No third-party cache account: everything on Duncan's GitHub.
- If the cache is unreachable or missing a path, Nix still builds it locally,
  so nothing breaks.

## How Nix finds prebuilt packages (the constraint)

Evaluating the flake fixes each package's store path (e.g.
`/nix/store/<hash>-opensc-0.27.1-idprime-kxc`) from its recipe and nixpkgs pin.
Before building a path, Nix asks each **substituter** for `<hash>.narinfo` and
downloads the archive if the signature checks out. So the CI output must be:

1. served over HTTP in binary-cache layout (`nix-cache-info`,
   `<hash>.narinfo`, `nar/<file>.nar.xz`), and
2. signed with a key whose public half the dotfiles trust.

Actions artifacts don't qualify (they expire, need auth, wrong layout).
GitHub Pages does: CI runs `nix copy --to file://…`, signs, and publishes the
directory as-is. (GitHub Releases also work but need the narinfo `URL`
fields rewritten, since assets can't live under `nar/`.)

## Design

### New repo: `DuncanBeard/nix-packages` (public)

```
flake.nix                    packages.x86_64-linux.*, overlays.default, checks
flake.lock                   its own nixpkgs pin (a nixpkgs-unstable channel rev)
pkgs/opensc/default.nix      prev.opensc + patches
pkgs/opensc/001-idprime-930-kxc.patch
pkgs/python-fido2/default.nix
pkgs/python-fido2/001-pcsc-p1-fallback.patch   (fix + regression tests)
pkgs/uhid/default.nix
pkgs/fido2-hid-bridge/default.nix              (incl. the journal-logging fix)
checks/                      the two checks now in ./checks, moved over
AGENTS.md                    the two backout reminders, moved over
.github/workflows/cache.yml
```

- **Patch files, not forks.** Each package is nixpkgs' recipe plus numbered
  patches (the nix-overlays skill layout). The patches are the commits now on
  the fork branches (`git format-patch`).
- **Own nixpkgs pin, consumed as `packages`, not re-overlaid.** The dotfiles
  use `inputs.nix-packages.packages.${system}.opensc` etc. directly. That keeps
  store paths byte-identical to what CI built, so they hit the cache. Do *not*
  set `inputs.nix-packages.inputs.nixpkgs.follows`: that changes every hash
  and turns every machine back into a builder.
- **Pin a channel revision**, so everything that isn't patched (Python,
  glibc, OpenSSL, pcsclite) comes from `cache.nixos.org`. The Pages cache then
  only holds the handful of paths built here: patched `opensc`, patched
  `fido2`, `uhid`, `fido2-hid-bridge` and its wrappers. That's a few MB, well
  under Pages' limits (1 GB site, 100 MB per file).
- The bridge moves in too, so its Python and `fido2` are built together and
  cached; otherwise it would still build locally.
- Trade-off: these packages bring their own nixpkgs' glibc/OpenSSL/Python into
  the closure (a few hundred MB on disk). Accepted for exact cache hits.
- Keep `overlays.default` exported as well, for anyone who wants the patches
  on their own nixpkgs (they'd build locally).

### CI: `.github/workflows/cache.yml`

On push to `main`, weekly, and manually:

1. Install Nix.
2. Weekly run only: `nix flake update nixpkgs`, commit if it builds (so
   security fixes in nixpkgs flow in).
3. `nix flake check` and `nix build .#packages.x86_64-linux.*`.
4. Check out the `gh-pages` branch, `nix copy --to file://$PWD/cache` the
   built closures (Nix skips paths already present), and sign with
   `nix store sign --key-file` using the secret key from the
   `NIX_SIGNING_KEY` Actions secret.
5. Commit and push `gh-pages`; Pages serves it at
   `https://duncanbeard.github.io/nix-packages`.

The cache **accumulates** on `gh-pages`, so a machine whose dotfiles lock still
points at an older build gets a hit too. Prune occasionally (e.g. drop
narinfos older than 90 days that no lock references) so the branch stays well
under 1 GB.

One-time: `nix key generate-secret --key-name duncanbeard-nix-packages-1`,
store it as the `NIX_SIGNING_KEY` secret, and put the public key
(`nix key convert-secret-to-public`) in the dotfiles.

### Dotfiles changes

- `flake.nix`: add the input `nix-packages.url =
  "github:DuncanBeard/nix-packages"` and pass it to `mkHome` via
  `extraSpecialArgs`.
- `home/intune.nix`: `opensc = nix-packages.packages.${system}.opensc;`.
- `home/fido-bridge.nix`: drop the local `uhid`/bridge derivations and use
  `nix-packages.packages.${system}.fido2-hid-bridge`.
- Substituter, under `my.intune.enable` (or for all Linux if more packages
  move over):
  `nix.settings.extra-substituters = [ "https://duncanbeard.github.io/nix-packages" ];`
  `nix.settings.extra-trusted-public-keys = [ "duncanbeard-nix-packages-1:<pubkey>" ];`
  This is honored because `bootstrap.sh` (`trust_user`) makes the user a
  trusted user in `/etc/nix/nix.custom.conf`, so no root step is needed.
- Delete `overlay.nix`, `third_party/`, `checks/` and the `overlays` /
  `nixpkgs.overlays` wiring in `flake.nix` and `darwin.nix` once nothing else
  uses them. Move the `AGENTS.md` reminders to the new repo.
- README: replace the fork notes with a short "packages come from
  nix-packages" note.

## Steps

1. Create `DuncanBeard/nix-packages`; move the recipes, turn the fork commits
   into patch files, move the checks and reminders. `nix flake check` passes.
2. Generate the signing key, add the secret, enable Pages on `gh-pages`, add
   the workflow. Run it; `curl https://duncanbeard.github.io/nix-packages/nix-cache-info`
   answers.
3. Dotfiles: add the input, swap the packages, add the substituter and key.
4. Verify on the laptop (below), then remove the old overlay files.
5. Decide what happens to the forks (open questions).

## Verification

- `nix build --dry-run '.#homeConfigurations."duncanbeard@ubuntu-thinkpad".activationPackage'`
  lists **no** `opensc`, `fido2`, `uhid` or `fido2-hid-bridge` under "will be
  built", only under "will be fetched", from the Pages URL.
- `nix path-info --store https://duncanbeard.github.io/nix-packages <opensc path>`
  succeeds and shows the signature.
- After `hms`: badge sign-in to Company Portal works (Gemalto card, `key_ref=16`
  in an OpenSC debug log), and `fido2-token -I` on the virtual key shows
  `FIDO_2_0` / `cbor` with the IDEMIA card in.
- Break the cache URL temporarily: `hms` still succeeds by building locally.

## Open questions

- **Forks:** use them to open upstream PRs (OpenSC/OpenSC, Yubico/python-fido2),
  which is the only way to eventually maintain nothing; then archive or
  delete them. Or delete them right away, since the patch files carry the fix.
- **Architectures:** `x86_64-linux` only for now (only the Intune laptop uses
  these). Add `aarch64-linux` if a Pi or ARM laptop ever needs them.
- **Scope:** other bespoke builds could move over later.
