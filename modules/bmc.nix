{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cabmc;
  uploader = pkgs.writeShellApplication {
    name = "bmc-upload-cert";
    runtimeInputs = [
      pkgs.curl
      pkgs.coreutils
      pkgs.gnused
      pkgs.gnugrep
    ];
    text = ''
      set -eu

      if [ "$#" -ne 2 ]; then
        echo "usage: bmc-upload-cert <cert.pem> <key.pem>" >&2
        exit 2
      fi
      cert="$1"
      key="$2"
      base="https://${cfg.address}"
      user="${cfg.userName}"
      password_file="${cfg.passwordFile}"

      password="$(cat "$password_file")"
      cookie=""
      csrf=""

      # The BMC's GoAhead web server closes TLS without a clean shutdown, so
      # curl reports error 56 but still returns a valid login body. Ignore the
      # exit status and parse the body instead.
      login() {
        curl --http1.0 -k -sS -X POST "$base/rpc/WEBSES/create.asp" \
          --data-urlencode "WEBVAR_USERNAME=$user" \
          --data-urlencode "WEBVAR_PASSWORD=$password" || true
      }

      body="$(login)"
      cookie="$(printf '%s\n' "$body" | sed -nE "s/.*SESSION_COOKIE' : '([^']+)'.*/\1/p" | head -n 1)"
      csrf="$(printf '%s\n' "$body" | sed -nE "s/.*CSRF_TOKEN' : '([^']+)'.*/\1/p" | head -n 1)"
      if [ -z "$cookie" ] || [ -z "$csrf" ]; then
        echo "BMC login failed" >&2
        printf '%s\n' "$body" >&2
        exit 1
      fi

      auth_headers=(
        -H "Cookie: test=1; SessionCookie=$cookie; Username=$user; Csrf=$csrf"
        -H "X-Csrf: $csrf"
      )

      # Upload the certificate first, then the private key. The BMC validates
      # the pair only after both are in place.
      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        -F "/tmp/actualcert.pem?16384=@$cert;type=application/x-pem-file" \
        "$base/page/upload_ssl_certificate.html?name=privkeyupload" || true
      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        -F "/tmp/actualprivkey.pem?16384=@$key;type=application/x-pem-file" \
        "$base/page/upload_ssl_certificate.html?name=privkeyupload&status=uploadcomplete" || true

      validate="$(curl --http1.0 -k -sS "''${auth_headers[@]}" \
        "$base/rpc/validatesslcert.asp" || true)"
      if ! printf '%s\n' "$validate" |
        grep -qE "'CERT_VALID' : 1.*'PRIVKEY_VALID' : 1"; then
        echo "BMC rejected the uploaded certificate/key pair" >&2
        printf '%s\n' "$validate" >&2
        exit 1
      fi

      curl --http1.0 -k -sS -o /dev/null \
        "''${auth_headers[@]}" \
        "$base/rpc/restartwebserver.asp" || true

      # The webserver is briefly down while it reloads the certificate. Wait
      # for it to answer again, but do not fail the renewal if it is slow.
      i=0
      while [ "$i" -lt 60 ]; do
        if curl --http1.0 -k -sS -I "$base" >/dev/null 2>&1; then
          exit 0
        fi
        i=$((i + 1))
        sleep 2
      done
      echo "BMC webserver did not come back after certificate restart" >&2
      exit 1
    '';
  };
in {
  imports = [
  ];

  options.cabmc = {
    enable = lib.mkEnableOption "upload ACME certificates to an AMI MegaRAC BMC";

    address = lib.mkOption {
      type = lib.types.str;
      description = ''
        IP address of the BMC web interface.
      '';
    };

    certName = lib.mkOption {
      type = lib.types.str;
      description = ''
        FQDN for the ACME certificate; also used for the BMC certificate.
      '';
    };

    userName = lib.mkOption {
      type = lib.types.str;
      default = "bmc-cert";
      description = ''
        Dedicated BMC account used for certificate uploads. It must not be the
        admin `root` account.
      '';
    };

    passwordFile = lib.mkOption {
      type = lib.types.str;
      description = ''
        File containing the password of the dedicated BMC account.
      '';
    };

    dnsResolver = lib.mkOption {
      type = lib.types.str;
      default = "205.251.193.108:53";
      description = ''
        Route 53 authoritative resolver used for DNS-01.
      '';
    };

    environmentFile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Environment file with Route 53 credentials.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    security.acme.certs."${cfg.certName}" = {
      dnsResolver = cfg.dnsResolver;
      dnsProvider = "route53";
      environmentFile = cfg.environmentFile;
      webroot = null;
      postRun = ''
        ${uploader}/bin/bmc-upload-cert cert.pem key.pem
      '';
    };
  };
}
