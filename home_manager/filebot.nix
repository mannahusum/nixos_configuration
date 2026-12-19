{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.ca.filebot;
in {
  imports = [
  ];

  options = {
    ca.filebot = {
      license = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Path to a filebot license or null
        '';
      };
    };
  };

  config = mkIf (cfg.license != null) {
    # The license is often a runtime path such as a sops secret; keep it as an
    # out-of-store symlink so evaluation does not need to read /run/secrets.
    xdg.dataFile."filebot/data/.license".source =
      config.lib.file.mkOutOfStoreSymlink cfg.license;
    home.packages = with pkgs; [
      filebot
    ];
  };
}
