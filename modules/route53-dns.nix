{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.caroute53dns;

  update = pkgs.writeShellApplication {
    name = "route53-dns-up";

    runtimeInputs = [
      pkgs.awscli2
      pkgs.coreutils
      pkgs.gawk
      pkgs.iproute2
      pkgs.jq
    ];

    text = ''
      set -eu

      fqdn="${cfg.hostname}.${cfg.domain}"

      # The LAN addresses are the records clients use inside the VPN/LAN. Skip
      # libvirt, Docker and bridge addresses so only the real uplink is updated.
      ips="$(
        ip -4 -o addr show \
          | awk '$4 ~ /^192\.168\.(178|10)\./ { sub(/\/.*/, "", $4); print $4 }' \
          | sort -u \
          | tr '\n' ' '
      )"
      if [ -z "$ips" ]; then
        echo "no LAN address is up; leaving $fqdn unchanged" >&2
        exit 0
      fi

      tmp="$(mktemp)"
      trap 'rm -f "$tmp"' EXIT

      jq -n \
        --arg name "$fqdn" \
        --arg ips "$ips" \
        --argjson ttl "${toString cfg.ttl}" \
        '{
          Changes: [{
            Action: "UPSERT",
            ResourceRecordSet: {
              Name: $name,
              Type: "A",
              TTL: $ttl,
              ResourceRecords: ($ips | split(" ") | map(select(length > 0) | { Value: . }))
            }
          }]
        }' > "$tmp"

      aws route53 change-resource-record-sets \
        --hosted-zone-id "$AWS_HOSTED_ZONE_ID" \
        --change-batch "file://$tmp"
    '';
  };
in {
  options.caroute53dns = {
    enable = lib.mkEnableOption "update this host's Route 53 A record with its LAN address";

    environmentFile = lib.mkOption {
      type = lib.types.path;
      description = ''
        systemd EnvironmentFile containing AWS_ACCESS_KEY_ID,
        AWS_SECRET_ACCESS_KEY, AWS_REGION and AWS_HOSTED_ZONE_ID.
      '';
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = config.networking.domain;
      description = "Route 53 zone domain, without a trailing dot.";
    };

    hostname = lib.mkOption {
      type = lib.types.str;
      default = config.networking.hostName;
      description = "Host name to update below the zone.";
    };

    ttl = lib.mkOption {
      type = lib.types.int;
      default = 300;
      description = "TTL of the updated A record.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.route53-dns = {
      description = "Update this host's Route 53 A record with its LAN address";
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        EnvironmentFile = cfg.environmentFile;
      };
      script = ''
        exec ${update}/bin/route53-dns-up
      '';
    };

    systemd.timers.route53-dns = {
      description = "Refresh this host's Route 53 A record";
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitActiveSec = "5min";
        Persistent = true;
      };
    };

    # NetworkManager passes "<interface> <status>". Refresh immediately when an
    # uplink comes up, so a DHCP address change does not wait for the timer.
    environment.etc."NetworkManager/dispatcher.d/60-route53-dns" = {
      mode = "0755";
      text = ''
        #!/bin/sh
        case "''${2:-}" in
          up|dhcp4-up|dhcp6-up|vpn-up)
            exec ${pkgs.systemd}/bin/systemctl --no-block start route53-dns.service
            ;;
        esac
      '';
    };
  };
}
