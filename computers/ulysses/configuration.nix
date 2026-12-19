{
  lib,
  pkgs,
  ...
}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
    ../../modules/samba-client.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_494Y1154YMMS"];
    # Samba client configuration (smbclient over Kerberos) for the AD member.
    casmbclient.enable = true;
    cabackupclient = {
      enable = true;
      serverAddress = "ulpia.windows.catbertsen.de";
      serverHostkey = ../ulpia/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "ulpia-backup";
      dataSets = ["rpool/home"];
      networks = ["192.168.178.0/24"];
    };
    caprinters.defaultPrinter = "Canon_MF660C_Series_UFR_II";

    # The Linux console (tty1 login) uses the plain German standard layout;
    # Christian's Sway keeps Neo via the shared configuration.
    console.keyMap = lib.mkForce "de";

    # The regreet login session uses plain German first and Neo second; the
    # user session keeps Neo first (the shared default).
    cawayland.greeterKeyboardSettings = ''
      export XKB_DEFAULT_LAYOUT="de,de,us"
      export XKB_DEFAULT_MODEL="pc105"
      export XKB_DEFAULT_VARIANT=",neo,"
      export XKB_DEFAULT_OPTIONS=",,"
    '';

    networking = {
      hostId = "a2d79e48";
      hostName = "ulysses";
      domain = "windows.catbertsen.de";
      # The WiFi DNS does not route the AD zone; pin the DC for GSSAPI.
      extraHosts = "192.168.10.252 archon.windows.catbertsen.de archon 192.168.178.252 consul.windows.catbertsen.de consul";
    };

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
          # Ulpia's consul DC is normally reachable on the same network; use it
          # as primary and fall back to archon.
          kdc = ["192.168.178.252" "192.168.10.252"];
          admin_server = "192.168.178.252";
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
          # Ulpia's consul DC is normally reachable on the same network; use it
          # as primary and fall back to archon.
          ad_server = "consul.windows.catbertsen.de";
          ad_backup_server = "archon.windows.catbertsen.de";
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
  };
}
