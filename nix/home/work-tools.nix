# Work tools for Ubuntu work laptops: Azure, Kubernetes, devenv (per-repo
# .NET SDKs; the Azure Artifacts NuGet credential provider stays here),
# PowerShell, Docker, VS Code, Remote Desktop and Git Credential Manager
# (Azure Repos).
#
# Gate: `my.workTools.enable`, set per host in ../flake.nix. Separate from
# `my.work` (git email, every work login incl. WSL and containers) and from
# `my.workstation` (personal dev tools).
#
# Two halves, like ./intune.nix:
#  - User (here, applied by `hms`): the CLIs and GUI apps below.
#  - System (needs root): `workstation-setup` (./workstation-setup.nix)
#    installs the Docker daemon from apt and adds you to the docker group.
#
# Not here, and why:
#  - Windows App (Remote Desktop): Microsoft doesn't make one for Linux.
#    Remmina/FreeRDP cover plain RDP; Cloud PCs and AVD use the web client
#    (https://windows.cloud.microsoft) in Edge.
#  - Teams: no Linux client since 2022. Use the web app in Edge (Apps >
#    Install Teams). teams-for-linux in nixpkgs is a community wrapper, not
#    Microsoft's.
{ config, lib, pkgs, ... }:
let
  cleanChildEnv = import ./lib/clean-child-env.nix { inherit lib pkgs; };

  # Like Ghostty (./linux-desktop.nix): nixGL for Nix's Mesa, so Electron
  # gets GPU acceleration, then cleanChildEnv so its terminals, tasks and
  # extensions' processes don't inherit that environment.
  vscode = cleanChildEnv (config.lib.nixGL.wrap pkgs.vscode);

  # Git Credential Manager, opening Entra sign-in in Edge (Intune-registered,
  # so Conditional Access passes) rather than the default browser. GCM opens
  # it with the first `xdg-open` on its PATH; nixpkgs' wrapper also turns the
  # Intune broker off (GCM_MSAUTH_USEBROKER=false), so this is the only path.
  # Order: cleanChildEnv saves the environment, gcmEdge puts the Edge
  # `xdg-open` first, then nixpkgs' wrapper adds its LD_LIBRARY_PATH etc.;
  # the shim restores the saved environment before starting apt's Edge.
  edgeOpen = pkgs.writeShellScriptBin "xdg-open" ''
    . ${cleanChildEnv.restoreScript}
    # Detached: GCM pipes our stdout and stops reading when it exits.
    for b in /usr/bin/microsoft-edge /usr/bin/xdg-open; do
      [ -x "$b" ] && exec ${pkgs.util-linux}/bin/setsid -f "$b" "$@" >/dev/null 2>&1 </dev/null
    done
    echo "xdg-open (GCM): no Edge or xdg-open in /usr/bin" >&2
    exit 127
  '';
  gcmEdge = pkgs.writeShellScriptBin "git-credential-manager" ''
    export PATH="${edgeOpen}/bin:$PATH"
    exec -a "$0" "${pkgs.git-credential-manager}/bin/git-credential-manager" "$@"
  '';
  git-credential-manager = cleanChildEnv gcmEdge;
in
{
  options.my.workTools.enable = lib.mkEnableOption ''
    work tools: az, bicep, kubectl/k9s/kubelogin/helm, devenv, PowerShell,
    Docker client and sandboxes (sbx), VS Code, Remmina. Ubuntu desktops; set per host in flake.nix'';

  config = lib.mkIf config.my.workTools.enable {
    assertions = [{
      assertion = config.my.work;
      message = "my.workTools.enable is for work machines; set my.work too.";
    }];

    home.packages = with pkgs; [
      # Azure. `az extension add` works for pure-Python extensions; ones with
      # native dependencies go in azure-cli.withExtensions [ ... ] instead.
      azure-cli
      bicep

      # Kubernetes. kubelogin is Azure's (AKS/Entra); the OIDC one is
      # kubelogin-oidc.
      kubectl
      kubecolor
      kubelogin
      kubectx      # kubectx + kubens
      kustomize
      k9s
      kubernetes-helm

      # .NET SDKs come per repo from its devenv.nix (`devenv shell`, or the
      # zsh hook below). The credential provider stays here: it serves every
      # Azure DevOps feed and runs on whichever dotnet starts the restore.
      devenv
      powershell
      # NuGet auth for Azure DevOps feeds; found via NUGET_PLUGIN_PATHS below.
      azure-artifacts-credprovider

      # Docker client, with the compose and buildx plugins. The daemon comes
      # from apt (`workstation-setup`).
      docker-client
      # Docker Sandboxes (`sbx`): agents in microVMs. Self-contained (its own
      # kernel and containerd shims, needs /dev/kvm), not a plugin of the
      # daemon above. Unfree; get.docker.com's SBX=1 installs the same thing.
      docker-sbx

      # Editor and Remote Desktop
      vscode
      remmina
      freerdp      # sdl-freerdp/xfreerdp, e.g. /sec:aad for Entra-joined hosts

      # On PATH too for `git credential-manager diagnose` etc.
      git-credential-manager
    ];

    home.sessionVariables = {
      # Azure Artifacts Credential Provider for `dotnet restore` (sign in once
      # with `dotnet restore --interactive`). The DLL, not bin/'s wrapper:
      # NuGet on .NET only runs plugins as `dotnet <dll>`. Through the
      # profile, not the store path, so it stays valid across `hms` without
      # logging out. Replaces ~/.nuget/plugins, which NuGet skips while this
      # is set.
      NUGET_PLUGIN_PATHS = "${config.home.profileDirectory}/lib/azure-artifacts-credprovider/CredentialProvider.Microsoft.dll";
      # az uses Nix's bicep instead of downloading its own to ~/.azure/bin
      # (az config bicep.use_binary_from_path, as an environment variable).
      AZURE_BICEP_USE_BINARY_FROM_PATH = "true";
    };

    # Git Credential Manager for Azure Repos (dev.azure.com and the legacy
    # *.visualstudio.com hosts, e.g. msazure). Entra sign-in in Edge (see
    # git-credential-manager above); tokens in GNOME Keyring.
    # Scoped to those hosts so gh stays github.com's helper. This replaces
    # `git-credential-manager configure`, which can't write HM's read-only
    # git config. The "" resets any helper inherited from a wider scope.
    programs.git.settings.credential =
      let
        gcm.helper = [ "" "${git-credential-manager}/bin/git-credential-manager" ];
      in {
        credentialStore = "secretservice";
        "https://dev.azure.com" = gcm // { useHttpPath = true; };
        "https://*.visualstudio.com" = gcm;
      };

    # Colourised kubectl. zsh expands aliases recursively, so oh-my-zsh's
    # `k` (and kgp, ...) go through kubecolor too.
    home.shellAliases.kubectl = "kubecolor";
    programs.zsh.oh-my-zsh.plugins = [ "kubectl" ];
    programs.zsh.initContent = ''
      compdef kubecolor=kubectl
      # cd into a repo with a devenv.nix (after `devenv allow`) opens its
      # `devenv shell`; cd out of it to leave.
      eval "$(${pkgs.devenv}/bin/devenv hook zsh)"
    '';
  };
}
