{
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
    cadrives.system = ["/dev/disk/by-id/nvme-Skhynix_BC501_NVMe_512GB_SAKAK94QA3205O843W37"];

    # Harvey is a plain fileshare machine: no printers.
    caprinters.enable = lib.mkForce false;

    # Harvey is a tablet: suspend/resume works (verified with rtcwake), so keep
    # GNOME's battery-idle auto-suspend enabled. `surface-pro.nix` turns
    # AC-idle suspend off for all Surface machines. The power button is the
    # wake path: waking it must not re-suspend it.
    cawayland.gnomePowerButtonAction = "nothing";

    # Regina Marquart is a local account on harvey. Christian is our SSH user
    # and must stay; `causers.users` replaces the default list, so name both.
    causers.users = ["christian" "reginam"];
    services.displayManager.autoLogin = {
      enable = true;
      user = "reginam";
    };

    # reginam has no password and is auto-logged in, so a GNOME lock screen
    # would strand her on a password prompt she cannot satisfy. Harvey is the
    # only machine with this setup, so disable the lock screen here.
    programs.dconf.profiles.user.databases = lib.mkAfter [
      {
        settings = {
          "org/gnome/desktop/screensaver" = {
            lock-enabled = false;
          };
        };
      }
    ];

    # Home directories are ZFS datasets; surface-pro already provides the
    # christian/marianne list, so only add reginam (list options concatenate).
    cadrives.homesFor = ["reginam"];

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

    # Harvey is an AD member: pin the DCs explicitly because the WiFi DNS
    # does not route the AD zone.
    casmbclient.enable = true;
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
          kdc = ["192.168.178.252" "192.168.10.252"];
          admin_server = "192.168.178.252";
        };
      };
    };
    services.sssd = {
      enable = true;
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
          ad_server = "consul.windows.catbertsen.de";
          ad_backup_server = "archon.windows.catbertsen.de";
          krb5_realm = "WINDOWS.CATBERTSEN.DE";
          ldap_id_mapping = "false";
          use_fully_qualified_names = "false";
          fallback_homedir = "/home/%u@%d";
          default_shell = "/run/current-system/sw/bin/bash";
        };
      };
    };
    system.nssDatabases = {
      passwd = lib.mkOrder 500 ["sss"];
      group = lib.mkOrder 500 ["sss"];
    };
    networking = {
      hostId = "81f167bf";
      hostName = "harvey";
      domain = "windows.catbertsen.de";
      extraHosts = "192.168.10.252 archon.windows.catbertsen.de archon 192.168.178.252 consul.windows.catbertsen.de consul";
    };
  };
}
