{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cayubikey;
in {
  imports = [
  ];

  options.cayubikey = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable YubiKey support on this computer
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      udev.packages = [pkgs.yubikey-personalization];
      pcscd.enable = true;
    };

    # programs.gnupg.agent = {
    #   enableExtraSocket = true;
    #   enableSSHSupport = true;
    #   enable = true;
    # };
    #
    services.openssh.extraConfig = "StreamLocalBindUnlink = yes\n";
  };
}
