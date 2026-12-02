# Azure Artifacts Credential Provider (NuGet auth for Azure DevOps feeds):
# bumped to 2.0.6 and with its native libraries resolvable, so sign-in can go
# through the Intune identity broker and tokens land in GNOME Keyring.
#
# NuGet starts the provider as `dotnet CredentialProvider.Microsoft.dll` (see
# NUGET_PLUGIN_PATHS in ../../home/work-tools.nix), i.e. in Nix's dotnet,
# whose loader ignores /etc/ld.so.cache. So nothing from Ubuntu's /usr/lib is
# found, and nixpkgs' bin/ wrapper (LD_LIBRARY_PATH) isn't involved. .NET
# probes the assembly's own directory first for P/Invoke libraries, so:
#  - libsecret-1.so.0: MSAL's token cache in GNOME Keyring. Without it:
#    "Cannot persist Microsoft authentication token cache securely!" and a
#    plain-text cache.
#  - libX11.so.6: the broker's parent-window lookup (XOpenDisplay). Without
#    it, broker sign-in throws DllNotFoundException and falls back to a
#    browser login.
# libmsalruntime.so (the broker client, from Microsoft.Identity.Client.
# NativeInterop) is a prebuilt binary with no RUNPATH; autoPatchelfHook
# points it at Nix's libraries.
#
# 2.0.6, not nixpkgs' 2.0.1: 2.0.1 ships NativeInterop 0.19.4, whose
# libmsalruntime.so links webkit2gtk-4.0 and libsoup-2.4, both removed from
# nixpkgs (and Ubuntu). 2.0.6's NativeInterop 0.20.6 uses webkit2gtk-4.1 and
# libsoup-3.
#
# Back the version bump out once nixpkgs ships >= 2.0.6 (the throw below
# says so); keep the library fixes.
{
  lib,
  azure-artifacts-credprovider,
  buildDotnetModule,
  fetchFromGitHub,
  autoPatchelfHook,
  libsecret,
  libx11,
  webkitgtk_4_1,
  libsoup_3,
  gtk3,
  dbus,
  curl,
  openssl,
  libuuid,
  p11-kit,
  stdenv,
}:
let
  version = "2.0.6";
  app = "$out/lib/azure-artifacts-credprovider";
in
if lib.versionAtLeast azure-artifacts-credprovider.version version then
  throw ''
    nixpkgs now has azure-artifacts-credprovider ${azure-artifacts-credprovider.version}.
    Drop the version bump (version, src, nugetDeps, deps.json) from
    nix/third_party/azure-artifacts-credprovider/, keeping the library fixes,
    and check libmsalruntime.so's NEEDED libraries still resolve.''
else
  # The bump goes through buildDotnetModule's arguments: it binds nugetDeps
  # when called, so overrideAttrs can't swap the NuGet dependency set.
  (azure-artifacts-credprovider.override {
    buildDotnetModule =
      args:
      buildDotnetModule (
        args
        // {
          inherit version;
          src = fetchFromGitHub {
            owner = "microsoft";
            repo = "artifacts-credprovider";
            rev = "v${version}";
            hash = "sha256-Fqz68bZvh1KgckOINmPewjRu/JeRp/cHvHUjKD8ZkxM=";
          };
          # `nix build .#homeConfigurations."duncanbeard@ubuntu-thinkpad".pkgs.azure-artifacts-credprovider.fetch-deps`,
          # then run the result with this file's path.
          nugetDeps = ./deps.json;
        }
      );
  }).overrideAttrs
  (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ autoPatchelfHook ];
    buildInputs = (old.buildInputs or [ ]) ++ [
      libx11
      webkitgtk_4_1
      libsoup_3
      gtk3
      libsecret
      dbus
      curl
      openssl
      libuuid
      p11-kit
      stdenv.cc.cc.lib
    ];

    postInstall = (old.postInstall or "") + ''
      ln -s ${libsecret}/lib/libsecret-1.so.0 ${app}/libsecret-1.so.0
      ln -s ${libx11}/lib/libX11.so.6 ${app}/libX11.so.6
      ln -s ${libx11}/lib/libX11.so.6 ${app}/libX11.so
    '';
  })
