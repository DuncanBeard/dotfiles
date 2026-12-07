{
  description = "Duncan's machines: nix-darwin + Home Manager (macOS), Home Manager (Linux)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # Rex, prebuilt, one input per release channel (my.rex.channel picks one;
    # see home/rex.nix). Each lock pins one release; `nix flake update
    # rex-snapshot --flake ~/.dotfiles/nix` moves that channel to its newest.
    # Add rex-stable here once a stable release is published.
    rex-preview.url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
    rex-preview.inputs.nixpkgs.follows = "nixpkgs";
    rex-snapshot.url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
    rex-snapshot.inputs.nixpkgs.follows = "nixpkgs";
    # GPU drivers for Nix GUI apps on Linux desktops (home/linux-desktop.nix).
    # Following nixpkgs keeps its Mesa in step with the apps' libraries.
    nixgl.url = "github:nix-community/nixGL";
    nixgl.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ self, nix-darwin, nixpkgs, nix-homebrew, home-manager, ... }:
  let
    inherit (nixpkgs) lib;

    # Channel name -> Rex flake, for home/rex.nix.
    rexFlakes = {
      preview = inputs.rex-preview;
      snapshot = inputs.rex-snapshot;
    };

    # Standalone Home Manager for Linux (any distro; not NixOS).
    mkHome = { name, system, username, modules ? [ ] }:
      home-manager.lib.homeManagerConfiguration {
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
          overlays = [ self.overlays.default ];  # ./overlay.nix
        };
        extraSpecialArgs = { inherit rexFlakes; inherit (inputs) nixgl; };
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
    # evaluation can't prompt), so a work login gets the work setup on any
    # box: WSL, a Linux machine, a container.
    users = system: {
      duncan = [ ];
      root = [ ];
      # On x86_64 this is the Ubuntu desktop, so it also gets Ghostty, Nerd
      # Fonts, GPU drivers, and GNOME settings and dock pins.
      duncanbeard = [ { my.work = true; } ]
        ++ lib.optional (system == "x86_64-linux") ./home/ubuntu-desktop.nix;
    };

    # Generic configs: "duncan@x86_64-linux", "root@aarch64-linux", etc.
    # bootstrap.sh falls back to these when no "user@hostname" entry (or
    # pattern, see hosts) matches.
    # They're lean (no workstation packages), which suits servers and Pis.
    # root covers containers/LXC, where Nix runs without a daemon as root.
    generic = lib.listToAttrs (lib.concatMap (system:
      lib.mapAttrsToList (username: modules: rec {
        name = "${username}@${system}";
        value = mkHome { inherit name system username modules; };
      }) (users system)
    ) [ "x86_64-linux" "aarch64-linux" ]);

    # Named hosts win over the generic configs (bootstrap.sh tries these first).
    # A name can be a glob pattern ("duncanbeard@*ubuntu*"): bootstrap.sh picks
    # it for a matching user@hostname with no exact entry, if it's for that
    # machine's system. `hms` then keeps using it.
    hosts = {
      # Steam Deck: SteamOS's default user and hostname.
      "deck@steamdeck" = mkHome {
        name = "deck@steamdeck"; system = "x86_64-linux"; username = "deck";
        modules = [ ./home/steamdeck.nix ];
      };
      # "duncan@thallium" = mkHome {
      #   name = "duncan@thallium"; system = "x86_64-linux"; username = "duncan";
      #   modules = [ { my.workstation = true; my.rex.server = true; } ];
      # };
      "duncanbeard@DESKTOP-15ETK0O" = mkHome {
        name = "duncanbeard@DESKTOP-15ETK0O"; system = "x86_64-linux"; username = "duncanbeard";
        modules = [ { my.work = true; my.workstation = true; my.rex.server = true; } ];
      };

      # Intune-enrolled Ubuntu laptops: the duncanbeard login on any host with
      # "ubuntu" in its name (ubuntu-thinkpad, zbook-ubuntu, ...). The generic
      # duncanbeard setup plus `intune-setup` (home/intune.nix), the work tools
      # (home/work-tools.nix), Lemonade (my.localLLM), RAPL energy-counter
      # access (my.energyCounters; both installed by `workstation-setup`) and
      # the Windows-style taskbar and Start menu (home/gnome-taskbar.nix).
      # Matched on the hostname, so WSL (which takes Windows' hostname) and
      # personal boxes don't get them.
    } // lib.genAttrs [
      "duncanbeard@*ubuntu*"
    ] (name: mkHome {
      inherit name; system = "x86_64-linux"; username = "duncanbeard";
      modules = (users "x86_64-linux").duncanbeard ++ [ {
        my.intune.enable = true;
        my.workTools.enable = true;
        my.localLLM.enable = true;
        my.energyCounters.enable = true;
        my.gnomeTaskbar.enable = true;
      } ];
    });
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

    # Package fixes for every package set above (mkHome, darwin.nix).
    overlays.default = import ./overlay.nix;

    # `nix flake check`: each overlay fix is in what the hosts actually use.
    checks.x86_64-linux.opensc-idprime-kxc =
      let host = self.homeConfigurations."duncanbeard@*ubuntu*"; in
      import ./checks/opensc-idprime-kxc.nix {
        inherit (host.pkgs) runCommand opensc;
        hostModule = host.config.home.file.".local/lib/pkcs11/opensc-pkcs11.so".source;
      };
    checks.x86_64-linux.python-fido2-pcsc-p1 =
      let host = self.homeConfigurations."duncanbeard@*ubuntu*"; in
      import ./checks/python-fido2-pcsc-p1.nix {
        inherit (host.pkgs) runCommand python3;
        bridge = lib.findFirst (p: (p.pname or "") == "fido2-hid-bridge")
          (throw "no fido2-hid-bridge in the Intune laptops' home.packages")
          host.config.home.packages;
      };
    checks.x86_64-linux.ghostty-touch-scroll =
      let host = self.homeConfigurations."duncanbeard@*ubuntu*"; in
      import ./checks/ghostty-touch-scroll.nix {
        inherit (host.pkgs) runCommand closureInfo ghostty;
        hostGhostty = host.config.programs.ghostty.package;
      };

    # Expose the package set, including overlays, for convenience.
    darwinPackages = self.darwinConfigurations."Duncans-MacBook-Pro".pkgs;
  };
}
