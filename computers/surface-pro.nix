{
  config,
  disko,
  lanzaboote,
  lib,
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
    ./networkmanager-wifi.nix
    sops-nix.nixosModules.sops
  ];

  config = {
    boot = {};
    cadrives = {
      enable = true;
      boot = null;
      swapsize = "32G";
      espsize = "1G";
      homesFor = ["christian" "marianne"];
    };

    # The automount itself is set up by root, so it needs a root Kerberos
    # ticket from the host keytab. Per-user access then uses each user's own
    # ticket via multiuser.
    systemd.services.cifs-kinit = {
      description = "Kerberos ticket for root CIFS mounts";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      path = [pkgs.krb5];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        # Harvey's DCs are only reachable while the network is up; retry so a
        # later autofs mount still has a machine ticket. Use an explicit FILE
        # ccache because CIFS upcall does not use the root KCM cache.
        Environment = "KRB5CCNAME=FILE:/tmp/krb5cc_0";
        Restart = "on-failure";
        RestartSec = "30s";
      };
      script = ''
        kinit -k "${lib.toUpper config.networking.hostName}\$@WINDOWS.CATBERTSEN.DE"
      '';
    };

    # Network shares of alexandria (192.168.10.251) and ulpia (192.168.178.251).
    # autofs mounts them on first access (not at boot). The mount itself is
    # authenticated with the machine account ticket, while multiuser lets
    # each logged-in user authenticate with their own Kerberos ticket for
    # actual file rights, including writes.
    systemd.tmpfiles.rules = [
      "d /media/alexandria 0755 root root -"
      "d /media/ulpia 0755 root root -"
    ];
    services.autofs = {
      enable = true;
      timeout = 60;
      autoMaster = ''
        /media/alexandria /etc/auto.alexandria
        /media/ulpia /etc/auto.ulpia
      '';
    };
    environment.etc = let
      # Only christian accesses the shares on the Surface machines. The mount
      # is done by root, but `cruid` makes the CIFS upcall use christian's
      # Kerberos ticket, so the server still enforces christian's rights.
      localUid = 1005;
      autoMap = address: shares:
        lib.concatMapStringsSep "\n" (
          # No uid/gid/forceuid/forcegid/file_mode/dir_mode overrides: `posix`
          # makes the client show the server's real owner, group and mode bits,
          # and `noperm` leaves access checks to the server.
          share: "${share} -fstype=cifs,sec=krb5,vers=3.1.1,cruid=${toString localUid},posix,noperm,noatime ://${address}/${share}"
        )
        shares
        + "\n";
      servers = {
        alexandria = {
          address = "192.168.10.251";
          shares = [
            "audio"
            "homes"
            "mini_backup"
            "ultrastar"
            "video"
            "wii"
          ];
        };
        ulpia = {
          address = "192.168.178.251";
          shares = [
            "audio"
            "homes"
            "ultrastar"
            "video"
            "wii"
          ];
        };
      };
    in
      lib.mapAttrs' (
        name: server:
          lib.nameValuePair "auto.${name}" {text = autoMap server.address server.shares;}
      )
      servers;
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
      # Surface machines are interactive: keep battery-idle suspend, but never
      # sleep/hibernate while plugged in (mains power).
      gnomeSuspendOnAc = false;
    };
    causers = {
      desktop = true;
      ui = true;
      # Swaylock does not accept the password on the Surface machines; disable
      # idle locking there, while desktop machines keep it.
      swaylock = false;
    };
    # Keep the logged-in user's Kerberos ticket renewed. krenew runs as a
    # per-user systemd service; `%U` resolves to that user's uid, matching the
    # deterministic FILE ccache used by SSSD and CIFS (`/tmp/krb5cc_<uid>`).
    # `-K 240` checks every four hours, well inside the default 10-hour ticket
    # lifetime, and `-i` keeps running if the cache temporarily goes away.
    # Local users without a Kerberos ticket are skipped by the ExecCondition.
    systemd.user.services.krenew = {
      description = "Renew Kerberos ticket for the logged-in user";
      wantedBy = ["default.target"];
      after = ["network-online.target"];
      environment.KRB5CCNAME = "FILE:/tmp/krb5cc_%U";
      startLimitIntervalSec = 0;
      startLimitBurst = 0;
      serviceConfig = {
        ExecCondition = "${pkgs.coreutils}/bin/test -r /tmp/krb5cc_%U";
        ExecStart = "${pkgs.kstart}/bin/krenew -K 240 -i";
        Restart = "on-failure";
        RestartSec = "60s";
      };
    };
    services = {
      pcscd.enable = true;
      fwupd = {
        enable = true;
      };
    };
    # GNOME Desktop Sharing (RDP/VNC through gnome-remote-desktop).
    services.gnome.gnome-remote-desktop.enable = true;
    # Turn the RDP backend on for the logged-in desktop users. Credentials
    # still have to be set once in GNOME Settings -> Sharing.
    programs.dconf.profiles.user.databases = lib.mkAfter [
      {
        settings."org/gnome/desktop/remote-desktop/rdp" = {
          enable = true;
        };
      }
    ];

    networking = {
      firewall.enable = false;
      firewall.allowedTCPPorts = [3389 5900];
      networkmanager = {
        enable = true;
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
