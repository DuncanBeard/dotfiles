# Rex on Linux, from the flake's rex-<channel> inputs (rexFlakes, passed in by
# mkHome in ../flake.nix). Set my.rex.channel / my.rex.server per user or host
# there, e.g. `modules = [ { my.rex.server = true; } ]`.
# Windows' equivalents are chezmoi's rexChannel and rexServer answers.
{ config, lib, pkgs, rexFlakes, ... }:
let
  cfg = config.my.rex;
  system = pkgs.stdenv.hostPlatform.system;
in
{
  # Every channel ships the same module; its options take the package below.
  imports = [ rexFlakes.snapshot.homeManagerModules.default ];

  options.my.rex = {
    channel = lib.mkOption {
      type = lib.types.enum (lib.attrNames rexFlakes);
      default = "snapshot";
      description = "Rex release channel: which rex-<channel> flake input to install.";
    };

    server = lib.mkEnableOption ''
      a long-running Rex server (systemd user service). Off, the first `rex`
      command starts a server, which exits after its last session closes. To
      keep it running while logged out, also run `loginctl enable-linger`
      once (bootstrap.sh --linger does)'';
  };

  config = {
    # The rex command, plus Rex's terminfo in ~/.terminfo and its ssh guard in
    # ~/.ssh/config, so ssh from a Rex terminal doesn't send TERM=xterm-rex to
    # hosts that lack it.
    programs.rex = {
      enable = true;
      package = rexFlakes.${cfg.channel}.packages.${system}.rex;
    };

    services.rex.enable = cfg.server;

    # zsh completion, generated at build time from the installed rex and put in
    # ~/.nix-profile/share/zsh/site-functions, which HM's zsh puts on fpath.
    home.packages = [
      (pkgs.runCommand "rex-zsh-completion" { } ''
        mkdir -p $out/share/zsh/site-functions
        ${lib.getExe config.programs.rex.package} completion zsh \
          > $out/share/zsh/site-functions/_rex
      '')
    ];
  };
}
