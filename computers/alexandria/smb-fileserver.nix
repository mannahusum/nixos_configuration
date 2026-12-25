{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  adDomain = "windows.catbertsen.de";
  dcName = "archon.windows.catbertsen.de";
  adDcIp = "192.168.10.252";
  # This member server's own TLS name (hostname -f on alexandria).
  hostCertName = "alexandria.windows.catbertsen.de";
  adWorkgroup = "CATA";
  adNetbiosName = "alexandria";
  smbShare = path: {
    inherit path;
    "read only" = "no";
    # Shared media lives under Medien (gid 3000); force the SMB session's
    # effective group so created files/directories stay in that group.
    "force group" = "medien";
    "map acl inherit" = "yes";
    "inherit acls" = "yes";
    "vfs objects" = "fruit acl_xattr";
    "acl_xattr:default acl style" = "posix";
    "smb3 unix extensions" = "yes";
    # Keep new files group-writable and new directories group-writable and
    # traversable; the setgid bit on the media directories preserves medien.
    "create mask" = "0664";
    "directory mask" = "0775";
    "fruit:resource" = "xattr";
  };
in {
  # We are a member server only; the AD DC (and its DNS backend) runs in a
  # container on this host, so systemd-resolved keeps owning /etc/resolv.conf.

  environment.systemPackages = with pkgs; [
    adcli
    oddjob
    sssd
    krb5
    realmd
    openldap
  ];

  security.krb5 = {
    enable = true;
    package = pkgs.krb5;
    settings = {
      libdefaults = {
        default_realm = lib.strings.toUpper adDomain;
        dns_lookup_realm = "false";
        dns_lookup_kdc = "true";
        # Keep HTTP service tickets for the public names, not their CNAME
        # targets (keycloak.catbertsen.de -> hydra.catbertsen.de).
        dns_canonicalize_hostname = "false";
        rdns = "true";
      };
      realms."${lib.strings.toUpper adDomain}" = {
        default_domain = "${lib.strings.toLower adDomain}";
        # Round-robin over both DCs without relying on DNS SRV or the VPN route.
        kdc = ["archon.windows.catbertsen.de" "consul.windows.catbertsen.de"];
        admin_server = "archon.windows.catbertsen.de";
      };
      "domain_realm" = {
        "${adNetbiosName}" = lib.strings.toUpper adDomain;
        # Public browser names below catbertsen.de live in the AD realm.
        ".catbertsen.de" = lib.strings.toUpper adDomain;
        "catbertsen.de" = lib.strings.toUpper adDomain;
        "keycloak.catbertsen.de" = lib.strings.toUpper adDomain;
      };
    };
  };

  services = {
    ntp = {
      enable = true;
      servers = [
        "ptbtime1.ptb.de"
        "ptbtime2.ptb.de"
        "ptbtime3.ptb.de"
      ];
    };
    sssd = {
      enable = true;
      settings = {
        sssd = {
          services = "nss, pam, ifp";
          domains = adDomain;
        };
        "domain/${adDomain}" = {
          id_provider = "ad";
          auth_provider = "ad";
          access_provider = "ad";
          ad_domain = adDomain;
          ad_server = dcName;
          # Fail over to the second DC; DNS SRV round-robin is not reliable.
          ad_backup_server = "consul.windows.catbertsen.de";
          krb5_realm = strings.toUpper adDomain;
          # Honor RFC2307 POSIX attributes stored in AD (uidNumber/gidNumber),
          # so domain users can mirror local numeric IDs.
          ldap_id_mapping = "false";
          use_fully_qualified_names = "false";
          fallback_homedir = "/home/%u@%d";
          default_shell = "/run/current-system/sw/bin/bash";
        };
      };
    };
  };

  # SSH accepts an existing Kerberos ticket (GSSAPI) or an SSH key; password
  # auth is off again. Console logins still use PAM/SSSD and get a TGT. The
  # stock OpenSSH is built without GSSAPI support, so use the Kerberos build.
  programs.ssh.package = pkgs.opensshWithKerberos;
  services.openssh.settings = {
    PasswordAuthentication = lib.mkForce false;
    GSSAPIAuthentication = true;
    GSSAPICleanupCredentials = true;
  };
  security.pam.services.sshd.makeHomeDir = true;

  # The stock `samba-smbd` unit is enough for a member fileserver. The
  # all-in-one `samba` binary only exists in a Domain Controller build, so
  # do not use it here.
  security.acme = {
    acceptTerms = true;
    useRoot = true;
    defaults.email = "christian@wudika.de";
    certs = {
      "alexandria.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        # environmentFile = "/run/windows.catbertsen.de.env";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/chmod 600 key.pem
        '';
      };
      "alexandria.catbertsen.de" = {
        dnsResolver = "205.251.194.49:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53CatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      "archon.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        # environmentFile = "/run/windows.catbertsen.de.env";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      "archon.catbertsen.de" = {
        dnsResolver = "205.251.194.49:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53CatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
    };
  };

  # The AMI MegaRAC BMC web interface. DNS-01 is used for issuance, then the
  # cabmc module uploads the pair with the dedicated alexandria-cert account.
  cabmc = {
    enable = true;
    address = "192.168.10.250";
    certName = "alexandria-bmc.windows.catbertsen.de";
    userName = "alexandria-cert";
    passwordFile = config.sops.secrets."bmc/alexandria-cert/password".path;
    environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
  };

  services = {
    samba = {
      # Member-server Samba needs ADS support for `net ads join`; the stock
      # package builds with `--without-ads`, so enable LDAP/ADS here.
      # `samba-tool` (e.g. `drs showrepl`) imports cryptography unconditionally,
      # but nixpkgs only adds it to samba's PYTHONPATH for domain-controller
      # builds. Add it explicitly for the member server, like on ulpia.
      package =
        (pkgs.samba4.override {
          enableLDAP = true;
        }).overrideAttrs (old: {
          pythonPath =
            old.pythonPath
            ++ [
              pkgs.python3Packages.cryptography
              pkgs.python3Packages.cffi
            ];
        });
      openFirewall = true;
      enable = true;
      nmbd.enable = false;
      # Samba uses winbindd for the AD id mapping (`idmap ... backend = sss`)
      # and for share authentication against the domain.
      winbindd.enable = true;
      settings = {
        global = {
          "netbios name" = adNetbiosName;
          "realm" = "${toUpper adDomain}";
          # This host is only a member server. The domain controller (and its
          # DNS backend) runs in a container, so Samba must not become a DC.
          "server role" = "member server";
          "workgroup" = adWorkgroup;
          "security" = "ads";
          "kerberos method" = "secrets and keytab";
          # AD users are resolved by SSSD; Samba's sss backend reuses that
          # mapping instead of running a second winbind NSS stack.
          "idmap config * : backend" = "tdb";
          "idmap config ${adWorkgroup} : backend" = "sss";
          "fruit:aapl" = "yes";
          "tls cafile" = "/etc/ssl/certs/ca-certificates.crt";
          "tls certfile" = "/var/lib/acme/${toLower hostCertName}/cert.pem";
          "tls enabled" = "yes";
          "tls keyfile" = "/var/lib/acme/${toLower hostCertName}/key.pem";
          "tls verify peer" = "ca_and_name_if_available";
          "winbind nss info" = "rfc2307";
        };
        homes = {
          "read only" = "no";
          "comment" = "Home directories";
          "valid users" = "%S";
          "vfs objects" = "fruit acl_xattr";
          "fruit:resource" = "xattr";
        };
        audio = smbShare "/media/audio";
        wii = smbShare "/media/games/wii";
        video = smbShare "/media/video";
        ultrastar = smbShare "/media/ultrastar";
        # Dedicated Time Machine target for the Mac mini, backed by its own
        # ZFS dataset (tank/backup/mini → /media/backup_mini).
        "mini_backup" = {
          "path" = "/media/backup_mini";
          "valid users" = "christian";
          "public" = "no";
          "writeable" = "yes";
          "force user" = "christian";
          "fruit:aapl" = "yes";
          "fruit:time machine" = "yes";
          "fruit:resource" = "xattr";
          "vfs objects" = "catia fruit streams_xattr acl_xattr";
          "acl_xattr:default acl style" = "posix";
          "smb3 unix extensions" = "yes";
        };
      };
    };
    avahi = {
      enable = true;
      nssmdns4 = mkDefault true;
      extraServiceFiles = {
        smb = ''
          <?xml version="1.0" standalone='no'?>
          <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
          <service-group>
           <name replace-wildcards="yes">%h</name>
           <service>
             <type>_smb._tcp</type>
             <port>445</port>
           </service>
           <service>
             <type>_device-info._tcp</type>
             <port>0</port>
             <txt-record>model=RackMac</txt-record>
           </service>
          </service-group>
        '';
        ssh = "${pkgs.avahi}/etc/avahi/services/ssh.service";
      };

      settings = {
        publish = {
          disable-publishing = false;
          disable-user-service-publishing = false;
          publish-workstation = true;
          publish-hinfo = true;
          publish-addresses = true;
        };
        server.use-ipv6 = true;
      };
    };
  };

  # Time Machine target for the Mac mini: its own ZFS dataset backs the Samba
  # share at /media/backup_mini. Idempotent across boots.
  systemd.services.zfs-backup-mini = {
    description = "Create the mini Time Machine ZFS dataset";
    wantedBy = ["multi-user.target"];
    before = ["samba-smbd.service"];
    after = ["zfs-mount.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -e
      ${pkgs.zfs}/bin/zfs list tank/backup/mini >/dev/null 2>&1 \
        || ${pkgs.zfs}/bin/zfs create -p tank/backup/mini
      ${pkgs.zfs}/bin/zfs set mountpoint=/media/backup_mini tank/backup/mini
      if ! ${pkgs.util-linux}/bin/mountpoint -q /media/backup_mini; then
        ${pkgs.zfs}/bin/zfs mount tank/backup/mini
      fi
      ${pkgs.coreutils}/bin/install -d -o christian -g christian -m 0770 /media/backup_mini
    '';
  };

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

  networking = {
    hostName = adNetbiosName;
    domain = adDomain;
    firewall.extraCommands = ''iptables -t raw -A OUTPUT -p udp -m udp --dport 137 -j CT --helper netbios-ns'';
    # The host firewall sees packets destined for the container's DC address,
    # so the AD service ports must be opened here, not just inside the container.
    firewall.allowedTCPPorts = [
      53
      88
      389
      636
      464
      3268
      3269
    ];
    firewall.allowedUDPPorts = [
      53
      88
      464
    ];
    firewall.allowedTCPPortRanges = [
      {
        from = 49152;
        to = 65535;
      }
    ];
  };

  # Resolve unqualified names through SSSD first so a plain `christian`
  # login becomes the AD identity even though a local passwd entry exists.
  # `files` remains the fallback for all local system accounts.
  system.nssDatabases = {
    passwd = lib.mkOrder 500 ["sss"];
    group = lib.mkOrder 500 ["sss"];
  };

  # Samba's TLS key permission check is strict (0600); keep it enforced across
  # boots even when acme rewrites the key without running postRun.
  systemd.tmpfiles.rules = [
    "z /var/lib/acme/alexandria.windows.catbertsen.de/key.pem 0600 root acme - -"
    "z /var/lib/acme/archon.windows.catbertsen.de/key4root.pem 0600 root acme - -"
  ];

  # The AD DC (and its DNS backend) runs in a container on this host. Only
  # queries for the AD domain are routed to the DC, so ordinary name
  # resolution keeps using the DHCP-provided DNS servers. `realm join` and
  # Kerberos SRV lookups therefore resolve through the DC once it is up.
  systemd.network.networks."40-br0".networkConfig = {
    DNS = [adDcIp];
    Domains = ["~${adDomain}"];
  };
}
