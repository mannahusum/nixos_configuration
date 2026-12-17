{lib, ...}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_494Y1154YMMS"];
    cabackupclient = {
      enable = true;
      serverAddress = "ulpia.local";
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
    };
  };
}
