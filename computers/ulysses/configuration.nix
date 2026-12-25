{
  config,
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
    causers.users = ["christian" "marianne"];
    cabackupclient = {
      enable = true;
      serverAddress = "ulpia.windows.catbertsen.de";
      serverHostkey = ../ulpia/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "ulpia-backup";
      dataSets = ["rpool/home"];
      networks = ["192.168.178.0/24"];
    };
    # GNOME Desktop Sharing uses a real ACME certificate, registered into each
    # user's GNOME Remote Desktop data directory by ACME's postRun hook.
    security.acme = {
      acceptTerms = true;
      useRoot = true;
      defaults.email = "christian@wudika.de";
      certs."ulysses.windows.catbertsen.de" = {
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
    caprinters.defaultPrinter = "Canon_MF660C_Series_UFR_II";

    # Keep this host's public DNS record current. Route 53 credentials are
    # usable from any fleet host, so the machine that owns the LAN address
    # updates its own A record instead of running a updater on the DCs.
    caroute53dns = {
      enable = true;
      environmentFile = config.sops.templates."route53WindowsCatbertsenCredentials".path;
    };

    # GNOME's Document Scanner / simple-scan uses libsane. Keep only sane-airscan
    # as the scanner source on ulysses: disable the eSCL backend, the Canon BJNP
    # pixma backend, the network backend and the webcam V4L backend, so the
    # Canon MF660C shows up once and no unrelated devices are listed.
    hardware.sane.disabledDefaultBackends = ["escl" "pixma" "net" "v4l"];

    # The Linux console (tty1 login) uses the plain German standard layout;
    # Christian's Sway keeps Neo via the shared configuration.
    console.keyMap = lib.mkForce "de";

    # GDM's greeter uses the system X11 XKB settings: plain German first and
    # Neo second. Christian's Sway session keeps Neo first from the shared
    # keyboard settings.
    services.xserver.xkb.variant = lib.mkForce ",neo,";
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
    # Keep a local account (e.g. mom's) and the AD account in sync on
    # password changes. pam_unix runs first so it prompts once and stores the
    # new password on the PAM stack; pam_sss then reuses it for the AD change.
    # pam_unix is `required` so a successful local change does not stop the
    # stack; pam_sss is `sufficient` so a failed AD change (domain offline)
    # still leaves the local password changed.
    security.pam.services = {
      passwd.rules.password = {
        unix.control = lib.mkForce "required";
        sss.settings = {
          use_authtok = true;
          use_first_pass = true;
        };
      };
      login.rules = {
        # GDM's gdm-password substacks the login service, so this also covers
        # expired-password changes at graphical login.
        password = {
          unix.control = lib.mkForce "required";
          sss.settings = {
            use_authtok = true;
            use_first_pass = true;
          };
        };
        # Prefer AD/SSSD for authentication so mom gets a Kerberos ticket;
        # fall back to the local shadow entry when the domain is unreachable.
        auth.sss.order =
          config.security.pam.services.login.rules.auth.unix.order - 100;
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
  };
}
