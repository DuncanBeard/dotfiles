{
  description = "Duncan's machines: nix-darwin + Home Manager (macOS), Home Manager (Linux)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ self, nix-darwin, nixpkgs, nix-homebrew, home-manager }:
  let
    inherit (nixpkgs) lib;

    # Standalone Home Manager for Linux (any distro; not NixOS).
    mkHome = { name, system, username, modules ? [ ] }:
      home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
        modules = [
          ./home/linux.nix
          {
            home.username = username;
            home.homeDirectory = if username == "root" then "/root" else "/home/${username}";
            my.hmConfigName = name;
          }
        ] ++ modules;
      };

    # Linux usernames that get a generic config, and what each one implies.
    # The username is the Nix stand-in for chezmoi's `email` prompt (flake
    # evaluation can't prompt), so a work login picks the work identity on any
    # box: WSL, a Linux machine, a container.
    users = {
      duncan = [ ];
      root = [ ];
      duncanbeard = [ { my.email = "duncanbeard@microsoft.com"; } ];
    };

    # Generic configs: "duncan@x86_64-linux", "root@aarch64-linux", etc.
    # bootstrap.sh falls back to these when there's no "user@hostname" entry.
    # They're lean (no workstation packages), which suits servers and Pis.
    # root covers containers/LXC, where Nix runs without a daemon as root.
    generic = lib.listToAttrs (lib.concatMap (system:
      lib.mapAttrsToList (username: modules: rec {
        name = "${username}@${system}";
        value = mkHome { inherit name system username modules; };
      }) users
    ) [ "x86_64-linux" "aarch64-linux" ]);

    # Named hosts win over the generic configs (bootstrap.sh tries these first).
    hosts = {
      # Steam Deck: SteamOS's default user and hostname.
      "deck@steamdeck" = mkHome {
        name = "deck@steamdeck"; system = "x86_64-linux"; username = "deck";
        modules = [ ./home/steamdeck.nix ];
      };
      # "duncan@thallium" = mkHome {
      #   name = "duncan@thallium"; system = "x86_64-linux"; username = "duncan";
      #   modules = [ { my.workstation = true; } ];
      # };
    };
  in
  {
    # Build darwin flake using:
    # $ sudo darwin-rebuild switch --flake ~/.dotfiles/nix
    darwinConfigurations."Duncans-MacBook-Pro" = nix-darwin.lib.darwinSystem {
      specialArgs = { inherit self; };
      modules = [
        ./darwin.nix
        nix-homebrew.darwinModules.nix-homebrew
        home-manager.darwinModules.home-manager
      ];
    };

    homeConfigurations = generic // hosts;

    # Expose the package set, including overlays, for convenience.
    darwinPackages = self.darwinConfigurations."Duncans-MacBook-Pro".pkgs;
  };
}
