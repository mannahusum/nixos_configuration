{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  adDomain = "windows.catbertsen.de";
  # Certificate name for this member server (host acme, not the DC container).
  hostCertName = "ulpia.windows.catbertsen.de";
  adDcIp = "192.168.178.252";
  adWorkgroup = "CATA";
  adNetbiosName = "ulpia";
  # AMI MegaRAC BMC for this board. The certificate upload uses the dedicated
  # `ulpia-cert` account; the admin `root` account is not needed by renewals.
  bmcAddress = "192.168.178.250";
  bmcUser = "ulpia-cert";
  bmcUploader = pkgs.writeShellApplication {
    name = "bmc-upload-cert";
    runtimeInputs = [
      pkgs.curl
      pkgs.coreutils
      pkgs.gnused
      pkgs.gnugrep
    ];
    text = ''
      set -eu

      if [ "$#" -ne 2 ]; then
        echo "usage: bmc-upload-cert <cert.pem> <key.pem>" >&2
        exit 2
      fi
      cert="$1"
      key="$2"
      base="https://${bmcAddress}"
      user="${bmcUser}"
      password_file="${config.sops.secrets."bmc/ulpia-cert/password".path}"

      password="$(cat "$password_file")"
      cookie=""
      csrf=""

      # The BMC's GoAhead web server closes TLS without a clean shutdown, so
      # curl reports error 56 but still returns a valid login body. Ignore the
      # exit status and parse the body instead.
      login() {
        curl --http1.0 -k -sS -X POST "$base/rpc/WEBSES/create.asp" \
          --data-urlencode "WEBVAR_USERNAME=$user" \
          --data-urlencode "WEBVAR_PASSWORD=$password" || true
      }

      body="$(login)"
      cookie="$(printf '%s\n' "$body" | sed -nE "s/.*SESSION_COOKIE' : '([^']+)'.*/\1/p" | head -n 1)"
      csrf="$(printf '%s\n' "$body" | sed -nE "s/.*CSRF_TOKEN' : '([^']+)'.*/\1/p" | head -n 1)"
      if [ -z "$cookie" ] || [ -z "$csrf" ]; then
        echo "BMC login failed" >&2
        printf '%s\n' "$body" >&2
        exit 1
      fi

      auth_headers=(
        -H "Cookie: test=1; SessionCookie=$cookie; Username=$user; Csrf=$csrf"
        -H "X-Csrf: $csrf"
      )

      # Upload the certificate first, then the private key. The BMC validates
      # the pair only after both are in place.
      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        -F "/tmp/actualcert.pem?16384=@$cert;type=application/x-pem-file" \
        "$base/page/upload_ssl_certificate.html?name=privkeyupload" || true
      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        -F "/tmp/actualprivkey.pem?16384=@$key;type=application/x-pem-file" \
        "$base/page/upload_ssl_certificate.html?name=privkeyupload&status=uploadcomplete" || true

      validate="$(curl --http1.0 -k -sS "''${auth_headers[@]}" \
        "$base/rpc/validatesslcert.asp" || true)"
      if ! printf '%s\n' "$validate" |
        grep -qE "'CERT_VALID' : 1.*'PRIVKEY_VALID' : 1"; then
        echo "BMC rejected the uploaded certificate/key pair" >&2
        printf '%s\n' "$validate" >&2
        exit 1
      fi

      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        "$base/rpc/restartwebserver.asp" || true

      # The webserver is briefly down while it reloads the certificate. Wait
      # for it to answer again, but do not fail the renewal if it is slow.
      i=0
      while [ "$i" -lt 60 ]; do
        if curl --http1.0 -k -sS -I "$base" >/dev/null 2>&1; then
          exit 0
        fi
        i=$((i + 1))
        sleep 2
      done
      echo "BMC webserver did not come back after certificate restart" >&2
      exit 1
    '';
  };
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
  # This host is a member server; the AD DC (and its DNS backend) runs in the
  # consul container on this host, so systemd-resolved keeps owning
  # /etc/resolv.conf.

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
        kdc = [adDcIp "192.168.10.252"];
        admin_server = adDcIp;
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
          # Ulpia hosts its own consul DC; fall back to the archon DC.
          ad_server = "consul.windows.catbertsen.de";
          ad_backup_server = "archon.windows.catbertsen.de";
          krb5_realm = strings.toUpper adDomain;
          # Honor RFC2307 POSIX attributes stored in AD.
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
      "ulpia.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        # environmentFile = "/run/windows.catbertsen.de.env";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/chmod 600 key.pem
          # ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      "ulpia.catbertsen.de" = {
        dnsResolver = "205.251.194.49:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53CatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/chmod 600 key.pem
          # ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      # The consul domain controller's certificate; the container mounts this
      # directory read-only, so produce key4root.pem as well.
      "consul.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      "consul.catbertsen.de" = {
        dnsResolver = "205.251.194.49:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53CatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${pkgs.coreutils.out}/bin/install -o root -g root -m 600 key.pem key4root.pem
        '';
      };
      # The AMI MegaRAC BMC web interface. DNS-01 is used for issuance, then the
      # certificate/key pair is uploaded to the BMC with the dedicated user.
      "ulpia-bmc.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = ''
          ${bmcUploader}/bin/bmc-upload-cert cert.pem key.pem
        '';
      };
    };
  };

  services = {
    samba = {
      # Member-server Samba needs ADS support for `net ads join`; the stock
      # package builds with `--without-ads`, so enable LDAP/ADS here.
      # `samba-tool computer generate-csr` imports cryptography
      # unconditionally, but nixpkgs only adds it to samba's PYTHONPATH for
      # domain-controller builds. Add it explicitly for the member server.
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
          # Member server only; the DC (and its DNS backend) is the consul
          # container, so Samba must not become a DC.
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

  networking = {
    hostName = adNetbiosName;
    domain = adDomain;
    firewall.extraCommands = ''iptables -t raw -A OUTPUT -p udp -m udp --dport 137 -j CT --helper netbios-ns'';
    # Ulpia's own consul DC is local; pin it so SSSD can canonicalize it for
    # GSSAPI before the AD DNS zone is available. The shared DC and alexandria
    # pins live in modules/networking.nix (multi-line, so /etc/hosts stays
    # well-formed).
    # The host firewall sees packets destined for the consul DC's container
    # address, so open the AD service ports here as well.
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
    "z /var/lib/acme/ulpia.windows.catbertsen.de/key.pem 0600 root acme - -"
    "z /var/lib/acme/consul.windows.catbertsen.de/key4root.pem 0600 root acme - -"
  ];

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

  # The AD DC (and its DNS backend) runs in the consul container on this host.
  # Only queries for the AD domain are routed to it, so ordinary name
  # resolution keeps using the DHCP-provided DNS servers. `realm join` and
  # Kerberos SRV lookups therefore resolve through consul once it is up.
  systemd.network.networks."40-br0".networkConfig = {
    DNS = [adDcIp];
    Domains = ["~${adDomain}"];
  };
}
