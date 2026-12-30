{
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
    lanzaboote.nixosModules.lanzaboote
    disko.nixosModules.disko
    (modulesPath + "/installer/scan/not-detected.nix")
    (modulesPath + "/profiles/base.nix")
    sops-nix.nixosModules.sops
    ./sops.nix
    ./wireguard.nix
    ./keycloak.nix
    ./paperless.nix
    ./zettelrobbe.nix
    ./ntfy.nix
    ./digitalpaper.nix
    ../shared-config-combined.nix
    ../../modules
  ];

  options.hydra = {
  };

  config = let
    byidpath = name: "/dev/disk/by-id/" + name;
    localdrives = map byidpath ["nvme-Samsung_SSD_970_EVO_Plus_2TB_S4J4NX0R847857X" "ata-SanDisk_SSD_PLUS_2000GB_213705800853"];
  in {
    # Samba client configuration (smbclient over Kerberos) for the AD member.
    casmbclient.enable = true;

    boot = {
      lanzaboote = {
        configurationLimit = 10;
        pkiBundle = "/etc/secureboot";
      };
      initrd = {
        availableKernelModules = ["nvme" "xhci_pci" "ahci" "usbhid" "sd_mod" "amdgpu"];
        kernelModules = ["amdgpu"];
      };
      kernel.sysctl = {
        "net.ipv4.ip_forward" = true;
        "net.ipv4.conf.all.rp_filter" = 2;
        "net.ipv4.conf.default.rp_filter" = 2;
        "net.ipv6.ip_nonlocal_bind" = true;
      };
      kernelModules = ["kvm-amd"];
      extraModulePackages = [];
    };

    i18n = {
      defaultLocale = "de_DE.UTF-8";
      extraLocaleSettings = {
        LC_COLLATE = "de_DE.UTF-8";
        LC_CTYPE = "de_DE.UTF-8";
      };
    };

    # Neo for the local X11/XWayland and VT console.
    services.xserver.xkb = {
      layout = "de,de,us";
      model = "pc105";
      variant = "neo,,";
      options = ",,";
    };
    console.useXkbConfig = true;

    canetworking.enable = true;
    casoftware.enable = true;
    casshd.enable = true;
    cauefi.enable = true;
    causermount.enable = true;
    cawayland.enable = true;
    cayubikey.enable = true;
    gigabyte_heating.enable = true;
    caacme = {
      enable = true;
      credentialsfile = config.sops.templates."route53Credentials".path;
    };
    cagitea = {
      enable = true;
      domain = "gitea.catbertsen.de";
    };
    hydraKeycloak.enable = true;
    hydraPaperless.enable = true;
    hydraZettelrobbe.enable = true;
    hydraNtfy.enable = true;
    hydraDigitalPaper.enable = true;
    canginx.enable = true;
    capixiecore.enable = true;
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
    casaned.enable = true;
    caserialconsole.enable = true;
    cabackupclient = {
      enable = true;
      serverAddress = "alexandria.windows.catbertsen.de";
      serverHostkey = ../alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "alexandria-backup";
      dataSets = ["rpool/home" "rpool/services"];
    };
    causers.enable = true;
    caxandikos = {
      enable = true;
      domain = "calendar.catbertsen.de";
      passwordfile = config.sops.templates."xandikosBasicAuth".path;
    };

    # Service data lives on rpool/services and is mounted at the usual
    # application paths (see paperless.nix). Keep the datasets in disko so a
    # reinstall recreates them.
    disko.devices.zpool.rpool.datasets = {
      services = {
        type = "zfs_fs";
        options.mountpoint = "none";
      };
      "services/paperless" = {
        type = "zfs_fs";
        options.mountpoint = "none";
      };
      "services/paperless/dataDir" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
      # The SMB drop folder for Paperless; separate so the share can be tuned
      # without inheriting the whole dataDir dataset.
      "services/paperless/consume" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
      "services/paperless/database" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
      "services/zettelrobbe" = {
        type = "zfs_fs";
        options.mountpoint = "none";
      };
      "services/zettelrobbe/dataDir" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
      "services/digitalpaper" = {
        type = "zfs_fs";
        options.mountpoint = "none";
      };
      "services/digitalpaper/dataDir" = {
        type = "zfs_fs";
        options.mountpoint = "legacy";
      };
    };
    cadrives = {
      enable = true;
      boot = null;
      system = localdrives;
      storage = [];
      swapsize = "72G";
      l2arcsize = "0";
      espsize = "1G";
      homesFor = ["christian" "marianne"];
    };
    services = {
      # Member-server Samba exports hydra's Paperless drop folder at
      # \\hydra.windows.catbertsen.de\paperless. The AD DC stays in archon's
      # container; this host is only a file server.
      samba = {
        # Member-server Samba needs ADS support for `net ads join`; the stock
        # package builds with `--without-ads`.
        package = lib.mkForce (
          (pkgs.samba4.override {
            enableLDAP = true;
          }).overrideAttrs (old: {
            pythonPath =
              old.pythonPath
              ++ [
                pkgs.python3Packages.cryptography
                pkgs.python3Packages.cffi
              ];
          })
        );
        openFirewall = true;
        enable = true;
        nmbd.enable = false;
        winbindd.enable = true;
        settings = {
          global = {
            "netbios name" = "hydra";
            "realm" = "WINDOWS.CATBERTSEN.DE";
            "server role" = "member server";
            "workgroup" = "CATA";
            "security" = "ads";
            "kerberos method" = "secrets and keytab";
            # AD users are resolved by SSSD; reuse that mapping in Samba.
            "idmap config * : backend" = "tdb";
            "idmap config CATA : backend" = "sss";
            "winbind nss info" = "rfc2307";
            "fruit:aapl" = "yes";
            # Keep the Kerberos client behaviour from casmbclient.
            "client use kerberos" = "desired";
            "client min protocol" = "SMB3";
            "client max protocol" = "SMB3";
            "client signing" = "auto";
          };
          # Files written over SMB must be readable by the Paperless service,
          # which runs as paperless:paperless. Force that owner and group, and
          # keep the tree group-readable/writable for Paperless.
          paperless = {
            path = "/var/lib/paperless/consume";
            "read only" = "no";
            "comment" = "Paperless drop folder";
            "force user" = "paperless";
            "force group" = "paperless";
            "create mask" = "0664";
            "directory mask" = "0775";
            "map acl inherit" = "yes";
            "inherit acls" = "yes";
            "vfs objects" = "fruit acl_xattr";
            "acl_xattr:default acl style" = "posix";
            "fruit:resource" = "xattr";
          };
        };
      };
      r53-ddns = {
        ttl = 3600;
        zoneID = "Z04260616D6EKM0EH83P";
        hostname = "hydra";
        environmentFile = config.sops.templates."route53Credentials".path;
        enable = true;
        domain = "catbertsen.de";
      };
      pcscd.enable = true;
      fwupd = {
        enable = true;
      };
      xserver.videoDrivers = ["amdgpu"];
      systembus-notify.enable = true;
      smartd = {
        enable = true;
        autodetect = false;
        devices = map (drive: {device = drive;}) localdrives;
        notifications.systembus-notify.enable = true;
        notifications.mail = {
          enable = true;
          sender = "hydra@catbertsen.de";
          recipient = "christian@wudika.de";
        };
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
      hostId = "b800626c";
      hostName = "hydra";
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
          # Hydra is on the archon network; archon is primary, consul backup.
          kdc = ["192.168.10.252" "192.168.178.252"];
          admin_server = "192.168.10.252";
        };
        domain_realm = {
          # Keycloak's HTTP service principal lives in the AD realm, while the
          # public web name is a CNAME below catbertsen.de.
          ".catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
          "catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
          "keycloak.catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
        };
      };
    };
    services.sssd = {
      enable = true;
      # Kerberos tickets live in SSSD's KCM, not a local FILE ccache.
      kcm = true;
      settings = {
        sssd = {
          # `ifp` is the SSSD InfoPipe service used by Samba's `idmap … sss`
          # backend, matching the member servers on ulpia and alexandria.
          services = "nss, pam, ifp";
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


    # Samba rotates the AD machine account password automatically. The host
    # keytab (/etc/krb5.keytab) holds keys derived from that password, so once
    # it rotates sshd's GSSAPI logins break until the keytab is regenerated.
    # Refresh it atomically from the AD computer object and reload sshd.
    systemd.services.samba-keytab-refresh = {
      description = "Refresh /etc/krb5.keytab after the AD machine password rotated";
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
      };
      script = ''
        set -eu
        KT=/etc/krb5.keytab
        TMP="$KT.new"
        rm -f "$TMP"
        KRB5_KTNAME="FILE:$TMP" ${config.services.samba.package}/bin/net ads keytab create \
          -U "Administrator%$(cat ${config.sops.secrets."windows/administrator".path})" >/dev/null
        ${pkgs.coreutils}/bin/chmod 0600 "$TMP"
        ${pkgs.coreutils}/bin/mv -f "$TMP" "$KT"
        ${pkgs.systemd}/bin/systemctl restart sshd
      '';
    };
    systemd.timers.samba-keytab-refresh = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
      };
    };

    hardware = {
      cpu.amd.updateMicrocode = nixpkgs.lib.mkDefault config.hardware.enableRedistributableFirmware;
      graphics = {
        enable = true;
        extraPackages = with pkgs; [
          libvdpau-va-gl
        ];
        extraPackages32 = with pkgs; [
          driversi686Linux.libvdpau-va-gl
        ];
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
      variables = {
        WLR_RENDERER = "vulkan";
      };
      etc."sysconfig/lm_sensors" = {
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
    };

    system.stateVersion = "23.11";
  };
}
