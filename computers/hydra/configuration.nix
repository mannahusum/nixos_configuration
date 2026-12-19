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
      kernelModules = ["ip6-gre" "kvm-amd"];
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
      dataSets = ["rpool/home"];
    };
    causers.enable = true;
    caxandikos = {
      enable = true;
      domain = "calendar.catbertsen.de";
      passwordfile = config.sops.templates."xandikosBasicAuth".path;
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

    systemd.network = {
      # 2. Define the GRE Tunnel Device
      netdevs."05-noez0" = {
        netdevConfig = {
          Name = "noez0";
          Kind = "ip6gre";
          MTUBytes = 1400;
        };
        tunnelConfig = {
          Local = "2a02:8071:3183:f120:da5e:d3ff:fe04:9d91"; # Your host's native public IP
          Remote = "2a00:12d8:7003::3"; # noez GRE server IP (e.g., 185.x.x.x)
          # 1. Match the exact TTL from the noez Debian guide
          TTL = 255;

          # 2. Force systemd to stop appending IPv6 Extension Headers (DSTOPT)
          # This mimics the behavior of a raw 'ip tunnel add' command on Debian
          EncapsulationLimit = "none";
        };
      };

      # 3. Configure the GRE Interface & Policy Routing
      networks = {
        "10-enp2s0" = {
          matchConfig.Name = "enp2s0";

          # This forces systemd-networkd to instantiate the virtual link
          # on top of enp2s0 as soon as the physical link is ready
          # tunnel = [ "noez0" ];

          # Explicitly turn DHCP back on for your main server's IP address allocation
          networkConfig = {
            DHCP = "yes";
            IPv6AcceptRA = true; # Force the kernel to accept the ISP's IPv6 gateway
            MulticastDNS = "resolve"; # Match the shared canetworking mDNS setting
          };

          address = [
            "2a02:8071:3183:f120:da5e:d3ff:fe04:9d91/64"
          ];

          # # Optional but highly recommended: Ensure your default route stays on your
          # # physical card and isn't overriden by any rogue DHCP rules from the tunnel
          # dhcpV4Config = {
          #   RouteMetric = 10;
          # };
          # dhcpV6Config = {
          #   RouteMetric = 10;
          # };
        };
        "40-noez0" = {
          matchConfig.Name = "noez0";

          # Assign BOTH IPs to the interface
          address = [
            "172.16.30.2/30" # e.g., 10.0.0.2/30 (The communication IP)
            "5.230.122.171/32" # Your usable public FlexIP
          ];

          # Policy Rule: If a packet originates from your public FlexIP,
          # look up Routing Table 100 instead of the main system routing table.
          routingPolicyRules = [
            {
              From = "5.230.122.171";
              Table = 100;
              Priority = 1000;
            }
          ];

          # Table 100 Route: Send all traffic in this table through the internal noez gateway
          routes = [
            {
              Destination = "172.16.30.0/30";
              Scope = "link";
            }
            {
              Gateway = "172.16.30.1"; # The gateway of your internal subnet
              Table = 100;
            }
          ];
        };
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
