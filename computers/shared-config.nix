{modulesPath, ...}: {
  imports = [
    (modulesPath + "/profiles/base.nix")
    ./shared-config-combined.nix
    ../modules/networking.nix
    ../modules/sshd.nix
    ../modules/standard-software.nix
    ../modules/uefi.nix
    ../modules/usermount.nix
    ../modules/users.nix
    ../modules/wayland.nix
    ../modules/yubikey.nix
  ];

  config = {
    services.fwupd = {
      enable = true;
    };
    i18n = {
      defaultLocale = "de_DE.UTF-8";
      extraLocaleSettings = {
        LC_COLLATE = "de_DE.UTF-8";
        LC_CTYPE = "de_DE.UTF-8";
      };
    };
    hardware.graphics.enable = true;

    # Neo for the local X11/XWayland and VT console; hosts that view a remote
    # BMC override this to US.
    services.xserver.xkb = {
      layout = "de,de,us";
      model = "pc105";
      variant = "neo,,";
      options = ",,";
    };
    console.useXkbConfig = true;

    canetworking.enable = true;
    casoftware.enable = true;
    casshd.enable = true;
    causers.enable = true;
    cauefi.enable = true;
    causermount.enable = true;
    cawayland.enable = true;
    cayubikey.enable = true;
  };
}
