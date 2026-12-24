{config, lib, pkgs, ...}: {
  # noez Premium VPN in Frankfurt: dedicated public IPv4 5.230.80.185.
  # The private and preshared keys live in hydra/secrets.yaml.
  systemd.network = {
    netdevs."30-noezvpn" = {
      netdevConfig = {
        Name = "noezvpn";
        Kind = "wireguard";
        MTUBytes = 1420;
      };
      wireguardConfig = {
        PrivateKeyFile = config.sops.secrets."wireguard/noez/private".path;
      };
      wireguardPeers = [
        {
          PublicKey = "84UwZ00L8N6MalIg9Sb2LH2gi/hNXQkvrpEggdl5qSs=";
          PresharedKeyFile = config.sops.secrets."wireguard/noez/preshared".path;
          Endpoint = "5.230.80.185:51820";
          AllowedIPs = ["0.0.0.0/0" "::/0"];
          PersistentKeepalive = 25;
        }
      ];
    };

    networks."30-noezvpn" = {
      matchConfig.Name = "noezvpn";
      address = [
        "10.66.66.2/32"
        "fd42:42:42::2/128"
      ];
      # Keep the normal IPv4 default route on 192.168.10.1. Only replies and
      # new traffic sourced from the tunnel address use table 100.
      routingPolicyRules = [
        {
          From = "10.66.66.2";
          Table = 100;
          Priority = 1000;
        }
        {
          # Route only IPv4 traffic emitted by r53-ddns through the VPN.
          # IPv6 traffic keeps the normal FritzBox default route.
          User = "r53-ddns";
          Table = 100;
          Priority = 900;
        }
      ];
      routes = [
        {
          Destination = "10.66.66.1/32";
          Scope = "link";
          Table = 100;
        }
        {
          Destination = "0.0.0.0/0";
          Gateway = "10.66.66.1";
          Table = 100;
        }
      ];
    };
  };

  # WireGuard's own encrypted packets must leave via the physical LAN, not
  # through the tunnel default route. Otherwise the tunnel loops.
  systemd.services.noezvpn-endpoint-route = {
    wantedBy = ["multi-user.target"];
    after = ["network-online.target"];
    wants = ["network-online.target"];
    path = [pkgs.iproute2];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.iproute2}/bin/ip route replace 5.230.80.185/32 via 192.168.10.1 dev enp2s0 metric 50";
    };
  };

  # systemd-networkd needs a resolvable UID for the r53-ddns policy rule.
  # DynamicUser would not be present at networkd's rule parsing time.
  users.users.r53-ddns = {
    isSystemUser = true;
    uid = 930;
    group = "r53-ddns";
  };
  users.groups.r53-ddns = {
    gid = 930;
  };
  systemd.services.r53-ddns.serviceConfig = {
    DynamicUser = lib.mkForce false;
    User = "r53-ddns";
  };
}
