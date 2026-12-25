{
  description = "Machine definition for computers at home";

  inputs = {
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
    };
    nixpkgs = {
      url = "nixpkgs/nixos-26.11";
    };
    flake-utils = {
      url = "github:numtide/flake-utils";
    };
    nix-flake-tests.url = "github:antifuchs/nix-flake-tests";

    automatic-ripping-machine = {
      url = "github:xieve/automatic-ripping-machine/dev?dir=nixos";
      # inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-luks-yk = {
      url = "github:akkesm/nixos-luks-yk";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:/Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        disko.follows = "disko";
      };
    };
  };

  outputs = {
    automatic-ripping-machine,
    disko,
    flake-utils,
    home-manager,
    lanzaboote,
    nix-darwin,
    nix-flake-tests,
    nixos-anywhere,
    nixos-hardware,
    nixos-luks-yk,
    nixpkgs,
    self,
    sops-nix,
    ...
  } @ inputs: let
    overlays = [
      (import ./packages/linux/overlay.nix)
      (import ./packages/ssh/overlay.nix)
      (import ./packages/darwin/overlay.nix)
      (import ./packages/ipxe/overlay.nix)
      nixos-luks-yk.overlay
    ];
    mypkgs = system:
      import inputs.nixpkgs {
        inherit system overlays;
        config.allowUnfreePredicate = pkg:
          builtins.elem (nixpkgs.lib.getName pkg) [
            "google-chrome"
          ];
      };

    sshHostKeyPubFiles = map builtins.readFile (map (value: value + "/extra-files/etc/ssh/ssh_host_ed25519_key.pub") (builtins.filter (value: builtins.hasAttr "extra-files" (builtins.readDir value)) (builtins.filter (value: !isNull value) (nixpkgs.lib.mapAttrsToList (name: type:
      if type == "directory"
      then (./computers + "/${name}")
      else null) (builtins.readDir ./computers)))));
  in
    {
      homeConfigurations = {
        christian_at_hydra = let
          system = "x86_64-linux";
        in
          home-manager.lib.homeManagerConfiguration {
            pkgs = nixpkgs.legacyPackages.${system};
            modules = [
              ./home_manager/caHomeConfig.nix
              {
                programs = {
                  home-manager.enable = true;
                  git.enable = true;
                };
                home = {
                  username = "christian";
                  homeDirectory = "/home/christian";
                  stateVersion = "25.11";
                };
              }
            ];

            extraSpecialArgs = {
              inherit inputs overlays nixpkgs;
              pinentry = "bemenu";
              forwardTo = "/home/christian/.forwarded-sockets";
              createForwardPath = true;
              withExtraSocket = false;
              filebotLicense = null;
              system_type = system;
              ui = true;
              desktop = true;
            };
          };
        to6338 = let
          system = "x86_64-linux";
        in
          home-manager.lib.homeManagerConfiguration {
            pkgs = nixpkgs.legacyPackages.${system};
            modules = [
              ./home_manager/caHomeConfig.nix
              {
                programs = {
                  home-manager.enable = true;
                  git.enable = true;
                };
                home = {
                  username = "to6338";
                  homeDirectory = "/home/to6338";
                  stateVersion = "25.11";
                };
              }
            ];

            extraSpecialArgs = {
              inherit system inputs overlays nixpkgs;
              system_type = system;
              pinentry = "bemenu";
              ui = true;
              desktop = true;
              forwardTo = "/home/to6338/.forwarded-sockets";
              createForwardPath = true;
              withExtraSocket = false;
              filebotLicense = null;
            };
          };
        christian_at_mini = let
          system = "aarch64-darwin";
        in
          home-manager.lib.homeManagerConfiguration {
            pkgs = nixpkgs.legacyPackages.${system};
            modules = [
              ./home_manager/caHomeConfig.nix
              {
                programs = {
                  home-manager.enable = true;
                  git.enable = true;
                };
                home = {
                  username = "christianalbertsen";
                  homeDirectory = "/Users/christianalbertsen";
                  stateVersion = "24.11";
                };
              }
            ];

            extraSpecialArgs = {
              inherit system inputs overlays nixpkgs;
              system_type = "aarch64-darwin";
              createForwardPath = true;
              forwardTo = "/Users/christianalbertsen/.forwarded-sockets";
              pinentry = "noagent";
              withExtraSocket = false;
              filebotLicense = null;
              desktop = true;
              ui = false;
            };
          };
      };
    }
    // flake-utils.lib.eachDefaultSystem (system: {
      checks = let
        pkgs = mypkgs system;
      in {
        ssh = nix-flake-tests.lib.check {
          inherit pkgs;
          tests = import ./functions/tests/ssh.nix {inherit pkgs;};
        };
      };

      packages = {
        inherit (mypkgs system) ipxe_partition scangearmp2-sane;
      };

      devShells.default = let
        pkgs = mypkgs system;
        install_remote = pkgs.writeShellApplication {
          name = "install-remote";
          runtimeInputs = [
            nixos-anywhere.packages."${system}".nixos-anywhere
            pkgs.git
            pkgs.sudo
          ];
          text = ''
            hostname="$1"; shift

            cd "$(git rev-parse --show-toplevel)"
            echo -n Disk Encryption Password:
            read -rs USER_PASSWORD
            nixos-anywhere -f ".#''${hostname}_install" --disk-encryption-keys /tmp/secret.key <(echo -n "''${USER_PASSWORD}") --extra-files "computers/''${hostname}/extra-files" "root@''${hostname}.fritz.box"
          '';
        };
      in
        pkgs.mkShell {
          nativeBuildInputs = with pkgs;
            [
              alejandra
              ansible-lint
              deadnix
              gcc
              git
              git-crypt
              jq
              nixos-anywhere.packages."${system}".nixos-anywhere
              openssl
              powershell
              sops
              ssh-to-age
              statix
              yamlfmt
              yamllint
              yj
              yubikey-personalization
            ]
            ++ (
              if pkgs.lib.strings.hasSuffix "-linux" system
              then [
                cloud-utils
                cryptsetup
                hextorb
                install_remote
                pbkdf2-sha512
                rbtohex
              ]
              else []
            );
        };
    })
    // {
      nixosConfigurations = let
        lib = inputs.nixpkgs.lib;
        commonSpecialArgs = {
          inherit automatic-ripping-machine disko home-manager lanzaboote nixos-anywhere nixpkgs overlays sops-nix;
        };
        hostModules = name: host:
          [
            ./computers/${name}/configuration.nix
          ]
          ++ (host.extraModules or []);
        bootModules = host: install: let
          override = {lib, ...}: {
            config = {
              boot.lanzaboote.enable = lib.mkOverride 0 true;
              boot.loader.systemd-boot.enable = lib.mkOverride 0 false;
            };
          };
          installOverride = {lib, ...}: {
            config = {
              boot.lanzaboote.enable = lib.mkOverride 0 false;
              boot.loader.systemd-boot.enable = lib.mkOverride 0 true;
            };
          };
        in
          lib.optional host.uefi (
            if install
            then installOverride
            else override
          );
        mkHost = name: host:
          inputs.nixpkgs.lib.nixosSystem {
            inherit (host) system;
            modules = hostModules name host ++ bootModules host false;
            specialArgs = commonSpecialArgs // (host.extraSpecialArgs or {});
          };
        mkInstall = name: host:
          inputs.nixpkgs.lib.nixosSystem {
            inherit (host) system;
            modules = hostModules name host ++ bootModules host true;
            specialArgs = commonSpecialArgs // (host.extraSpecialArgs or {});
          };
        hostDefinitions = {
          hydra = {
            system = "x86_64-linux";
            uefi = true;
            extraSpecialArgs = {
              inherit self sshHostKeyPubFiles;
            };
          };
          alexandria = {
            system = "x86_64-linux";
            uefi = true;
          };
          ulpia = {
            system = "x86_64-linux";
            uefi = true;
          };
          athen = {
            system = "x86_64-linux";
            uefi = true;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
          };
          odysseus = {
            system = "x86_64-linux";
            uefi = true;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
          };
          ulysses = {
            system = "x86_64-linux";
            uefi = true;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
          };
          harvey = {
            system = "x86_64-linux";
            uefi = true;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
          };
          axum = {
            system = "aarch64-linux";
            uefi = false;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
            extraModules = [
              {
                nixpkgs.hostPlatform = "aarch64-linux";
              }
            ];
          };
          cyrene = {
            system = "aarch64-linux";
            uefi = false;
            extraSpecialArgs = {
              inherit nixos-hardware;
            };
            extraModules = [
              {
                nixpkgs.hostPlatform = "aarch64-linux";
              }
            ];
          };
        };
      in
        lib.listToAttrs (
          lib.concatMap (name: [
            {
              name = name;
              value = mkHost name hostDefinitions.${name};
            }
            {
              name = "${name}_install";
              value = mkInstall name hostDefinitions.${name};
            }
          ]) (builtins.attrNames hostDefinitions)
        );

      darwinConfigurations."mini" = nix-darwin.lib.darwinSystem {
        modules = [
          ./computers/mini/configuration.nix
        ];
        specialArgs = {
          inherit home-manager nixpkgs self overlays sshHostKeyPubFiles;
          system = "aarch64-darwin";
        };
      };

      homeManagerModules.caUserEnvironment = {...}: {
        imports = [
          ./home_manager/bashprofile.nix
          ./home_manager/cagit.nix
          ./home_manager/cagpg.nix
          ./home_manager/cassh.nix
          ./home_manager/chrome.nix
          ./home_manager/filebot.nix
          ./home_manager/neovim.nix
          ./home_manager/neovim.nix
          ./home_manager/packages.nix
          ./home_manager/passwordstore.nix
          ./home_manager/sway.nix
        ];
      };

      overlays = {
        linux = import ./packages/linux/overlay.nix;
        ssh = import ./packages/ssh/overlay.nix;
        darwin = import ./packages/darwin/overlay.nix;
        ipxe = import ./packages/ipxe/overlay.nix;
      };
    };
}
