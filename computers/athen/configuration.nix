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
    ../../modules
  ];

  options.hydra = {
  };

  config = let
    byidpath = name: "/dev/disk/by-id/" + name;
    localdrives = map byidpath ["nvme-SAMSUNG_MZVL22T0HBLB-00BH1_S643NX0Y415860" "nvme-SAMSUNG_MZVL22T0HBLB-00BH1_S643NX0Y720697"];
  in {
    # Samba client configuration (smbclient over Kerberos) for the AD member.
    casmbclient.enable = true;

    # nixpkgs.config.cudaSupport = true;

    boot = {
      lanzaboote = {
        configurationLimit = 10;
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

    canetworking.enable = true;
    casoftware.enable = true;
    casshd.enable = true;
    cauefi.enable = true;
    causermount.enable = true;
    cawayland = {
      enable = true;
      keyboardSettings = ''
        export XKB_DEFAULT_LAYOUT="us"
        export XKB_DEFAULT_MODEL="pc105"
        unset XKB_DEFAULT_VARIANT
        unset XKB_DEFAULT_OPTIONS
      '';
      graphicsSettings = ''
        INTEL_CARD=""
        AST_CARD=""

        for card in /sys/class/drm/card[0-9]*; do
          [ -r "$card/device/vendor" ] || continue
          read -r vendor < "$card/device/vendor"
          case "$vendor" in
            # 0x8086) INTEL_CARD="/dev/dri/''${card##*/}" ;;
            0x1a03) AST_CARD="/dev/dri/''${card##*/}" ;;
          esac
        done
        # export WLR_DRM_DEVICES="$INTEL_CARD:$AST_CARD"
        export WLR_DRM_DEVICES="$AST_CARD"
        export WLR_RENDERER=pixman
        export GSK_RENDERER=cairo
        export XDG_CACHE_HOME="/tmp/greeter-cache"
      '';
    };

    systemd = {
      settings.Manager = {
        DefaultLimitMEMLOCK = "infinity";
      };

      services.greetd.environment = {
        # Give greeter a writable cache directory so Mesa/GLib don't fail on /var/empty/.cache
        XDG_CACHE_HOME = "/tmp/greeter-cache";

        # Keep Cairo software rendering for ASPEED iKVM
        GSK_RENDERER = "cairo";
      };
    };

    cayubikey.enable = true;
    capostfix = {
      enable = true;
      connection = "smtp.protonmail.ch:587";
      mydomain = "catbertsen.de";
    };
    caprinters = {
      enable = true;
      printers.kyocera.enable = true;
      defaultPrinter = "kyocera5021cdw";
    };
    caserialconsole = {
      enable = true;
      consoleDevice = "ttyS1";
    };
    causers.enable = true;
    cabackupclient = {
      enable = true;
      serverAddress = "alexandria.windows.catbertsen.de";
      serverHostkey = ../alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "alexandria-backup";
      dataSets = ["rpool/home"];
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
        vision.enable = true;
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
      domain = "windows.catbertsen.de";
      useDHCP = nixpkgs.lib.mkDefault true;
    };

    security.krb5 = {
      enable = true;
      package = pkgs.krb5;
      settings = {
        libdefaults = {
          default_realm = "WINDOWS.CATBERTSEN.DE";
          dns_lookup_realm = "false";
          dns_lookup_kdc = "true";
        };
        realms."WINDOWS.CATBERTSEN.DE" = {
          # Athen is on the archon network; archon is primary, consul backup.
          kdc = ["192.168.10.252" "192.168.178.252"];
          admin_server = "192.168.10.252";
        };
      };
    };
    services.sssd = {
      enable = true;
      # Kerberos tickets live in SSSD's KCM, not a local FILE ccache.
      kcm = true;
      settings = {
        sssd = {
          services = "nss, pam";
          domains = "windows.catbertsen.de";
        };
        "domain/windows.catbertsen.de" = {
          id_provider = "ad";
          auth_provider = "ad";
          access_provider = "ad";
          ad_domain = "windows.catbertsen.de";
          ad_server = "archon.windows.catbertsen.de";
          ad_backup_server = "consul.windows.catbertsen.de";
          krb5_realm = "WINDOWS.CATBERTSEN.DE";
          cache_only = "false";
          # Honor RFC2307 POSIX attributes stored in AD.
          ldap_id_mapping = "false";
          use_fully_qualified_names = "false";
          fallback_homedir = "/home/%u@%d";
          default_shell = "/run/current-system/sw/bin/bash";
        };
      };
    };
    # Resolve unqualified names through SSSD first so a plain `christian`
    # login becomes the AD identity even though a local passwd entry exists.
    system.nssDatabases = {
      passwd = lib.mkOrder 500 ["sss"];
      group = lib.mkOrder 500 ["sss"];
    };
    # No password auth over SSH: use an existing Kerberos ticket (SSO). The
    # stock OpenSSH is built without GSSAPI, so use the Kerberos build.
    programs.ssh.package = pkgs.opensshWithKerberos;
    services.openssh.settings = {
      PasswordAuthentication = lib.mkForce false;
      KbdInteractiveAuthentication = lib.mkForce false;
      GSSAPIAuthentication = true;
      GSSAPICleanupCredentials = true;
    };
    security.pam.services.sshd.makeHomeDir = true;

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
    };
    environment = {
      systemPackages = with pkgs; [
        adcli
        krb5
        realmd
        lm_sensors
        mokutil
        sbsigntool
        vulkan-validation-layers
      ];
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
