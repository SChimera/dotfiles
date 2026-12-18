{
  description = "NixOS configuration for my hosts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-tailscale.url = "github:NixOS/nixpkgs/ea90dbb64b4a476a20f3d861aa7861a19af2832b";
    # Dedicated input so fast-moving developer tools track nixpkgs' newest packaged versions
    # without dragging the unstable desktop stack. `nix flake update nixpkgs-ai-tools` to bump.
    # master, not nixos-unstable: package updates land here first,
    # channel promotion lags days behind.
    nixpkgs-ai-tools.url = "github:NixOS/nixpkgs/master";

    # Track Codex releases independently of nixpkgs. `nix flake update codex` to bump.
    codex = {
      url = "github:sadjow/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs-ai-tools";
    };

    herdr = {
      url = "github:herdrdev/herdr/v0.9.5";
      inputs.nixpkgs.follows = "nixpkgs-ai-tools";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    niri-flake = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # Track the default branch, not /stable: the stable branch is frozen
    # (Apr 2026) and still ships a greeter niri config with the removed
    # `keep-max-bpc-unchanged` debug node, which breaks under niri-unstable.
    # Default branch keeps pace with the bleeding-edge niri we run.
    dms = {
      url = "github:AvengeMedia/DankMaterialShell";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    dms-dankscale = {
      url = "github:dwright134/dms-dankscale";
      flake = false;
    };

    # Greeter split out of DankMaterialShell (2026-07-24): DMS dropped its
    # nixosModules.greeter; the login screen now lives here as its own flake.
    # Provides programs.dms-greeter (was programs.dank-material-shell.greeter).
    dank-greeter = {
      url = "github:AvengeMedia/dank-greeter";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    danksearch = {
      url = "github:AvengeMedia/danksearch";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pinned to the nixos-26.11 branch to match stable nixpkgs + home-manager.
    # Intentionally NOT following our nixpkgs: nixvim builds against its own
    # tested nixos-26.11 pin, which avoids the programs.nixvim.nixpkgs.source
    # warning (at the cost of a second, near-identical nixpkgs in the lock).
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
    };

    # Nix packaging of sgtaziz/lian-li-linux (fan/RGB control for the SL V2).
    # No nixpkgs follows on purpose: with one, every stable bump re-derived the
    # whole Tauri crate graph (webkit2gtk-sys etc.) from source — a build no
    # cache has. Against its own locked nixpkgs it only rebuilds when this
    # input is bumped, at the price of a duplicate webkit closure in the store.
    lian-li-linux.url = "github:SChimera/lian-li-linux-nix";
  };

  outputs = { self, nixpkgs, nixpkgs-unstable, nixpkgs-ai-tools, home-manager, niri-flake, dms, danksearch, disko, ... }@inputs:
    let
      local = import ./local.nix;

      mkHost = { hostname, username, hostConfig ? {}, system ? "x86_64-linux" }:
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit inputs hostname username hostConfig;
            pkgs-unstable = import nixpkgs-unstable { inherit system; config.allowUnfree = true; };
            pkgs-ai-tools = import nixpkgs-ai-tools { inherit system; config.allowUnfree = true; };
          };
          modules = [
            ./nixos/common.nix
            ./nixos/hosts/${hostname}.nix
            ./nixos/hosts/${hostname}-disko.nix
            disko.nixosModules.disko
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = {
                inherit inputs username hostConfig;
                pkgs-unstable = import nixpkgs-unstable { inherit system; config.allowUnfree = true; };
                pkgs-ai-tools = import nixpkgs-ai-tools { inherit system; config.allowUnfree = true; };
              };
              # niri-flake.nixosModules.niri auto-injects homeModules.config into
              # sharedModules. Do not add homeModules.niri here — it re-imports
              # homeModules.config and duplicates the programs.niri.package option.
              home-manager.users.${username} = import ./home/hosts/${hostname}.nix;
            }
          ];
        };
    in {
      formatter."x86_64-linux" = nixpkgs.legacyPackages."x86_64-linux".alejandra;

      # Install tools use the same locked inputs as the host configurations.
      packages."x86_64-linux" = {
        disko = disko.packages."x86_64-linux".default;
        nixos-anywhere = nixpkgs.legacyPackages."x86_64-linux".nixos-anywhere;
      };

      nixosConfigurations = {
        haven = mkHost {
          hostname = "haven";
          username = local.haven.username;
          hostConfig = local.haven.hostConfig;
        };
        framework = mkHost {
          hostname = "framework";
          username = local.framework.username;
          hostConfig = local.framework.hostConfig;
        };
        # Enable signing before sealing the disk key to the boot policy.
        framework-secureboot = self.nixosConfigurations.framework.extendModules {
          modules = [
            ({ lib, ... }: {
              boot.lanzaboote.measuredBoot.enable = lib.mkForce false;
            })
          ];
        };
        # First installation, before this laptop has its own Secure Boot keys.
        framework-bootstrap = self.nixosConfigurations.framework-secureboot.extendModules {
          modules = [
            ({ lib, ... }: {
              boot.lanzaboote.enable = lib.mkForce false;
            })
          ];
        };
      };

      # `nix flake check` builds each host's toplevel so CI / pre-push catches
      # eval errors and broken modules without a full nixos-rebuild.
      checks."x86_64-linux" = builtins.mapAttrs
        (_: cfg: cfg.config.system.build.toplevel)
        self.nixosConfigurations;
    };
}
