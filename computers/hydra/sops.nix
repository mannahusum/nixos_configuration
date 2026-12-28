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
      "zettelrobbe/admin_password" = {
        owner = "root";
        group = "root";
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
    templates."xandikosBasicAuth" = {
      content = ''
        ${config.sops.placeholder."xandikos/user"}:${config.sops.placeholder."xandikos/hashed"}
      '';
      owner = "nginx";
    };
  };
})
