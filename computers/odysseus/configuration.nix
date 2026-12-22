{
  config,
  lib,
  pkgs,
  ...
}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
    ./wireguard.nix
    ../../modules/samba-client.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_988Y10GMYMMS"];
    # Samba client configuration (smbclient over Kerberos) for the AD member.
    casmbclient.enable = true;
    # Filebot license is stored in sops and installed by home-manager.
    causers.filebotLicense = config.sops.secrets."filebot/license".path;
    environment.systemPackages = with pkgs; [
      adcli
      krb5
      realmd
    ];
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
          # Odysseus' WiFi DNS does not route the AD zone; use both DCs directly.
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
          # GSSAPI/GSS-SPNEGO needs the DC's hostname (not a bare IP), so
          # resolve archon statically despite the WiFi DNS gap.
          ad_server = "archon.windows.catbertsen.de";
          # Fail over to the second DC; DNS SRV round-robin is not reliable.
          ad_backup_server = "consul.windows.catbertsen.de";
          krb5_realm = "WINDOWS.CATBERTSEN.DE";
          # Honor RFC2307 POSIX attributes stored in AD (uidNumber/gidNumber),
          # so domain users can mirror local numeric IDs.
          ldap_id_mapping = "false";
          use_fully_qualified_names = "false";
          fallback_homedir = "/home/%u@%d";
          default_shell = "/run/current-system/sw/bin/bash";
        };
      };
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
    # su/sudo trial for odysseus only (see ~/.opencode/plan/su-sudo-ssh-agent.md):
    # su authenticates root's password only; sudo requires Christian's
    # forwarded SSH agent to offer a key in the root-owned authorized_keys file.
    security.pam.services.su.rules.auth.sss.enable = lib.mkForce false;
    security.pam.rssh.enable = true;
    security.pam.rssh.settings.auth_key_file = "/etc/ssh/authorized_keys.d/christian";
    security.pam.services.sudo.rssh = true;
    security.pam.services.sudo.rules.auth.unix.enable = lib.mkForce false;
    security.pam.services.sudo.rules.auth.sss.enable = lib.mkForce false;
    # NOPASSWD would bypass PAM; make sudo run PAM and never cache a success.
    security.sudo.wheelNeedsPassword = lib.mkForce true;
    security.sudo.extraConfig = lib.mkAfter "Defaults timestamp_timeout=0";
    # Resolve unqualified names through SSSD first so a plain `christian`
    # login becomes the AD identity even though a local passwd entry exists.
    # `files` remains the fallback for all local system accounts.
    system.nssDatabases = {
      passwd = lib.mkOrder 500 ["sss"];
      group = lib.mkOrder 500 ["sss"];
    };
    cabackupclient = {
      enable = true;
      serverAddress = "alexandria.windows.catbertsen.de";
      serverHostkey = ../alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "alexandria-backup";
      dataSets = ["rpool/home"];
      # Only back up while Odysseus is on the 192.168.10 network. The
      # 192.168.178 network reaches alexandria over the router, which competes
      # with the bulk alexandria-to-ulpia forwarding and slows it down.
      networks = ["192.168.10.0/24"];
    };
    # GNOME Desktop Sharing uses a real ACME certificate, registered into each
    # user's GNOME Remote Desktop data directory by ACME's postRun hook.
    security.acme = {
      acceptTerms = true;
      useRoot = true;
      defaults.email = "christian@wudika.de";
      certs."odysseus.windows.catbertsen.de" = {
        dnsResolver = "205.251.193.108:53";
        dnsProvider = "route53";
        environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
        webroot = null;
        postRun = let
          getent = "${pkgs.getent}/bin/getent";
          coreutils = pkgs.coreutils;
        in ''
          set -eu
          for user in ${lib.escapeShellArgs config.causers.users}; do
            home=$(${getent} passwd "$user" | ${coreutils}/bin/cut -d: -f6)
            group=$(${coreutils}/bin/id -g "$user")
            # Create the parents as the user too. If they are missing,
            # `install -d` would create them as root, which later breaks the
            # user's keyring and other XDG data under ~/.local/share.
            ${coreutils}/bin/install -d -m 755 -o "$user" -g "$group" \
              "$home/.local" "$home/.local/share"
            dir="$home/.local/share/gnome-remote-desktop"
            ${coreutils}/bin/install -d -m 700 -o "$user" -g "$group" "$dir"
            ${coreutils}/bin/install -m 644 -o "$user" -g "$group" cert.pem "$dir/tls.crt"
            ${coreutils}/bin/install -m 600 -o "$user" -g "$group" key.pem "$dir/tls.key"
          done
        '';
      };
    };
    caprinters.defaultPrinter = "kyocera5021cdw";
    networking = {
      hostId = "31c099d4";
      hostName = "odysseus";
      domain = "windows.catbertsen.de";
      # Odysseus' WiFi DNS does not route the AD zone; pin the DC so SSSD
      # can canonicalize it for GSSAPI.
      extraHosts = "192.168.10.252 archon.windows.catbertsen.de archon 192.168.178.252 consul.windows.catbertsen.de consul";
    };
  };
}
