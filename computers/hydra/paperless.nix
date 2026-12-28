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
    # The SMB drop folder is its own dataset so it can be exported and tuned
    # independently from the Paperless data dataset.
    fileSystems."/var/lib/paperless/consume" = {
      device = "rpool/services/paperless/consume";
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
      environmentFile = config.sops.templates."paperlessOidcEnv".path;
      settings = {
        PAPERLESS_URL = "https://${cfg.domain}";
        # The household correspondence is German. Tesseract's default (eng)
        # mangles umlauts, dates and the Mietvertrag vocabulary; deu first and
        # eng as the fallback keeps names and numbers readable.
        PAPERLESS_OCR_LANGUAGE = "deu+eng";
        # OCR only where the scan has no text layer, which is every scan.
        PAPERLESS_OCR_MODE = "auto";
        # OpenID Connect is provided by django-allauth, which Paperless does not
        # enable by default.
        PAPERLESS_APPS = "allauth.socialaccount.providers.openid_connect";
      };
    };

    services.nginx.virtualHosts.${cfg.domain} = {
      enableACME = true;
    };

    # Paperless creates the database in hydra's local PostgreSQL; the whole
    # PostgreSQL data directory is the ZFS database dataset above.
    services.postgresqlBackup.databases = ["paperless"];

    # The Keycloak client secret is injected into allauth's provider config.
    # The JSON is built by Nix so quoting stays correct.
    sops.templates."paperlessOidcEnv" = {
      content = ''
        PAPERLESS_SOCIALACCOUNT_PROVIDERS=${builtins.toJSON {
          openid_connect = {
            OAUTH_PKCE_ENABLED = true;
            APPS = [
              {
                provider_id = "keycloak";
                name = "Keycloak";
                client_id = "paperless";
                secret = config.sops.placeholder."paperless/oidc_client_secret";
                settings = {
                  server_url = "https://keycloak.catbertsen.de/realms/catbertsen";
                  fetch_userinfo = true;
                };
              }
            ];
            SCOPE = ["openid" "profile" "email"];
          };
        }}
        PAPERLESS_SOCIAL_AUTO_SIGNUP=true
        PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=true
        PAPERLESS_DISABLE_REGULAR_LOGIN=true
        PAPERLESS_REDIRECT_LOGIN_TO_SSO=true
        PAPERLESS_LOGOUT_REDIRECT_URL=https://keycloak.catbertsen.de/realms/catbertsen/protocol/openid-connect/logout
      '';
      owner = "root";
      group = "paperless";
      mode = "0400";
      restartUnits = [
        "paperless-web.service"
        "paperless-scheduler.service"
        "paperless-consumer.service"
        "paperless-task-queue.service"
      ];
    };
  };
}
