# Overlays for every package set this flake builds: Home Manager on Linux
# (mkHome in ./flake.nix) and nix-darwin (./darwin.nix). Exported as
# overlays.default. Each entry lives in ./third_party/<pkg>/.
final: prev: {
  opensc = import ./third_party/opensc { inherit (prev) opensc fetchFromGitHub; };

  # Python packages: applied to every Python version's package set.
  pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
    (pyfinal: pyprev: {
      fido2 = import ./third_party/python-fido2 {
        inherit (pyprev) fido2;
        inherit (prev) fetchFromGitHub;
      };
    })
  ];
}
