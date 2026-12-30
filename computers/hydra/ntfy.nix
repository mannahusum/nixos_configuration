{
  config,
  lib,
  ...
}: let
  cfg = config.hydraNtfy;
in {
  options.hydraNtfy = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether ntfy should run on hydra with PostgreSQL and Keycloak-gated web UI.
      '';
    };
    domain = lib.mkOption {
      type = lib.types.str;
      default = "ntfy.catbertsen.de";
      description = ''
        Domain for the ntfy web UI, protected by oauth2-proxy/Keycloak.
      '';
    };
    apiDomain = lib.mkOption {
      type = lib.types.str;
      default = "ntfy-api.catbertsen.de";
      description = ''
        Domain for app clients, authenticated with ntfy tokens.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.ntfy-sh = {
      enable = true;
      settings = {
        base-url = "https://${cfg.domain}";
        behind-proxy = true;
        # ntfy rejects auth-file/cache-file when database-url is set. The NixOS
        # module defaults them to SQLite paths, so clear them here.
        auth-file = lib.mkForce "";
        cache-file = lib.mkForce "";
        auth-default-access = "deny-all";
        # The web UI is authenticated by oauth2-proxy; the app API uses tokens.
        enable-login = true;
        enable-signup = false;
      };
      nginx = {
        enable = true;
        port = 2586;
        virtualHost = cfg.domain;
      };
      environmentFile = config.sops.templates."ntfyEnv".path;
    };

    services.oauth2-proxy = {
      enable = true;
      provider = "keycloak-oidc";
      clientID = "ntfy";
      clientSecretFile = config.sops.secrets."ntfy/oidc_client_secret".path;
      oidcIssuerUrl = "https://keycloak.catbertsen.de/realms/catbertsen";
      redirectURL = "https://${cfg.domain}/oauth2/callback";
      httpAddress = "127.0.0.1:4180";
      reverseProxy = true;
      trustedProxyIP = ["127.0.0.1"];
      setXauthrequest = true;
      cookie = {
        secretFile = config.sops.secrets."ntfy/oauth2_cookie_secret".path;
        secure = true;
        httpOnly = true;
        domain = cfg.domain;
      };
      # Keycloak's ID token only carries preferred_username for AD users.
      email.domains = ["*"];
      extraConfig = {
        oidc-email-claim = "preferred_username";
        # oauth2-proxy rejects rd=<own host> unless the host is whitelisted.
        whitelist-domain = cfg.domain;
      };
      nginx = {
        domain = cfg.domain;
        proxy = "http://127.0.0.1:4180";
        virtualHosts."${cfg.domain}" = {};
      };
    };

    # oauth2-proxy only guards the web UI. Every request that reaches ntfy is
    # authenticated as the ntfy admin with a fixed token, so AD users see the
    # admin topic view. App clients use the API domain and their own tokens.
    services.nginx.virtualHosts.${cfg.domain} = {
      enableACME = true;
      locations."/".extraConfig = ''
        include ${config.sops.templates."ntfyUiAuth".path};
      '';
      # oauth2-proxy sends large Set-Cookie headers on the callback; nginx's
      # default 4k response header buffer rejects them with 502.
      locations."/oauth2/".extraConfig = ''
        proxy_buffer_size 16k;
        proxy_buffers 8 16k;
        proxy_busy_buffers_size 32k;
      '';
    };

    services.nginx.virtualHosts.${cfg.apiDomain} = {
      enableACME = true;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://[::1]:2586/";
        proxyWebsockets = true;
        recommendedProxySettings = true;
        extraConfig = ''
          client_max_body_size 0;
        '';
      };
    };

    caacme.domains = [cfg.domain cfg.apiDomain];

    services.postgresql = {
      ensureDatabases = ["ntfy"];
      ensureUsers = [
        {
          name = "ntfy";
          ensureDBOwnership = true;
          ensureClauses.login = true;
        }
      ];
    };

    services.postgresqlBackup.databases = ["ntfy"];

    # ntfy only speaks PostgreSQL over TCP, so the role needs a password. The
    # role and database exist after postgresql-setup, but the password is set
    # here from a runtime secret.
    systemd.services.ntfy-db-password = {
      description = "Set the ntfy PostgreSQL role password";
      wantedBy = ["multi-user.target"];
      after = ["postgresql.service" "postgresql-setup.service"];
      requires = ["postgresql-setup.service"];
      before = ["ntfy-sh.service"];
      serviceConfig = {
        Type = "oneshot";
        User = "postgres";
        EnvironmentFile = config.sops.templates."ntfyEnv".path;
      };
      script = ''
        set -o errexit -o pipefail -o nounset
        ${config.services.postgresql.package}/bin/psql -v ON_ERROR_STOP=1 \
          -d postgres -c "ALTER ROLE ntfy WITH PASSWORD '$NTFY_DB_PASSWORD'"
      '';
    };

    systemd.services.ntfy-sh = {
      after = ["postgresql.service" "postgresql-setup.service" "ntfy-db-password.service"];
      requires = ["ntfy-db-password.service"];
      # The admin user and its web UI token are provisioned declaratively from
      # NTFY_AUTH_USERS/NTFY_AUTH_TOKENS, so no runtime CLI step is needed.
    };
  };
}
