{
  config,
  disko,
  lanzaboote,
  modulesPath,
  nixos-hardware,
  nixpkgs,
  pkgs,
  sops-nix,
  ...
}: {
  imports = [
    disko.nixosModules.disko
    ../modules
    lanzaboote.nixosModules.lanzaboote
    (modulesPath + "/profiles/base.nix")
    nixos-hardware.nixosModules.microsoft-surface-pro-intel
    ./shared-config.nix
    sops-nix.nixosModules.sops
  ];

  config = {
    boot = {
      loader.systemd-boot.enable = nixpkgs.lib.mkForce false;
      lanzaboote = {
        enable = true;
      };
    };
    cadrives = {
      enable = true;
      boot = null;
      swapsize = "32G";
      espsize = "1G";
      homesFor = ["christian" "marianne"];
    };
    caembedded = {
      enable = true;
      sshKey = "/etc/ssh/ssh_host_ed25519_key";
    };
    capostfix = {
      enable = true;
      connection = "smtp.protonmail.ch:587";
      mydomain = "wudika.de";
    };
    caprinters = {
      enable = true;
      printers = {
        kyocera.enable = true;
        canon.enable = true;
      };
    };
    cawayland = {
      enable = true;
      displayManager = "gdm";
    };
    causers = {
      desktop = true;
      ui = true;
    };
    services = {
      pcscd.enable = true;
      fwupd = {
        enable = true;
      };
    };
    networking = {
      firewall.enable = false;
      networkmanager = {
        enable = true;
        ensureProfiles = {
          environmentFiles = [
            config.sops.secrets."networks/variables".path
          ];
          profiles = {
            Ginsterweg12Lorenzen = {
              connection = {
                id = "Ginsterweg12Lorenzen";
                password = "$Ginsterweg12Lorenzen";
                type = "wifi";
              };
            };
          };
        };
      };
    };

    hardware = {
      bluetooth = {
        enable = true;
        powerOnBoot = true;
        settings = {
          General = {
            # Shows battery charge of connected devices on supported
            # Bluetooth adapters. Defaults to 'false'.
            Experimental = true;
            # When enabled other devices can connect faster to us, however
            # the tradeoff is increased power consumption. Defaults to
            # 'false'.
            FastConnectable = true;
          };
          Policy = {
            # Enable all controllers when they are found. This includes
            # adapters present on start as well as adapters that are plugged
            # in later on. Defaults to 'true'.
            AutoEnable = true;
          };
        };
      };
      sensor.iio.enable = true;
      microsoft-surface.kernelVersion = "longterm";
    };

    virtualisation.libvirtd = {
      enable = true;
      qemu = {
        swtpm.enable = true;
      };
    };
    programs.virt-manager.enable = true;
    virtualisation.spiceUSBRedirection.enable = true;
    users.groups.libvirtd.members = ["christian"];
    users.groups.kvm.members = ["christian"];
    environment.systemPackages = with pkgs; [
      gnome-boxes
      dnsmasq
      phodav
      dos2unix
      gcab
      surface-control
      wimlib
      sbctl
    ];
    system.stateVersion = "25.11";
  };
}
