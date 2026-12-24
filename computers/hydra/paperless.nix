{
  config,
  lib,
  ...
}: let
  cfg = config.hydraPaperless;
in {
  options.hydraPaperless = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether Paperless-ngx should run on hydra with its data on rpool.
      '';
    };
    domain = lib.mkOption {
      type = lib.types.str;
      default = "paperless.catbertsen.de";
      description = ''
        Domain under which Paperless is reachable.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Both datasets are mounted at their usual application paths, so the
    # backup cascade only has to cover rpool/services.
    fileSystems."/var/lib/paperless" = {
      device = "rpool/services/paperless/dataDir";
      fsType = "zfs";
      neededForBoot = true;
    };
    # PostgreSQL's cluster lives in /var/lib/postgresql/15, so mount the
    # dataset at that version directory. Mounting the parent would also work,
    # but would put the whole /var/lib/postgresql tree on the dataset.
    fileSystems."/var/lib/postgresql/15" = {
      device = "rpool/services/paperless/database";
      fsType = "zfs";
      neededForBoot = true;
    };

    services.paperless = {
      enable = true;
      dataDir = "/var/lib/paperless";
      configureNginx = true;
      domain = cfg.domain;
      database.createLocally = true;
      passwordFile = config.sops.secrets."paperless/admin_password".path;
    };

    services.nginx.virtualHosts.${cfg.domain} = {
      enableACME = true;
    };

    # Paperless creates the database in hydra's local PostgreSQL; the whole
    # PostgreSQL data directory is the ZFS database dataset above.
    services.postgresqlBackup.databases = ["paperless"];
  };
}
