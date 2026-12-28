{
  config,
  home-manager,
  lib,
  nixpkgs,
  overlays,
  pkgs,
  self,
  sshHostKeyPubFiles,
  ...
}: {
  imports = [
    ../shared-config-combined.nix
    ../../modules/keyboardDarwin.nix
    ../../modules/sshd.nix
    home-manager.darwinModules.home-manager
  ];

  nixpkgs = {
    inherit overlays;

    # allowUnfree is required to install some packages that are not "free" software.
    config.allowUnfree = true;

    # The platform the configuration will be used on.
    hostPlatform = "aarch64-darwin";
  };

  cakeyboard.enable = true;
  casshd.enable = true;

  # List packages installed in system profile. To search by name, run:
  # $ nix-env -qaP | grep wget
  environment.systemPackages = with pkgs; [
    epsonscan2
    _7zz
    alacritty # GPU-accelerated terminal emulator
    darwin.xcode
    ffmpeg # Multimedia framework
    fzf # Fuzzy finder
    git
    htop # Interactive process viewer
    jetbrains-mono # JetBrains Mono font
    jq # Command line JSON processor
    neovim # Vim-fork focused on extensibility and usability
    pandoc # Universal document converter
    python3 # Python 3 programming language
    ripgrep # Faster grep
    tree # Display directories as trees
    xar
    yq # Command line YAML processor
  ];

  # Auto upgrade nix package and the daemon service.
  # services.nix-daemon.enable = true;
  # nix.package = pkgs.nix;

  # Necessary for using flakes on this system.
  nix = {
    buildMachines = [
      {
        hostName = "hydra.fritz.box";
        sshUser = "christian";
        protocol = "ssh";
        systems = ["x86_64-linux" "i686-linux"];
        maxJobs = 4;
        speedFactor = 2;
        supportedFeatures = ["big-parallel" "kvm" "nixos-test"];
      }
    ];
    settings = {
      system-features = ["nixos-test" "apple-virt"];
      extra-platforms = ["x86_64-darwin" "aarch64-darwin"];
      trusted-users = ["christianalbertsen"];
    };
    linux-builder = {
      enable = true;
      config = {
        nix.settings.sandbox = false;
        virtualisation = {
          darwin-builder = {
            diskSize = 200 * 1024;
            memorySize = 8 * 1024;
          };
          cores = 6;
        };
        users.users.builder.openssh.authorizedKeys = {
          keys =
            sshHostKeyPubFiles
            ++ [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJZNkkeqW+JI+r839524+sYNRvTxqbYeaspvOufWEtHf Hostkey odysseus"
            ]
            ++ pkgs.al_public_keys;
        };
      };
      ephemeral = true;
      maxJobs = 4;
      supportedFeatures = ["kvm" "benchmark" "big-parallel" "nixos-test"];
    };
  };

  launchd.daemons.linux-builder = {
    serviceConfig = {
      StandardOutPath = "/var/log/darwin-builder.log";
      StandardErrorPath = "/var/log/darwin-builder.log";
    };
  };

  # Create /etc/zshrc that loads the nix-darwin environment.
  programs = {
    zsh.enable = true; # default shell on catalina
    bash.enable = true;
    # fish.enable = true;

    direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
  };

  users = {
    knownUsers = ["nixbuild"];
    users.christianalbertsen = {
      home = "/Users/christianalbertsen";
      openssh.authorizedKeys.keys =
        [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJZNkkeqW+JI+r839524+sYNRvTxqbYeaspvOufWEtHf Hostkey odysseus"
        ]
        ++ pkgs.al_public_keys;
    };
    users.nixbuild = {
      createHome = true;
      description = "Building without having my root access";
      home = "/Users/nixbuild";
      isHidden = true;
      openssh.authorizedKeys = {
        keys =
          sshHostKeyPubFiles
          ++ [
            "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJZNkkeqW+JI+r839524+sYNRvTxqbYeaspvOufWEtHf Hostkey odysseus"
          ]
          ++ pkgs.al_public_keys;
      };
      shell = pkgs.bashInteractive;
      uid = 502;
    };
  };
  home-manager = {
    useUserPackages = true;
    users = {
      christianalbertsen =
        import ../../home_manager/caHomeConfig.nix {
          inherit config nixpkgs overlays;
          system_type = pkgs.stdenv.hostPlatform.system;
          pinentry = "noagent";
          forwardTo = "/Users/christianalbertsen/.forwarded-sockets";
          createForwardPath = true;
          filebotLicense = null;
          ui = false;
          desktop = false;
        }
        // {
          home.stateVersion = "24.11";
        };
    };
  };

  # Active Directory users get their Unix home from the domain, e.g.
  # /home/christian. macOS ships /home as an auto_home mount, so the path
  # never reaches /Users. Disable that mount and point its backing directory
  # at /Users: /home/<user> then resolves to the local /Users/<user>, while
  # Linux hosts keep using /home/<user> unchanged.
  environment.etc."auto_master".text = ''
    +auto_master		# Use directory service
    #/net			-hosts		-nobrowse,hidefromfinder,nosuid
    /Network/Servers	-fstab
    /-			-static
  '';

  system.activationScripts.postActivation.text = lib.mkAfter ''
    /usr/sbin/automount -vc || true
    if [ -L /System/Volumes/Data/home ]; then
      if [ "$(/usr/bin/readlink /System/Volumes/Data/home)" != /Users ]; then
        /bin/ln -sfn /Users /System/Volumes/Data/home
      fi
    elif [ -d /System/Volumes/Data/home ]; then
      /bin/rmdir /System/Volumes/Data/home
      /bin/ln -s /Users /System/Volumes/Data/home
    fi
  '';

  # Domain users come and go; create their local Mac home on sight instead of
  # touching each account by hand. The AD home stays /home/<user>, and /home
  # resolves to /Users, so sshd and the GUI login see the same directory.
  launchd.daemons.catbertsen-adhome = {
    serviceConfig = {
      ProgramArguments = [
        "${
          pkgs.writeTextFile {
            name = "catbertsen-adhome";
            executable = true;
            text = ''
              set -euo pipefail
              PATH=/usr/bin:/bin:/usr/sbin:/sbin
              /usr/bin/dscl /Search -list /Users | while IFS= read -r name; do
                [ -n "$name" ] || continue
                home="$(/usr/bin/dscacheutil -q user -a name "$name" 2>/dev/null \
                  | /usr/bin/awk -F': ' '$1 == "dir" { sub(/^ /, "", $2); print $2 }')"
                [ "$home" = "/home/$name" ] || continue
                uid="$(/usr/bin/dscacheutil -q user -a name "$name" 2>/dev/null \
                  | /usr/bin/awk -F': ' '$1 == "uid" { sub(/^ /, "", $2); print $2 }')"
                gid="$(/usr/bin/dscacheutil -q user -a name "$name" 2>/dev/null \
                  | /usr/bin/awk -F': ' '$1 == "gid" { sub(/^ /, "", $2); print $2 }')"
                target="/Users/$name"
                if [ ! -e "$target" ]; then
                  /bin/mkdir -p "$target"
                  /usr/sbin/chown "$uid:$gid" "$target"
                  /bin/chmod 700 "$target"
                fi
              done
            '';
          }
        }"
      ];
      RunAtLoad = true;
      StartInterval = 300;
      StandardErrorPath = "/var/log/catbertsen-adhome.log";
      StandardOutPath = "/var/log/catbertsen-adhome.log";
    };
  };

  system = {
    primaryUser = "christianalbertsen";

    # Set Git commit hash for darwin-version.
    configurationRevision = self.rev or self.dirtyRev or null;

    # Used for backwards compatibility, please read the changelog before changing.
    # $ darwin-rebuild changelog
    stateVersion = 6;

    # defaults = {
    #   dock.autohide = true;
    #   dock.mru-spaces = false; # Most Recently Used spaces.
    #   finder.AppleShowAllExtensions = true;
    #   finder.FXPreferredViewStyle = "icnv"; # icon view. Other options are: Nlsv (list), clmv (column), Flwv (cover flow)
    #   screencapture.location = "~/Pictures/screenshots";
    #   screensaver.askForPasswordDelay = 10; # in seconds
    # };
  };
}
