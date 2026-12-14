{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cadebug;
in {
  options.cadebug = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable debugging aids on this computer
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    boot.initrd.systemd.emergencyAccess = true;
    users.users.root.openssh.authorizedKeys.keys = pkgs.al_public_keys;
  };
}
