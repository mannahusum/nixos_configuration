{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.hydraKeycloak;
  realm = "catbertsen";
  keycloakDomain = "keycloak.catbertsen.de";
  adRealm = "WINDOWS.CATBERTSEN.DE";
  keytab = "/run/keycloak/keytab";
  krb5Conf = pkgs.writeText "keycloak-krb5.conf" ''
    [libdefaults]
      default_realm = ${adRealm}
      dns_lookup_realm = false
      dns_lookup_kdc = true
      default_keytab_name = FILE:${keytab}
      default_ccache_name = FILE:/tmp/krb5cc_%{uid}
      # Use the HTTP service name from the URL instead of reverse-resolving a
      # CNAME target (which would turn keycloak.* into HTTP/hydra).
      dns_canonicalize_hostname = false

    [realms]
      ${adRealm} = {
        kdc = 192.168.10.252
        kdc = 192.168.178.252
        admin_server = 192.168.10.252
      }

    [domain_realm]
      .catbertsen.de = ${adRealm}
      catbertsen.de = ${adRealm}
      ${keycloakDomain} = ${adRealm}
  '';
in {
  options.hydraKeycloak = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether Keycloak should run on hydra with AD LDAP and Kerberos auth.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # The NixOS Keycloak module normally uses a DynamicUser, which cannot own
    # sops templates and credentials before the service starts. Use a static
    # service account so the realm file and bootstrap password are readable.
    users = {
      users.keycloak = {
        isSystemUser = true;
        group = "keycloak";
        home = "/var/empty";
        createHome = false;
      };
      groups.keycloak = {};
    };

    services.keycloak = {
      enable = true;
      database = {
        type = "postgresql";
        createLocally = true;
        passwordFile = config.sops.secrets."keycloak/db_password".path;
      };
      settings = {
        http-enabled = true;
        http-host = "127.0.0.1";
        http-port = 8080;
        hostname = keycloakDomain;
        hostname-strict = true;
        proxy-headers = "xforwarded";
      };
      realmFiles = [
        config.sops.templates."keycloakRealm".path
      ];
    };

    systemd.services.keycloak = {
      environment.JAVA_OPTS_APPEND = "-Djava.security.krb5.conf=/run/keycloak/krb5.conf";
      path = [pkgs.jq];
      serviceConfig = {
        DynamicUser = lib.mkForce false;
        EnvironmentFile = config.sops.templates."keycloakEnv".path;
        LoadCredential = [
          "keytab:${config.sops.secrets."keycloak/keytab".path}"
        ];
      };
      preStart = ''
        set -o errexit -o pipefail -o nounset
        ${pkgs.coreutils}/bin/base64 -d "$CREDENTIALS_DIRECTORY/keytab" > /run/keycloak/keytab
        chmod 0400 /run/keycloak/keytab
        install -m 0400 ${krb5Conf} /run/keycloak/krb5.conf
        # RuntimeDirectory is recreated on every start; point --import-realm at
        # the rendered realm file so it is present even after a service restart.
        install -d -m 0755 /run/keycloak/data/import
        ln -sfn ${config.sops.templates."keycloakRealm".path} /run/keycloak/data/import/keycloakRealm.json
      '';
      postStart = ''
        set -o errexit -o pipefail -o nounset
        export HOME=/run/keycloak
        kcadm="${config.services.keycloak.package}/bin/kcadm.sh"
        kconfig=/run/keycloak/kcadm.config
        if ! "$kcadm" config credentials --config "$kconfig" \
          --server http://127.0.0.1:8080 \
          --realm master \
          --user admin \
          --password "$KC_BOOTSTRAP_ADMIN_PASSWORD"; then
          # An admin password may have been changed after bootstrap; Kerberos
          # stays configured in the database, so do not fail the service.
          echo "warning: could not update Kerberos requirement; admin login failed" >&2
          exit 0
        fi
        # Keycloak's realm import cannot create authentication flows in 26.8;
        # It expects the first broker login flow to exist already. Enable the
        # built-in Kerberos/SPNEGO execution as an alternative instead, so the
        # password forms flow remains the fallback.
        exec_id="$("$kcadm" get --config "$kconfig" authentication/flows/browser/executions \
          -r catbertsen --format json | ${pkgs.jq}/bin/jq -r \
          '.[] | select(.providerId == "auth-spnego") | .id')"
        # -s id=... is broken by kcadm's JSON template parsing, so send the
        # representation as a raw body.
        "$kcadm" update --config "$kconfig" "authentication/flows/browser/executions" \
          -r catbertsen \
          -b "{\"id\":\"$exec_id\",\"requirement\":\"ALTERNATIVE\"}"

        # Christian is federated from AD on first login. Give him full realm
        # administration rights for the catbertsen realm admin console.
        if "$kcadm" get users --config "$kconfig" -r catbertsen \
          -q username=christian >/dev/null; then
          "$kcadm" add-roles --config "$kconfig" -r catbertsen \
            --uusername christian \
            --cclientid realm-management \
            --rolename realm-admin
        fi

        # Paperless logs in through this realm via OpenID Connect. The client
        # is created idempotently because the realm already exists in the
        # database, so realm import alone would not add it.
        oidc_secret="$(cat "${config.sops.secrets."paperless/oidc_client_secret".path}")"
        oidc_client_json="$("${pkgs.jq}/bin/jq" -n --arg secret "$oidc_secret" '
          {
            clientId: "paperless",
            name: "Paperless-ngx",
            description: "Paperless-ngx OpenID Connect login",
            enabled: true,
            protocol: "openid-connect",
            publicClient: false,
            clientAuthenticatorType: "client-secret",
            secret: $secret,
            standardFlowEnabled: true,
            implicitFlowEnabled: false,
            directAccessGrantsEnabled: false,
            serviceAccountsEnabled: false,
            redirectUris: ["https://paperless.catbertsen.de/accounts/oidc/keycloak/login/callback/"],
            webOrigins: ["https://paperless.catbertsen.de"],
            rootUrl: "https://paperless.catbertsen.de/",
            baseUrl: "/",
            attributes: {
              "pkce.code.challenge.method": "S256"
            }
          }')"
        oidc_client_id="$("$kcadm" get clients --config "$kconfig" -r catbertsen \
          --format json | ${pkgs.jq}/bin/jq -r \
          '.[] | select(.clientId == "paperless") | .id')"
        if [ -n "$oidc_client_id" ]; then
          "$kcadm" update "clients/$oidc_client_id" --config "$kconfig" \
            -r catbertsen -b "$oidc_client_json"
        else
          "$kcadm" create clients --config "$kconfig" -r catbertsen \
            -b "$oidc_client_json"
        fi

        # The ntfy web UI logs in through oauth2-proxy. The proxy client is
        # created idempotently for the same reason as the Paperless client.
        ntfy_secret="$(cat "${config.sops.secrets."ntfy/oidc_client_secret".path}")"
        ntfy_client_json="$("${pkgs.jq}/bin/jq" -n --arg secret "$ntfy_secret" '
          {
            clientId: "ntfy",
            name: "ntfy web UI",
            description: "ntfy web UI login through oauth2-proxy",
            enabled: true,
            protocol: "openid-connect",
            publicClient: false,
            clientAuthenticatorType: "client-secret",
            secret: $secret,
            standardFlowEnabled: true,
            implicitFlowEnabled: false,
            directAccessGrantsEnabled: false,
            serviceAccountsEnabled: false,
            redirectUris: ["https://ntfy.catbertsen.de/oauth2/callback"],
            webOrigins: ["https://ntfy.catbertsen.de"],
            rootUrl: "https://ntfy.catbertsen.de/",
            baseUrl: "/",
            # oauth2-proxy 7.15 does not send PKCE; requiring it would reject login.
            attributes: {}
          }')"
        # Recreate rather than update: a client that once carried the PKCE
        # requirement keeps enforcing it, and kcadm cannot clear an attribute.
        ntfy_client_id="$("$kcadm" get clients --config "$kconfig" -r catbertsen \
          --format json | ${pkgs.jq}/bin/jq -r \
          '.[] | select(.clientId == "ntfy") | .id')"
        if [ -n "$ntfy_client_id" ]; then
          "$kcadm" delete "clients/$ntfy_client_id" --config "$kconfig" \
            -r catbertsen
        fi
        "$kcadm" create clients --config "$kconfig" -r catbertsen \
          -b "$ntfy_client_json"

        # Zettelrobbe signs in through the same realm. Its one admin account is
        # selected by the email claim; map the AD UPN so each identity gets its
        # own address rather than an absent (empty) mail attribute.
        zettelrobbe_secret="$(cat "${config.sops.secrets."zettelrobbe/oidc_client_secret".path}")"
        zettelrobbe_client_json="$("${pkgs.jq}/bin/jq" -n --arg secret "$zettelrobbe_secret" '
          {
            clientId: "zettelrobbe",
            name: "Zettelrobbe",
            enabled: true,
            protocol: "openid-connect",
            publicClient: false,
            clientAuthenticatorType: "client-secret",
            secret: $secret,
            standardFlowEnabled: true,
            implicitFlowEnabled: false,
            directAccessGrantsEnabled: false,
            serviceAccountsEnabled: false,
            redirectUris: ["https://zettelrobbe.catbertsen.de/auth/oidc/callback"],
            webOrigins: ["https://zettelrobbe.catbertsen.de"],
            rootUrl: "https://zettelrobbe.catbertsen.de/",
            baseUrl: "/",
            attributes: {
              "pkce.code.challenge.method": "S256"
            },
            protocolMappers: [
              {
                name: "email from AD UPN",
                protocol: "openid-connect",
                protocolMapper: "oidc-usermodel-attribute-mapper",
                config: {
                  "claim.name": "email",
                  "user.attribute": "KERBEROS_PRINCIPAL",
                  "access.token.claim": "true",
                  "id.token.claim": "true",
                  "userinfo.token.claim": "true",
                  "jsonType.label": "String"
                }
              }
            ]
          }')"
        zettelrobbe_client_id="$("$kcadm" get clients --config "$kconfig" -r catbertsen \
          --format json | ${pkgs.jq}/bin/jq -r \
          '.[] | select(.clientId == "zettelrobbe") | .id')"
        if [ -n "$zettelrobbe_client_id" ]; then
          "$kcadm" update "clients/$zettelrobbe_client_id" --config "$kconfig" \
            -r catbertsen -b "$zettelrobbe_client_json"
        else
          "$kcadm" create clients --config "$kconfig" -r catbertsen \
            -b "$zettelrobbe_client_json"
        fi
      '';
    };

    # The local PostgreSQL database belongs to Keycloak's own application data.
    services.postgresqlBackup.databases = ["keycloak"];

    services.nginx.virtualHosts.${keycloakDomain} = {
      enableACME = true;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:8080/";
        proxyWebsockets = true;
        recommendedProxySettings = true;
      };
    };

    # The LDAP provider is configured as code so the realm is reproducible. The
    # password is substituted from sops into a root-readable runtime template.
    sops.templates."keycloakEnv" = {
      content = ''
        KC_BOOTSTRAP_ADMIN_USERNAME=admin
        KC_BOOTSTRAP_ADMIN_PASSWORD=${config.sops.placeholder."keycloak/admin_password"}
      '';
      owner = "keycloak";
      group = "keycloak";
      mode = "0400";
      restartUnits = ["keycloak.service"];
    };

    sops.templates."keycloakRealm" = {
      content = builtins.toJSON {
        realm = realm;
        enabled = true;
        registrationAllowed = false;
        loginWithEmailAllowed = true;
        duplicateEmailsAllowed = false;
        resetPasswordAllowed = false;
        editUsernameAllowed = false;
        bruteForceProtected = true;
        sslRequired = "external";
        components."org.keycloak.storage.UserStorageProvider" = [
          {
            id = "ad-ldap";
            name = "Active Directory";
            providerId = "ldap";
            subComponents."org.keycloak.storage.ldap.mappers.LDAPStorageMapper" = [
              {
                id = "username";
                name = "username";
                providerId = "user-attribute-ldap-mapper";
                subComponents = {};
                config = {
                  "ldap.attribute" = ["sAMAccountName"];
                  "is.mandatory.in.ldap" = ["true"];
                  "read.only" = ["true"];
                  "always.read.value.from.ldap" = ["true"];
                  "user.model.attribute" = ["username"];
                };
              }
              {
                id = "first name";
                name = "first name";
                providerId = "user-attribute-ldap-mapper";
                subComponents = {};
                config = {
                  "ldap.attribute" = ["givenName"];
                  "is.mandatory.in.ldap" = ["false"];
                  "read.only" = ["true"];
                  "always.read.value.from.ldap" = ["true"];
                  "user.model.attribute" = ["firstName"];
                };
              }
              {
                id = "last name";
                name = "last name";
                providerId = "user-attribute-ldap-mapper";
                subComponents = {};
                config = {
                  "ldap.attribute" = ["sn"];
                  "is.mandatory.in.ldap" = ["true"];
                  "read.only" = ["true"];
                  "always.read.value.from.ldap" = ["true"];
                  "user.model.attribute" = ["lastName"];
                };
              }
              {
                id = "email";
                name = "email";
                providerId = "user-attribute-ldap-mapper";
                subComponents = {};
                config = {
                  "ldap.attribute" = ["mail"];
                  "is.mandatory.in.ldap" = ["false"];
                  "read.only" = ["true"];
                  "always.read.value.from.ldap" = ["false"];
                  "user.model.attribute" = ["email"];
                };
              }
              {
                id = "msad-account-controls";
                name = "MSAD account controls";
                providerId = "msad-user-account-control-mapper";
                subComponents = {};
                config = {
                  "always.read.enabled.value.from.ldap" = ["true"];
                };
              }
            ];
            config = {
              enabled = ["true"];
              priority = ["0"];
              connectionUrl = ["ldaps://archon.windows.catbertsen.de"];
              usersDn = ["CN=Users,DC=windows,DC=catbertsen,DC=de"];
              bindDn = ["CN=keycloak,CN=Users,DC=windows,DC=catbertsen,DC=de"];
              bindCredential = [config.sops.placeholder."keycloak/ad_password"];
              authType = ["simple"];
              vendor = ["ad"];
              usernameLDAPAttribute = ["sAMAccountName"];
              uuidLDAPAttribute = ["objectGUID"];
              userObjectClasses = ["person, organizationalPerson, user"];
              rdnLDAPAttribute = ["cn"];
              editMode = ["READ_ONLY"];
              importEnabled = ["true"];
              syncRegistrations = ["true"];
              useKerberosForPasswordAuthentication = ["false"];
              allowKerberosAuthentication = ["true"];
              kerberosRealm = [adRealm];
              serverPrincipal = ["HTTP/${keycloakDomain}@${adRealm}"];
              keyTab = [keytab];
              # Active Directory stores the UPN of each account, which maps the
              # Kerberos principal back to the correct LDAP user.
              krbPrincipalAttribute = ["userPrincipalName"];
              useTruststoreSpi = ["always"];
              pagination = ["false"];
              connectionPooling = ["true"];
              searchScope = ["2"];
              cachePolicy = ["DEFAULT"];
              trustEmail = ["false"];
              validatePasswordPolicy = ["false"];
            };
          }
        ];
      };
      owner = "keycloak";
      group = "keycloak";
      mode = "0400";
      restartUnits = ["keycloak.service"];
    };
  };
}
