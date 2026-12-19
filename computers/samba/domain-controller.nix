{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.caDomainController;
  samba = config.services.samba.package;
  dcName = "${cfg.hostName}.${cfg.domain}";
in {
  options.caDomainController = {
    enable = mkEnableOption "an Active Directory domain controller";

    domain = mkOption {
      type = types.str;
      default = "windows.catbertsen.de";
      description = "AD domain served by this domain controller";
    };
    hostName = mkOption {
      type = types.str;
      example = "archon";
      description = "Host name of this domain controller";
    };
    gateway = mkOption {
      type = types.str;
      example = "192.168.10.1";
      description = "Default gateway of the container's network";
    };
    dnsForwarder = mkOption {
      type = types.str;
      example = "192.168.10.1";
      description = "Upstream DNS server forwarded for non-AD lookups";
    };
    workgroup = mkOption {
      type = types.str;
      default = "CATA";
      description = "NetBIOS workgroup";
    };
    tlsCertDir = mkOption {
      type = types.str;
      example = "/var/lib/acme/archon.windows.catbertsen.de";
      description = ''
        Directory with the domain controller's TLS certificate (cert.pem and
        key4root.pem); the host's acme service issues it and bind-mounts it
        read-only into the container.
      '';
    };
  };

  config = mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      adcli
      oddjob
      samba4Full
      sssd
      krb5
      realmd
      # Samba's dns_update needs `nsupdate` to register its DNS records (SRV,
      # CNAME, A) on first startup; the default hardcodes /usr/bin/nsupdate.
      bind
    ];

    security.krb5 = {
      enable = true;
      package = pkgs.krb5;
      settings = {
        libdefaults = {
          udp_preference_limit = 0;
          default_realm = strings.toUpper cfg.domain;
        };
        realms."${strings.toUpper cfg.domain}" = {
          kdc = dcName;
          admin_server = dcName;
        };
      };
    };

    # No NTP daemon inside the container: it shares the host's kernel clock,
    # ntpd in a container cannot adjust it (`ntp_adjtime: Operation not
    # permitted`), and Samba only needs correct time, which the host's ntpd
    # provides.
    services = {
      kerberos_server = {
        enable = false;
        settings = {
          realms."${cfg.domain}" = {
            acl = [
              {
                principal = "Administrator";
                access = ["add" "cpw"];
              }
            ];
          };
        };
      };
    };

    # Rebuild Samba with LDAP, MDNS and Domain Controller support
    nixpkgs.overlays = [
      (_self: super: {
        samba =
          (super.samba.override {
            enableLDAP = true;
            enableMDNS = true;
            enableDomainController = true;
            enableProfiling = true; # Optional for logging
          })
          .overrideAttrs (_finalAttrs: _previousAttrs: {
            pythonPath = with super; [
              python3Packages.cryptography
              python3Packages.dnspython
              python3Packages.markdown
              tdb
              ldb
              talloc
            ];
          });
      })
    ];

    # Use the `samba` all-in-one server binary instead of the per-daemon
    # units; it starts exactly the services needed for a DC.
    systemd.services = {
      resolvconf.enable = false;
      samba-smbd.enable = false;
      samba = {
        description = "Samba Service Daemon";

        requiredBy = ["samba.target"];
        partOf = ["samba.target"];

        serviceConfig = {
          ExecStart = "${samba}/sbin/samba --foreground --no-process-group";
          ExecReload = "${pkgs.coreutils}/bin/kill -HUP $MAINPID";
          LimitNOFILE = 16384;
          PIDFile = "/run/samba/samba.pid";
          Type = "notify";
          NotifyAccess = "all"; #may not do anything...
        };
        unitConfig.RequiresMountsFor = "/var/lib/samba";
      };
    };

    services.samba = {
      openFirewall = true;
      enable = true;
      nmbd.enable = false;
      winbindd.enable = false;
      settings = {
        global = {
          "dns forwarder" = cfg.dnsForwarder;
          "netbios name" = cfg.hostName;
          # The container also has a routable IPv6 address from the bridge, but
          # the DC only serves IPv4 clients. Samba's KDC otherwise tries to bind
          # UDP 88 on that IPv6 address and dies with ADDRESS_NOT_ASSOCIATED.
          "interfaces" = "127.0.0.1 eth0";
          "bind interfaces only" = "yes";
          # Register our DNS records through nsupdate (RFC2136/GSSAPI) instead
          # of the hardcoded /usr/bin/nsupdate that does not exist on NixOS.
          "nsupdate command" = "${pkgs.bind}/bin/nsupdate -g";
          "realm" = "${strings.toUpper cfg.domain}";
          "server role" = "active directory domain controller";
          "workgroup" = cfg.workgroup;
          # Map AD users to their RFC2307 POSIX uid/gid instead of SID-based IDs.
          "idmap_ldb:use rfc2307" = "yes";
          "fruit:aapl" = "yes";
          "tls cafile" = "/etc/ssl/certs/ca-certificates.crt";
          "tls certfile" = "${cfg.tlsCertDir}/cert.pem";
          "tls enabled" = "yes";
          "tls keyfile" = "${cfg.tlsCertDir}/key4root.pem";
          "tls verify peer" = "ca_and_name_if_available";
        };
        homes = {
          "read only" = "no";
          "comment" = "Home directories";
          "valid users" = "%S";
          "vfs objects" = "fruit acl_xattr";
          "fruit:resource" = "xattr";
        };
        sysvol = {
          path = "/var/lib/samba/sysvol";
          "read only" = "No";
        };
        netlogon = {
          path = "/var/lib/samba/sysvol/${cfg.domain}/scripts";
          "read only" = "No";
        };
      };
    };

    networking = {
      # eth0 is set up by the host's declarative container definition
      # (fixed MAC + local address); the router stays the gateway.
      defaultGateway = {
        address = cfg.gateway;
        interface = "eth0";
      };
      # Samba's internal DNS listens on all container interfaces, so the
      # domain controller resolves its own AD zone via loopback.
      nameservers = ["127.0.0.1"];
      search = [cfg.domain];
      # Write /etc/resolv.conf directly below instead of letting resolvconf
      # emit the systemd-resolved stub (which is disabled in this container).
      resolvconf.enable = false;
      # The bridge advertises IPv6 RAs; Samba's KDC races binding them at
      # startup. The DC only serves IPv4 clients, so disable IPv6 in the
      # container's own netns (the host and bridge stay untouched).
      enableIPv6 = false;
    };

    environment.etc."resolv.conf".text = ''
      nameserver 127.0.0.1
      search ${cfg.domain}
      options edns0 trust-ad
    '';

    # The container is a dedicated DC; it does not need a local packet filter.
    networking.firewall.enable = false;

    # The domain controller owns DNS (and /etc/resolv.conf); keep
    # systemd-resolved out of the way so it does not grab the stub listener.
    services.resolved.enable = false;
  };
}
