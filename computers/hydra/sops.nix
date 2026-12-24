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
