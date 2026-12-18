{lib, ...}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
    ./wireguard.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-Skhynix_BC501_NVMe_512GB_SAKAK94QA3205O843W37"];

    # Harvey is a plain fileshare machine: no printers.
    caprinters.enable = lib.mkForce false;

    # Harvey is a tablet: suspend/resume works (verified with rtcwake), so keep
    # GNOME's idle auto-suspend enabled. The default in `cawayland` is true.
    # The power button is the wake path: waking it must not re-suspend it.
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

    # The regreet login session uses plain German first and Neo second; the
    # user session keeps Neo first (the shared default).
    cawayland.greeterKeyboardSettings = ''
      export XKB_DEFAULT_LAYOUT="de,de,us"
      export XKB_DEFAULT_MODEL="pc105"
      export XKB_DEFAULT_VARIANT=",neo,"
      export XKB_DEFAULT_OPTIONS=",,"
    '';

    networking = {
      hostId = "81f167bf";
      hostName = "harvey";
    };
  };
}
