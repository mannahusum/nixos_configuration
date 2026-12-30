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
        # Digital Paper sync writes new music files under Singen/<tag>/; let
        # Paperless create/use those folder names as tags.
        PAPERLESS_CONSUMER_SUBDIRS_AS_TAGS = true;
        # Digital Paper sync stages Singen/<tag>/<file> below the consume root;
        # the watcher must recurse into those subdirectories.
        PAPERLESS_CONSUMER_RECURSIVE = true;
        # Name the stored files by what they are, so they stay findable even
        # when the web UI is down. Paperless renders this at ingestion, so the
        # missing correspondent/type folders collapse (REMOVE_NONE below); the
        # hourly document_renamer moves them once Zettelrobbe has classified.
        PAPERLESS_FILENAME_FORMAT = "{{ created_year }}/{{ correspondent }}/{{ document_type }}/{{ title }}";
        PAPERLESS_FILENAME_FORMAT_REMOVE_NONE = true;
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

    # Paperless names a file when it is consumed, before Zettelrobbe has set
    # the correspondent and document type. Rename on a timer so the stored
    # names catch up with the classification without needing the web UI.
    systemd.services.paperless-renamer = {
      description = "Rename Paperless documents to their classified names";
      wants = ["paperless-web.service"];
      after = ["paperless-web.service"];
      requires = ["paperless-web.service"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${config.services.paperless.manage}/bin/paperless-manage document_renamer";
      };
    };

    systemd.timers.paperless-renamer = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "hourly";
        Persistent = true;
      };
    };

    # The mobile clients authenticate against Paperless with username/password
    # and POST /api/token/. Federated SSO users have no local password, so give
    # Christian's account one from sops. This keeps the app working while the
    # browser keeps using SSO.
    systemd.services.paperless-app-password = {
      description = "Set Christian's Paperless password for mobile clients";
      wantedBy = ["multi-user.target"];
      wants = ["paperless-web.service"];
      after = ["paperless-web.service"];
      serviceConfig = {
        Type = "oneshot";
        User = "paperless";
        Group = "paperless";
        RemainAfterExit = true;
      };
      script = ''
        export PP_APP_PASSWORD="$(cat ${config.sops.secrets."paperless/app_password".path})"
        ${config.services.paperless.manage}/bin/paperless-manage shell -c '
        import os
        from django.contrib.auth import get_user_model
        User = get_user_model()
        try:
            user = User.objects.get(username="christian")
        except User.DoesNotExist:
            print("christian has not signed in through SSO yet; skipping")
        else:
            user.set_password(os.environ["PP_APP_PASSWORD"])
            user.save()
            print("set app password for", user.username)
        '
      '';
    };

    # The Keycloak client secret is injected into allauth's provider config.
    # The JSON is built by Nix so quoting stays correct.
    sops.templates."paperlessOidcEnv" = {
      content = ''
        # Single quotes keep the JSON quotes when paperless-manage sources the
        # file with the shell; systemd strips the outer quotes for its own use.
        PAPERLESS_SOCIALACCOUNT_PROVIDERS='${builtins.toJSON {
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
        }}'
        PAPERLESS_SOCIAL_AUTO_SIGNUP=true
        PAPERLESS_SOCIALACCOUNT_ALLOW_SIGNUPS=true
        PAPERLESS_DISABLE_REGULAR_LOGIN=true
        PAPERLESS_REDIRECT_LOGIN_TO_SSO=true
        PAPERLESS_LOGOUT_REDIRECT_URL=https://keycloak.catbertsen.de/realms/catbertsen/protocol/openid-connect/logout
      '';
      # paperless-manage sources it as the paperless user (the renamer), so
      # the file has to be readable by that account, not just by root.
      owner = "paperless";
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
