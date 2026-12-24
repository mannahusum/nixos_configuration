({
  config,
  disko,
  lanzaboote,
  lib,
  modulesPath,
  nixpkgs,
  pkgs,
  sops-nix,
  ...
}: {
  imports = [
    disko.nixosModules.disko
    ./consul-container.nix
    lanzaboote.nixosModules.lanzaboote
    ../../modules
    (modulesPath + "/installer/scan/not-detected.nix")
    (modulesPath + "/profiles/base.nix")
    ../shared-config.nix
    ./smb-fileserver.nix
    ./sops.nix
    sops-nix.nixosModules.sops
  ];

  config = let
    byidpath = name: "/dev/disk/by-id/" + name;
    bootdrive = byidpath "usb-Swissbit_USB_Flash_Drive_601924969200008C-0:0";
    systemdrives = map byidpath [
      "nvme-Lexar_SSD_NM620_2TB_QBS830R004175P1125"
      "nvme-Lexar_SSD_NM620_2TB_QBS830R000758P1125"
    ];
    storagedrives = map byidpath [
      "ata-ST14000NM001G-2KJ103_ZL28WN0G"
      "ata-ST14000NM001G-2KJ103_ZL2E4EBQ"
      "ata-ST14000NM001G-2KJ103_ZL2E4HML"
      "ata-ST14000NM001G-2KJ103_ZL2EFR06"
    ];
    # lm_sensors builds sensord only when explicitly requested; package the
    # override so the daemon and the CLI come from the same build.
    lmSensors = pkgs.lm_sensors.override {
      sensord = true;
    };
    # Same display quirks as alexandria: pin the Matrox card and use the
    # software renderers, both for Christian's Sway and the greetd seat.
    graphicsSetup = ''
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
  in {
    boot = {
      lanzaboote = {};
      supportedFilesystems = ["zfs"];
      loader.efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot";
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
    caarm = {
      enable = true;
      name = "Ulpia";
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
      mydomain = "catbertsen.de";
    };
    caprinters = {
      enable = true;
      printers.canon.enable = true;
      defaultPrinter = "Canon_MF660C_Series_UFR_II";
    };
    cabackupclient = {
      enable = true;
      # alexandria.local (mDNS) does not resolve reliably here; use the AD DNS
      # name, which is pinned in extraHosts below.
      serverAddress = "alexandria.windows.catbertsen.de";
      serverHostkey = ../alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "alexandria-backup";
      dataSets = [
        "tank/media"
        "rpool/home"
        # The received ulysses home is forwarded to alexandria.
        "tank/backup/ulysses/rpool/home"
      ];
    };
    # The hydra backups arrive here through alexandria; apply the same
    # production retention template as the source so PostgreSQL and home
    # snapshots do not accumulate without pruning.
    services.sanoid.datasets."tank/backup/alexandria/tank/backup/hydra/rpool" = {
      use_template = ["production"];
      recursive = true;
    };
    cabackupserver = {
      enable = true;
      username = "ulpia-backup";
      datasets = [
        "tank/backup/alexandria/rpool"
        "tank/backup/alexandria/tank"
        "tank/backup/alexandria/tank/backup/athen/rpool"
        "tank/backup/alexandria/tank/backup/odysseus/rpool"
        # Receiving side for hydra backups forwarded by alexandria.
        "tank/backup/alexandria/tank/backup/hydra/rpool"
        # Hydra service data, including Paperless's database and dataDir.
        "tank/backup/alexandria/tank/backup/hydra/rpool/services"
        # Receiving side for ulysses backups (ulpia-backup@ulpia:tank/backup/ulysses).
        "tank/backup/ulysses/rpool"
      ];
    };
    # The BMC console is accessed remotely, so keep the VT console on US while
    # greetd/Christian's Sway stays Neo (the virtual keyboard is US via the
    # sway drop-in below).
    console.keyMap = lib.mkForce "us";

    programs.sway = {
      enable = true;
      extraOptions = ["--unsupported-gpu"];
      extraSessionCommands = graphicsSetup;
    };

    cawayland = {
      enable = true;
      graphicsSettings = graphicsSetup;
    };
    causers = {
      desktop = true;
      ui = true;
    };

    environment.etc."sway/config.d/99-bmc-keyboard.conf".text = ''
      input "1131:65296:American_Megatrends_Inc._Virtual_Keyboard_and_Mouse" {
        xkb_layout "us"
        xkb_variant "basic"
      }
    '';

    systemd.network = {
      enable = true;
      links = {
        "20-persistent-net-name-eth0" = {
          matchConfig.PermanentMACAddress = "00:1e:67:54:16:8a";
          linkConfig.Name = "eth0";
        };
        "20-persistent-net-name-eth1" = {
          matchConfig.PermanentMACAddress = "00:1e:67:54:16:8b";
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
            DHCP = "ipv4";
            IPv6AcceptRA = true;
          };
          linkConfig.RequiredForOnline = "routable";
        };
      };
    };

    networking = {
      hostId = "d22d38ba";
      hostName = "ulpia";
      useDHCP = lib.mkDefault true;
      useNetworkd = true;
    };

    services = {
      systembus-notify.enable = true;
      smartd = {
        enable = true;
        autodetect = false;
        devices = map (drive: {device = drive;}) (systemdrives ++ storagedrives);
        notifications.systembus-notify.enable = true;
        notifications.mail = {
          enable = true;
          sender = "ulpia@catbertsen.de";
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
      name = "Ulpia";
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
        ncurses5
        gccNGPackages_15.libstdcxx
        openipmi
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

    # Read-only views of alexandria's tank/media backup, which is received
    # into tank/backup/alexandria on ulpia. The datasets stay read-write for
    # syncoid; only these mount points are read-only. A oneshot unit discovers
    # the children that currently exist, so it also picks up ultrastar/video
    # once the seed receive has created them.
    systemd.tmpfiles.rules = [
      "d /media/alexandria 0755 root root -"
    ];
    systemd.services.alexandria-media-view = let
      mediaView = pkgs.writeShellApplication {
        name = "alexandria-media-view";
        runtimeInputs = [pkgs.zfs pkgs.util-linux pkgs.gawk];
        text = ''
          set -eu
          media=tank/backup/alexandria/tank/media
          root=/media/alexandria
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
      description = "Mount read-only views of alexandria's tank/media backup";
      wantedBy = ["multi-user.target"];
      after = ["zfs-import.target" "zfs-mount.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${mediaView}/bin/alexandria-media-view";
      };
    };

    system.stateVersion = "23.11";
  };
})
