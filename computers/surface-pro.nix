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
      "d /media/hydra 0755 root root -"
      # `net ads` needs Samba's private messaging socket directory.
      "d /var/lib/samba/private/msg.sock 0700 root root -"
    ];
    services.autofs = {
      enable = true;
      timeout = 60;
      autoMaster = ''
        /media/alexandria /etc/auto.alexandria
        /media/ulpia /etc/auto.ulpia
        /media/hydra /etc/auto.hydra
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
          # Use the FQDN rather than the IP: with dns_canonicalize_hostname=false
          # the kernel CIFS upcall requests cifs/<server-name>; an IP would ask
          # for cifs/192.168.10.251, while the ticket is for the FQDN.
          address = "alexandria.windows.catbertsen.de";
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
          # Same as alexandria: the CIFS service ticket is cifs/<FQDN>.
          address = "ulpia.windows.catbertsen.de";
          shares = [
            "audio"
            "homes"
            "ultrastar"
            "video"
            "wii"
          ];
        };
        hydra = {
          # Paperless's SMB drop folder. Files written here are picked up by the
          # Paperless consumer on hydra; everything is owned by paperless there.
          address = "hydra.windows.catbertsen.de";
          shares = [
            "paperless"
          ];
        };
      };
    in
      lib.mapAttrs' (
        name: server:
          lib.nameValuePair "auto.${name}" {text = autoMap server.address server.shares;}
      )
      servers
      // {
        # NetworkManager runs dispatcher scripts on connection events. Start
        # the AD DNS registration as soon as WiFi or WireGuard is up; the hourly
        # timer retries if the matching DC is not reachable yet.
        "NetworkManager/dispatcher.d/50-ad-dns-register" = {
          mode = "0755";
          text = ''
            #!/bin/sh
            case "$1" in
              wlp1s0|wg0) ;;
              *) exit 0 ;;
            esac

            case "$2" in
              up|vpn-up)
                exec ${pkgs.systemd}/bin/systemctl --no-block start ad-dns-register.service
                ;;
            esac
          '';
        };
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
    # Group for the shared TERMSRV keytab: both desktop users may read it.
    users.groups.rdphelped.members = ["christian" "marianne"];
    # Export the host keytab with the TERMSRV service principal hourly, like
    # the file-server keytabs do. adcli reads the existing machine keytab and
    # regenerates it from the AD computer object; this keeps the TERMSRV entry
    # current even when Samba rotates the machine account password.
    systemd.services.rdp-keytab-refresh = {
      description = "Export the TERMSRV keytab for GNOME Remote Desktop";
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig.Type = "oneshot";
      script = ''
        set -eu
        KT=/etc/krb5.rdp.keytab
        TMP="$KT.new"
        rm -f "$TMP"
        ok=0
        for dc in consul archon; do
          # adcli authenticates with the machine account from the existing
          # keytab, so no Administrator secret is needed on the desktop hosts.
          install -m 0600 -o root -g root /etc/krb5.keytab "$TMP"
          if ${pkgs.adcli}/bin/adcli update -K "$TMP" \
               -S "$dc.windows.catbertsen.de" \
               --add-service-principal="TERMSRV/${config.networking.fqdn}" \
               >/dev/null 2>&1; then
            ok=1
            break
          fi
        done
        test "$ok" = 1
        ${pkgs.coreutils}/bin/chown root:rdphelped "$TMP"
        ${pkgs.coreutils}/bin/chmod 0640 "$TMP"
        ${pkgs.coreutils}/bin/mv -f "$TMP" "$KT"
      '';
    };
    systemd.timers.rdp-keytab-refresh = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
      };
    };
    # Register this host's own DNS name in AD DNS, authenticated with the
    # host machine account. The first registration makes that machine account
    # the owner of the dnsNode and grants it full control, so later refreshes
    # update its own record without Administrator credentials. The hourly timer
    # is the safety net; the NetworkManager dispatcher triggers it as soon as a
    # WiFi or WireGuard connection comes up.
    systemd.services.ad-dns-register = {
      description = "Register this host in AD DNS with its machine account";
      serviceConfig.Type = "oneshot";
      script = ''
        set -eu
        FQDN="${config.networking.fqdn}"
        MACHINE="${lib.toUpper config.networking.hostName + "$"}"
        STATE=/run/ad-dns-register
        KT="$STATE/krb5.keytab"
        CC="$STATE/krb5cc"
        rm -rf "$STATE"
        mkdir -p "$STATE"
        chmod 0700 "$STATE"
        # Only the real LAN addresses, so libvirt/docker bridges do not leak
        # made-up records into AD DNS.
        LAN_IPS="$(${pkgs.iproute2}/bin/ip -4 -o addr show \
          | ${pkgs.gawk}/bin/awk '$4 ~ /^192\.168\.(178|10)\./ { sub(/\/.*/, "", $4); print $4 }' \
          | tr '\n' ' ')"
        if [ -z "$LAN_IPS" ]; then
          echo "No 192.168.10.0/24 or 192.168.178.0/24 address is up"
          exit 0
        fi
        ok=0
        # Hostnames, not IPs: Kerberos needs ldap/<hostname> SPNs. The shared
        # `extraHosts` pins these two DCs, so they resolve before DHCP DNS.
        for dc in consul.windows.catbertsen.de archon.windows.catbertsen.de; do
          # Refresh the machine keytab from a reachable DC, then get a machine
          # ticket from it. adcli uses the existing keytab as its credentials.
          ${pkgs.coreutils}/bin/install -m 0600 /etc/krb5.keytab "$KT"
          if ! ${pkgs.coreutils}/bin/timeout 20 \
               ${pkgs.adcli}/bin/adcli update -K "$KT" -S "$dc" \
               >/dev/null 2>&1; then
            continue
          fi
          if ! KRB5CCNAME="FILE:$CC" ${pkgs.krb5}/bin/kinit -k \
               "$MACHINE@WINDOWS.CATBERTSEN.DE" \
               >/dev/null 2>&1; then
            continue
          fi
          if KRB5CCNAME="FILE:$CC" \
             ${config.services.samba.package}/bin/net ads dns register \
             -S "$dc" --force "$FQDN" $LAN_IPS; then
            ok=1
            break
          fi
        done
        KRB5CCNAME="FILE:$CC" ${pkgs.krb5}/bin/kdestroy >/dev/null 2>&1 || true
        test "$ok" = 1
      '';
    };
    systemd.timers.ad-dns-register = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
      };
    };
    # Turn the RDP backend on for the logged-in desktop users, use Kerberos
    # against the shared TERMSRV keytab, and keep credentials as a fallback.
    programs.dconf.profiles.user.databases = lib.mkAfter [
      {
        settings."org/gnome/desktop/remote-desktop/rdp" = {
          enable = true;
          "kerberos-keytab" = "/etc/krb5.rdp.keytab";
          # GSettings flags are stored as a string array, so this must be a
          # Nix list (GVariant `as`), not a single string.
          "auth-methods" = ["kerberos" "credentials"];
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
      # RDP clients for helping other users' GNOME Desktop Sharing.
      # freerdp ships xfreerdp (X11/XWayland), sdl-freerdp (recommended on
      # Wayland) and the unmaintained wlfreerdp.
      freerdp
      remmina
    ];
    system.stateVersion = "25.11";
  };
}
