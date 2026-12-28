({
  config,
  disko,
  lanzaboote,
  lib,
  modulesPath,
  pkgs,
  sops-nix,
  ...
}: {
  imports = [
    disko.nixosModules.disko
    ./archon-container.nix
    ./smb-fileserver.nix
    lanzaboote.nixosModules.lanzaboote
    ../../modules
    (modulesPath + "/installer/scan/not-detected.nix")
    (modulesPath + "/profiles/base.nix")
    ../shared-config.nix
    ./sops.nix
    ./homr.nix
    sops-nix.nixosModules.sops
  ];

  config = let
    byidpath = name: "/dev/disk/by-id/" + name;
    bootdrive = byidpath "usb-Swissbit_USB_Flash_Drive_601924969200009D-0:0";
    systemdrives = map byidpath [
      "nvme-WD_BLACK_SN850X_2000GB_24196D800798"
      "nvme-WD_BLACK_SN850X_2000GB_24196D800851"
    ];
    storagedrives = map byidpath [
      "ata-ST14000NM001G-2KJ103_ZL2AV9NN"
      "ata-ST14000NM001G-2KJ103_ZL2BAQXD"
      "ata-ST14000NM001G-2KJ103_ZL2DA7SJ"
    ];
    # lm_sensors builds sensord only when explicitly requested; package the
    # override so the daemon and the CLI come from the same build.
    lmSensors = pkgs.lm_sensors.override {
      sensord = true;
    };
  in {
    boot = {
      lanzaboote = {
        settings = {
          secure-boot-enroll = "force";
        };
      };
      supportedFilesystems = ["zfs"];
      loader = {
        efi = {
          canTouchEfiVariables = true;
          efiSysMountPoint = "/boot";
        };
      };
      initrd = {
        availableKernelModules = ["nvme" "xhci_pci" "ahci" "usbhid" "sd_mod" "mgag200" "igb" "i2c_i801" "ahci" "mei_me" "ie31200_edac" "intel_pch_thermal" "nvidia"];
        supportedFilesystems = ["zfs"];
        systemd = {
          emergencyAccess = true;
        };
      };
      # coretemp for the CPU, jc42 for the SMBus memory sensors; i2c_i801 is
      # the SMBus bus driver sensors-detect recommends.
      kernelModules = ["kvm-intel" "coretemp" "jc42" "i2c_i801"];

      kernelParams = [
        "console=ttyS0,115200"
      ];
      swraid = {
        enable = true;
        mdadmConf = ''
          MAILADDR christian@wudika.de
        '';
      };
    };
    disko.devices.zpool.rpool.datasets = {
      "services/musicxml" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
    };
    caarm = {
      enable = true;
      name = "Alexandria";
    };
    alexandriaHomr.enable = true;
    cabackupclient = {
      enable = true;
      # ulpia.local (mDNS) is not reliable; use the AD DNS name, which is
      # pinned in modules/networking.nix.
      serverAddress = "ulpia.windows.catbertsen.de";
      serverHostkey = ../ulpia/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "ulpia-backup";
      dataSets = [
        "tank/media"
        "rpool/home"
        # The received athen home is synced further to ulpia.
        "tank/backup/athen/rpool/home"
        # The received odysseus home is synced further to ulpia.
        "tank/backup/odysseus/rpool/home"
        # The received hydra home is synced further to ulpia.
        "tank/backup/hydra/rpool/home"
        # The received hydra service data (Paperless) is forwarded to ulpia.
        "tank/backup/hydra/rpool/services"
      ];
    };
    cabackupserver = {
      enable = true;
      username = "alexandria-backup";
      datasets = [
        "tank/backup/athen/rpool"
        "tank/backup/odysseus/rpool"
        "tank/backup/hydra/rpool"
        "tank/backup/ulpia/rpool"
        "tank/backup/ulpia/tank"
        # Receiving side for ulpia forwarding ulysses backups.
        "tank/backup/ulpia/tank/backup/ulysses/rpool"
      ];
    };
    cadrives = {
      enable = true;
      boot = bootdrive;
      system = systemdrives;
      storage = storagedrives;
      swapsize = "172G";
      l2arcsize = "1024G";
      espsize = "1G";
      homesFor = ["christian" "marianne"];
    };
    capostfix = {
      enable = true;
      connection = "smtp.protonmail.ch:587";
      mydomain = "wudika.de";
    };
    caprinters = {
      enable = true;
      printers.kyocera.enable = true;
      defaultPrinter = "kyocera5021cdw";
    };

    programs.sway = {
      enable = true;
      extraOptions = ["--unsupported-gpu"];
      extraSessionCommands = ''
        MATROX_CARD=""

        for card in /sys/class/drm/card[0-9]*; do
          [ -r "$card/device/vendor" ] || continue
          read -r vendor < "$card/device/vendor"
          case "$vendor" in
            0x102b) MATROX_CARD="/dev/dri/''${card##*/}" ;;
          esac
        done
        export WLR_DRM_DEVICES="$MATROX_CARD"
        export WLR_RENDERER="pixman"
        export GSK_RENDERER="cairo"
      '';
    };

    # The remote iKVM viewer can only handle a plain US keyboard, so the VT
    # console and X11 stay US. greetd/Christian's Sway keep Neo, with the BMC
    # virtual keyboard switched to US via the sway drop-in below.
    services.xserver.xkb = lib.mkForce {
      layout = "us";
      model = "pc105";
      variant = "";
      options = "";
    };
    cawayland = {
      enable = true;
      graphicsSettings = ''
        MATROX_CARD=""

        for card in /sys/class/drm/card[0-9]*; do
          [ -r "$card/device/vendor" ] || continue
          read -r vendor < "$card/device/vendor"
          case "$vendor" in
            0x102b) MATROX_CARD="/dev/dri/''${card##*/}" ;;
          esac
        done
        export WLR_DRM_DEVICES="$MATROX_CARD"
        export WLR_RENDERER=pixman
        export GSK_RENDERER=cairo
      '';
    };

    environment.etc."sway/config.d/99-bmc-keyboard.conf".text = ''
      input "1131:65296:American_Megatrends_Inc._Virtual_Keyboard_and_Mouse" {
        xkb_layout "us"
        xkb_variant "basic"
      }
    '';

    causers = {
      desktop = true;
      ui = true;
    };

    systemd.network = {
      enable = true;
      links = {
        "20-persistent-net-name-eth0" = {
          matchConfig.PermanentMACAddress = "00:1e:67:54:25:6c";
          linkConfig.Name = "eth0";
        };
        "20-persistent-net-name-eth1" = {
          matchConfig.PermanentMACAddress = "00:1e:67:54:25:6d";
          linkConfig.Name = "eth1";
        };
        "25-br0" = {
          matchConfig.OriginalName = "br0";
          linkConfig.MACAddressPolicy = "none";
        };
      };
      netdevs = {
        "10-br0" = {
          bridgeConfig = {
            STP = false;
            MulticastSnooping = false;
          };
          netdevConfig = {
            Kind = "bridge";
            Name = "br0";
            MACAddress = "none";
          };
        };
      };
      networks = {
        "30-eth0" = {
          matchConfig.Name = "eth0";
          networkConfig.Bridge = "br0";
          linkConfig.RequiredForOnline = "enslaved";
        };
        "30-eth1" = {
          matchConfig.Name = "eth1";
          networkConfig.DHCP = "yes";
          linkConfig.RequiredForOnline = "no";
        };
        "40-br0" = {
          matchConfig.Name = "br0";
          bridgeConfig = {
            MulticastRouter = "permanent";
          };
          networkConfig = {
            Address = ["192.168.10.251/24"];
            DNS = ["192.168.10.252" "192.168.10.1"];
            Domains = ["~windows.catbertsen.de"];
            # The AD DC's internal DNS is plain UDP/TCP and unsigned.
            DNSOverTLS = "no";
            DNSSEC = "no";
            IPv6AcceptRA = true;
            MulticastDNS = "resolve";
          };
          routes = [
            {
              Destination = "0.0.0.0/0";
              Gateway = "192.168.10.1";
            }
          ];
          linkConfig.RequiredForOnline = "routable";
        };
      };
    };

    networking = {
      hostId = "d22d38ba";
      hostName = "alexandria";
      useDHCP = lib.mkDefault true;
      useNetworkd = true;
    };

    services = {
      ollama = {
        package = pkgs.ollama-cuda;
        enable = true;
        host = "[::]";
        openFirewall = true;

        # The classifier reads a whole letter; 32k is enough for a long
        # Mietvertrag and still fits a 12B model in VRAM. This is the default
        # for every model the server loads, so requests without num_ctx get it.
        environmentVariables.OLLAMA_CONTEXT_LENGTH = "32768";

        loadModels = [
          "qwen2.5-coder:7b"
          "qwen2.5-coder:32b"
          "mistral-nemo:12b"
        ];
      };
      systembus-notify.enable = true;
      smartd = {
        enable = true;
        autodetect = false;
        devices = map (drive: {device = drive;}) (systemdrives ++ storagedrives);
        notifications.systembus-notify.enable = true;
        notifications.mail = {
          enable = true;
          sender = "alexandria@catbertsen.de";
          recipient = "christian@wudika.de";
        };
      };
      fwupd = {
        extraRemotes = ["lvfs-testing"];
        uefiCapsuleSettings.DisableCapsuleUpdateOnDisk = true;
      };
      xserver.videoDrivers = ["nvidia"];
      zfs.autoSnapshot = {
        enable = true;
        flags = "-k -p -u";
      };
    };
    cadlna = {
      enable = true;
      name = "Alexandria";
      nvidiaAccelerationPath = "/dev/dri/by-path/pci-0000:01:00.0-render";
    };
    users.groups.media.members = ["christian" "marianne" "jellyfin"];
    # AD group Medien is RFC2307 gid 3000; keep the local group at the same
    # gid so jellyfin's local OS access lines up with the AD group.
    users.groups.Medien = {
      gid = 3000;
      members = ["christian" "marianne" "jellyfin" "arm"];
    };
    systemd.services.rasdaemon.path = with pkgs; [
      ipmitool
    ];
    hardware = {
      cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
      rasdaemon = {
        enable = true;
        mainboard = ''
          vendor = Intel Corporation
          model = S1200SP
        '';
        config = ''
          PAGE_CE_REFRESH_CYCLE="24H"
          PAGE_CE_THRESHOLD="50"
          PAGE_CE_ACTION="soft"
        '';
        extraModules = ["ie31200_edac"];
      };
      nvidia.open = true;
    };

    programs.nix-ld = {
      enable = true;
      libraries = with pkgs; [
        # gccNGPackages_15.libstdcxx
        glib
        glibc
        libGL
        ncurses5
        openipmi
        openssl
        stdenv.cc.cc.lib
        libX11
        zlib
        config.hardware.nvidia.package
      ];
    };
    environment.systemPackages = with pkgs; [
      efitools
      fdupes
      git-crypt
      ipmitool
      lmSensors
      makemkv
      neovim
      rasdaemon
      ripgrep
      sbctl
      sbsigntool
      tpm2-tss
      xterm # for resize command
    ];

    # Match sensors-detect on the Intel S1200SP board: coretemp for the CPU,
    # jc42 for the SMBus memory sensors, i2c_i801 for the SMBus bus.
    # The IPMI BMC KCS chip has no lm_sensors driver; use ipmitool for BMC data.
    environment.etc."sysconfig/lm_sensors".text = ''
      HWMON_MODULES="coretemp jc42"
      BUS_MODULES="i2c_i801"
    '';

    systemd.services.sensord = {
      description = "lm_sensors sensor logging daemon";
      wantedBy = ["multi-user.target"];
      after = ["systemd-modules-load.service"];
      serviceConfig = {
        ExecStart = "${lmSensors}/bin/sensord -i 60 -l 30 -f daemon";
        Type = "forking";
        PIDFile = "/run/sensord.pid";
        Restart = "always";
        RestartSec = "10s";
      };
    };

    # Read-only views of ulpia's tank/media backup, received into
    # tank/backup/ulpia on alexandria (ulpia sends tank/media with syncoid).
    # This mirrors the alexandria-media-view on ulpia: the datasets stay
    # read-write for syncoid; only the mount points are read-only.
    systemd.tmpfiles.rules = [
      "d /media/ulpia 0755 root root -"
    ];
    systemd.services.ulpia-media-view = let
      mediaView = pkgs.writeShellApplication {
        name = "ulpia-media-view";
        runtimeInputs = [pkgs.zfs pkgs.util-linux pkgs.gawk];
        text = ''
          set -eu
          media=tank/backup/ulpia/tank/media
          root=/media/ulpia
          zfs list -H -o name -r "$media" | while IFS= read -r ds; do
            [ "$ds" = "$media" ] && continue
            child="''${ds#"$media/"}"
            target="$root/$child"
            if findmnt -M "$target" >/dev/null 2>&1; then
              continue
            fi
            mkdir -p "$target"
            zfs set mountpoint=legacy "$ds"
            mount -t zfs -o ro,noatime "$ds" "$target"
          done
        '';
      };
    in {
      description = "Mount read-only views of ulpia's tank/media backup";
      wantedBy = ["multi-user.target"];
      after = ["zfs-import.target" "zfs-mount.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${mediaView}/bin/ulpia-media-view";
      };
    };

    system.stateVersion = "23.11";
  };
})
