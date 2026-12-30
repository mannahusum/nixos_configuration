({config, ...}: {
  config.sops = {
    defaultSopsFile = ./secrets.yaml;
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    secrets = {
      "secureboot/GUID" = {
        path = "/etc/secureboot/GUID";
      };
      "secureboot/db/public" = {
        path = "/etc/secureboot/keys/db/db.pem";
      };
      "secureboot/db/private" = {
        path = "/etc/secureboot/keys/db/db.key";
      };
      "secureboot/KEK/public" = {
        path = "/etc/secureboot/keys/KEK/KEK.pem";
      };
      "secureboot/KEK/private" = {
        path = "/etc/secureboot/keys/KEK/KEK.key";
      };
      "secureboot/PK/public" = {
        path = "/etc/secureboot/keys/PK/PK.pem";
      };
      "secureboot/PK/private" = {
        path = "/etc/secureboot/keys/PK/PK.key";
      };
      "aws/key" = {};
      "aws/secret" = {};
      "aws/hosted_zone/catbertsen.de" = {};
      "xandikos/user" = {};
      "xandikos/password" = {};
      "xandikos/hashed" = {};
      "mailserver/user" = {};
      "mailserver/token" = {};
      "wireguard/noez/private" = {
        owner = "root";
        group = "systemd-network";
        mode = "0640";
      };
      "wireguard/noez/preshared" = {
        owner = "root";
        group = "systemd-network";
        mode = "0640";
      };
      "windows/administrator" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "keycloak/db_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "keycloak/admin_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "keycloak/ad_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "keycloak/keytab" = {
        owner = "root";
        group = "root";
        mode = "0400";
        restartUnits = ["keycloak.service"];
      };
      "paperless/admin_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      # Shared secret between the Keycloak Paperless client and Paperless's
      # allauth OpenID Connect provider. Keycloak's postStart reads it.
      "paperless/oidc_client_secret" = {
        owner = "keycloak";
        group = "keycloak";
        mode = "0400";
        restartUnits = ["keycloak.service"];
      };
      "paperless/api_token" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      # The Android client posts username/password to /api/token/; SSO users
      # have no local password, so this one is provisioned for Christian.
      "paperless/app_password" = {
        owner = "paperless";
        group = "paperless";
        mode = "0400";
      };
      "zettelrobbe/admin_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/db_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/admin_password" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      # The server provisions the admin user declaratively from its bcrypt hash;
      # ntfy's auth-tokens then accept the provisioned admin.
      "ntfy/admin_password_hashed" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/admin_token" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      # Keycloak's postStart reads it as the keycloak user, like the Paperless
      # client secret.
      "ntfy/oidc_client_secret" = {
        owner = "keycloak";
        group = "keycloak";
        mode = "0400";
      };
      "ntfy/oauth2_cookie_secret" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/arm_password_hashed" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/arm_alexandria_token" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "ntfy/arm_ulpia_token" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      # Keycloak's postStart reads it as the keycloak user, like the Paperless
      # and ntfy client secrets.
      "zettelrobbe/oidc_client_secret" = {
        owner = "keycloak";
        group = "keycloak";
        mode = "0400";
      };
      "zettelrobbe/jwt_secret" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
      "zettelrobbe/api_key" = {
        owner = "root";
        group = "root";
        mode = "0400";
      };
    };
    # Zettelrobbe's runtime configuration. The AI is the local Xolotl server on
    # athen; Paperless is reached over the LAN nginx so the container does not
    # need hairpin NAT. The setup wizard only needs the admin password.
    templates."zettelrobbeEnv" = {
      content = ''
        PAPERLESS_API_URL=https://paperless.catbertsen.de
        PAPERLESS_API_TOKEN=${config.sops.placeholder."paperless/api_token"}
        PAPERLESS_PUBLIC_URL=https://paperless.catbertsen.de
        # The classifier runs on alexandria's Ollama: a 12B model that fits in
        # VRAM, 32k context, and a request cap that leaves a long Mietvertrag
        # room without overflowing the window.
        AI_PROVIDER=ollama
        OLLAMA_API_URL=http://192.168.10.251:11434
        OLLAMA_MODEL=mistral-nemo:12b
        TOKEN_LIMIT=32768
        JWT_SECRET=${config.sops.placeholder."zettelrobbe/jwt_secret"}
        API_KEY=${config.sops.placeholder."zettelrobbe/api_key"}
        PUID=1000
        PGID=1000
        PAPERLESS_AI_PORT=3000
        ALLOW_REMOTE_SETUP=yes
        UPDATE_CHECK_ENABLED=no
        # SSO through the Keycloak realm, which federates the Samba AD domain.
        # The Keycloak client maps each AD user's UPN into the email claim; only
        # Christian's UPN therefore signs in as the single administrator account.
        OIDC_ENABLED=yes
        OIDC_ISSUER_URL=https://keycloak.catbertsen.de/realms/catbertsen
        OIDC_CLIENT_ID=zettelrobbe
        OIDC_CLIENT_SECRET=${config.sops.placeholder."zettelrobbe/oidc_client_secret"}
        OIDC_REDIRECT_URI=https://zettelrobbe.catbertsen.de/auth/oidc/callback
        OIDC_ADMIN_EMAIL=christian@windows.catbertsen.de
        OIDC_ALLOW_UNVERIFIED_EMAIL=yes
        OIDC_BUTTON_TEXT=Anmelden per Keycloak/AD
        TRUST_PROXY=1
        SYSTEM_PROMPT=Classify German household correspondence and music material for Christian's household. For correspondence the correspondent is the sender institution, never Christian; for music the correspondent is the composer, teacher or ensemble, never Christian. Use a short descriptive title in German. Pick a document type and tags from the lists below whenever one matches; otherwise propose a sensible name. Music scores get the tag Musik and one of Gesangunterricht, Noten or Notizen; handwritten annotation layers are changes to a Noten document, not new music. Available tags: %RESTRICTED_TAGS%. Available document types: %RESTRICTED_DOCUMENT_TYPES%.
        RESTRICT_TO_EXISTING_DOCUMENT_TYPES=yes
        RESTRICT_TO_EXISTING_TAGS=yes
        ADD_AI_PROCESSED_TAG=yes
        REMOVE_INBOX_TAGS_AFTER_PROCESSING=yes
      '';
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = ["podman-zettelrobbe.service"];
    };
    templates."route53Credentials" = {
      content = ''
        AWS_ACCESS_KEY_ID="${config.sops.placeholder."aws/key"}"
        AWS_SECRET_ACCESS_KEY="${config.sops.placeholder."aws/secret"}"
        AWS_REGION=us-east-1
        AWS_HOSTED_ZONE_ID="${config.sops.placeholder."aws/hosted_zone/catbertsen.de"}"
      '';
      owner = "acme";
    };
    # ntfy's server and CLI read PostgreSQL credentials and the admin password
    # from this runtime file. The token is declarative so the web UI proxy can
    # inject it without ever putting a secret in the Nix store.
    templates."ntfyEnv" = {
      content = ''
        NTFY_DATABASE_URL=postgres://ntfy:${config.sops.placeholder."ntfy/db_password"}@127.0.0.1:5432/ntfy?sslmode=disable
        NTFY_DB_PASSWORD=${config.sops.placeholder."ntfy/db_password"}
        # ARM publishes progress to the arm topic only. Each encoding host gets
        # its own token, so a token can be withdrawn per host independently.
        NTFY_AUTH_USERS=admin:${config.sops.placeholder."ntfy/admin_password_hashed"}:admin,arm:${config.sops.placeholder."ntfy/arm_password_hashed"}:user
        NTFY_AUTH_TOKENS=admin:${config.sops.placeholder."ntfy/admin_token"}:Web-UI,arm:${config.sops.placeholder."ntfy/arm_alexandria_token"}:alexandria,arm:${config.sops.placeholder."ntfy/arm_ulpia_token"}:ulpia
        NTFY_AUTH_ACCESS=arm:arm:write-only
      '';
      owner = "root";
      group = "root";
      mode = "0400";
      restartUnits = [
        "ntfy-sh.service"
        "ntfy-db-password.service"
        "oauth2-proxy.service"
      ];
    };
    # Included inside nginx's ntfy web UI location. nginx parses it as root, so
    # the 0400 file is fine; the token never lands in the Nix store.
    # nginx's pre-start config test runs as the nginx user, so the file has to
    # be readable by that account.
    templates."ntfyUiAuth" = {
      content = ''
        proxy_set_header Authorization "Bearer ${config.sops.placeholder."ntfy/admin_token"}";
      '';
      owner = "nginx";
      group = "nginx";
      mode = "0400";
      restartUnits = ["nginx.service"];
    };
    templates."xandikosBasicAuth" = {
      content = ''
        ${config.sops.placeholder."xandikos/user"}:${config.sops.placeholder."xandikos/hashed"}
      '';
      owner = "nginx";
    };
  };
})
