{
  config,
  disko,
  lanzaboote,
  lib,
  # modulesPath,
  nixos-hardware,
  nixpkgs,
  pkgs,
  sops-nix,
  ...
}: {
  imports = [
    lanzaboote.nixosModules.lanzaboote
    disko.nixosModules.disko
    # (modulesPath + "/installer/scan/not-detected.nix")
    # (modulesPath + "/profiles/base.nix")
    sops-nix.nixosModules.sops
    nixos-hardware.nixosModules.common-pc
    nixos-hardware.nixosModules.common-pc-ssd
    nixos-hardware.nixosModules.common-cpu-intel
    nixos-hardware.nixosModules.common-gpu-nvidia-nonprime
    ./sops.nix
    ../shared-config-combined.nix
    ../../modules/cadrives.nix
    ../../modules/acme.nix
    ../../modules/keyboard.nix
    ../../modules/networking.nix
    ../../modules/postfix.nix
    ../../modules/saned.nix
    ../../modules/serial-console.nix
    ../../modules/sshd.nix
    ../../modules/standard-software.nix
    ../../modules/uefi.nix
    ../../modules/usermount.nix
    ../../modules/users.nix
    ../../modules/wayland.nix
    ../../modules/xolotl.nix
    ../../modules/yubikey.nix
  ];

  options.hydra = {
  };

  config = let
    byidpath = name: "/dev/disk/by-id/" + name;
    localdrives = map byidpath ["nvme-SAMSUNG_MZVL22T0HBLB-00BH1_S643NX0Y415860" "nvme-SAMSUNG_MZVL22T0HBLB-00BH1_S643NX0Y720697"];
  in {
    boot = {
      # loader.systemd-boot.enable = true;
      loader.systemd-boot.enable = nixpkgs.lib.mkForce false;
      lanzaboote = {
        configurationLimit = 10;
        enable = true;
      };
      initrd = {
        availableKernelModules = ["nvme" "xhci_pci" "ahci" "usbhid" "sd_mod"];
      };
      extraModulePackages = [];
      kernelParams = [
        "fbcon=map:1"
        "i915.force_probe=!7d67"
        "xe.force_probe=7d67"
      ];
    };

    i18n = {
      defaultLocale = "de_DE.UTF-8";
      extraLocaleSettings = {
        LC_COLLATE = "de_DE.UTF-8";
        LC_CTYPE = "de_DE.UTF-8";
      };
    };

    cakeyboard.enable = true;
    canetworking.enable = true;
    casoftware.enable = true;
    casshd.enable = true;
    cauefi.enable = true;
    causermount.enable = true;
    cawayland = {
      enable = true;
      graphicsSettings = ''
        INTEL_CARD=""
        AST_CARD=""

        for card in /sys/class/drm/card[0-9]*; do
          [ -r "$card/device/vendor" ] || continue
          read -r vendor < "$card/device/vendor"
          case "$vendor" in
            0x8086) INTEL_CARD="/dev/dri/''${card##*/}" ;;
            0x1a03) AST_CARD="/dev/dri/''${card##*/}" ;;
          esac
        done
        # export WLR_DRM_DEVICES="$INTEL_CARD:$AST_CARD"
        export XKB_DEFAULT_LAYOUT="us"
        export XKB_DEFAULT_MODEL="pc105"
        unset XKB_DEFAULT_VARIANT
        unset XKB_DEFAULT_OPTIONS

        export WLR_DRM_DEVICES="$AST_CARD"
        export WLR_RENDERER=pixman
        export GSK_RENDERER=cairo
        export GTK_MEDIA=none
        export GTK_A11Y=none
        export XDG_CACHE_HOME="/tmp/greeter-cache"
      '';
    };

    systemd = {
      settings.Manager = {
        DefaultLimitMEMLOCK = "infinity";
      };

      services.greetd.environment = {
        # 1. Disable GTK4's GStreamer media backend so gtk_gst_media_file never runs
        GTK_MEDIA = "none";

        # 2. Give greeter a writable cache directory so Mesa/GLib don't fail on /var/empty/.cache
        XDG_CACHE_HOME = "/tmp/greeter-cache";

        # 3. Keep Cairo software rendering for ASPEED iKVM
        GSK_RENDERER = "cairo";
      };
    };

    cayubikey.enable = true;
    capostfix = {
      enable = true;
      connection = "smtp.protonmail.ch:587";
      mydomain = "catbertsen.de";
    };
    caserialconsole = {
      enable = true;
      consoleDevice = "ttyS1";
    };
    cadrives = {
      enable = true;
      boot = null;
      system = localdrives;
      ext4size = "600G";
      storage = [];
      swapsize = "72G";
      l2arcsize = "0";
      espsize = "1G";
      homesFor = ["christian" "marianne"];
    };
    services = {
      pcscd.enable = true;
      printing = {
        enable = true;
      };
      fwupd = {
        enable = true;
      };
      xserver.videoDrivers = ["nvidia" "xe"];
      systembus-notify.enable = true;
      # smartd = {
      #   enable = true;
      #   autodetect = false;
      #   devices = map (drive: {device = drive;}) localdrives;
      #   notifications.systembus-notify.enable = true;
      #   notifications.mail = {
      #     enable = true;
      #     sender = "hydra@catbertsen.de";
      #     recipient = "christian@wudika.de";
      #   };
      # };
      xolotl = {
        enable = true;
        contextSize = 524288;
      };
    };
    nix.buildMachines = [
      {
        hostName = "mini.local";
        sshUser = "christianalbertsen";
        systems = ["aarch64-darwin" "aarch64-linux"];
        supportedFeatures = ["apple-virt" "nixos-test"];
      }
    ];

    networking = {
      useNetworkd = true;
      firewall.enable = lib.mkForce false;
      hostId = "17c71f1f";
      hostName = "athen";
      useDHCP = nixpkgs.lib.mkDefault true;
    };

    hardware = {
      enableRedistributableFirmware = true;
      graphics = {
        enable = true;
        extraPackages = with pkgs; [
          libvdpau-va-gl
        ];
        extraPackages32 = with pkgs; [
          driversi686Linux.libvdpau-va-gl
        ];
      };
      intelgpu = {
        driver = "xe";
        loadInInitrd = true;
      };
      nvidia = {
        open = true;
        modesetting.enable = false;
        nvidiaPersistenced = true;
        package = config.boot.kernelPackages.nvidiaPackages.production;
      };
      printers = {
        ensurePrinters = [
          {
            name = "kyocera5021cdw";
            location = "Yorckstraße 38, Arbeitszimmer";
            deviceUri = "dnssd://Kyocera%20ECOSYS%20P5021cdw._ipp._tcp.local/?uuid=4509a320-0061-004d-0036-0025074fb3d9";
            model = "everywhere";
          }
        ];
        ensureDefaultPrinter = "kyocera5021cdw";
      };
    };
    environment = {
      sessionVariables = {
        GSK_RENDERER = "cairo";
      };

      systemPackages = with pkgs; [
        lm_sensors
        mokutil
        sbsigntool
        vulkan-validation-layers
      ];
      variables = {
        WLR_RENDERER = "vulkan";
      };
      etc = {
        "sysconfig/lm_sensors" = {
          text = ''
            # Generated by sensors-detect on Fri Feb 20 01:13:56 2026
            # This file is sourced by /etc/init.d/lm_sensors and defines the modules to
            # be loaded/unloaded.
            #
            # The format of this file is a shell script that simply defines variables:
            # HWMON_MODULES for hardware monitoring driver modules, and optionally
            # BUS_MODULES for any required bus driver module (for example for I2C or SPI).

            HWMON_MODULES="nct6775"
          '';
          user = "root";
          mode = "0644";
        };
        "sway/config.d/10-ikvm-hardware.conf".text = ''
          # Enable only the ASMB12-iKVM output
          output DP-4 enable mode 1920x1200@60Hz

          # Disable all Intel iGPU connectors
          output DP-1 disable
          output DP-2 disable
          output DP-3 disable
          output HDMI-A-1 disable
          output HDMI-A-2 disable

          # # Lock the ASMB12-iKVM output to its maximum resolution
          # output * mode 1920x1200@60Hz

          # Block all physical keyboards and mice by default
          input * events disabled

          # Enable the ASMB12-iKVM Virtual Mouse Gadget
          input "1131:65296:American_Megatrends_Inc._Virtual_Mouse_Gadget" events enabled

          # Enable the ASMB12-iKVM Virtual Keyboard Gadget (keep events enabled separate!)
          input "1131:65297:American_Megatrends_Inc._Virtual_Keyboard_Gadget" events enabled
          input "1131:65297:American_Megatrends_Inc._Virtual_Keyboard_Gadget" {
              xkb_layout "us"
              xkb_variant ""
              xkb_options ""
          }
        '';
      };
    };
    security.pam.loginLimits = [
      {
        domain = "*";
        item = "memlock";
        type = "soft";
        value = "unlimited";
      }
      {
        domain = "*";
        item = "memlock";
        type = "hard";
        value = "unlimited";
      }
    ];

    system.stateVersion = "23.11";
  };
}
