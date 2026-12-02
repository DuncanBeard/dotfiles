# Work tools for Ubuntu work laptops: Azure, Kubernetes, .NET, PowerShell,
# Docker, VS Code and Remote Desktop.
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

  dotnet = pkgs.dotnet-sdk_10;
in
{
  options.my.workTools.enable = lib.mkEnableOption ''
    work tools: az, bicep, kubectl/k9s/kubelogin/helm, .NET, PowerShell,
    Docker client, VS Code, Remmina. Ubuntu desktops; set per host in flake.nix'';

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

      # .NET and PowerShell
      dotnet
      powershell

      # Docker client, with the compose and buildx plugins. The daemon comes
      # from apt (`workstation-setup`).
      docker-client

      # Editor and Remote Desktop
      vscode
      remmina
      freerdp      # sdl-freerdp/xfreerdp, e.g. /sec:aad for Entra-joined hosts
    ];

    home.sessionVariables = {
      # Through the profile, not the store path, so it stays valid across
      # `hms` without logging out. Apphosts (`dotnet publish` output, global
      # tools) find the runtime with it.
      DOTNET_ROOT = "${config.home.profileDirectory}/share/dotnet";
      # az uses Nix's bicep instead of downloading its own to ~/.azure/bin
      # (az config bicep.use_binary_from_path, as an environment variable).
      AZURE_BICEP_USE_BINARY_FROM_PATH = "true";
    };
    # `dotnet tool install -g`
    home.sessionPath = [ "$HOME/.dotnet/tools" ];

    # Colourised kubectl. zsh expands aliases recursively, so oh-my-zsh's
    # `k` (and kgp, ...) go through kubecolor too.
    home.shellAliases.kubectl = "kubecolor";
    programs.zsh.oh-my-zsh.plugins = [ "kubectl" ];
    programs.zsh.initContent = ''
      compdef kubecolor=kubectl
    '';
  };
}
