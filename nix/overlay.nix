# Overlays for every package set this flake builds: Home Manager on Linux
# (mkHome in ./flake.nix) and nix-darwin (./darwin.nix). Exported as
# overlays.default. Each entry lives in ./third_party/<pkg>/.
final: prev: {
  opensc = import ./third_party/opensc { inherit (prev) opensc fetchFromGitHub; };
}
