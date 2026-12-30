{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.hydraZettelrobbe;
  port = 3000;
in {
  options.hydraZettelrobbe = {
    enable = lib.mkEnableOption "Zettelrobbe, the AI document classifier for Paperless-ngx";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "zettelrobbe.catbertsen.de";
      description = "Public hostname for the Zettelrobbe web UI.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The container keeps its admin account, history and restore snapshots in
    # this dataset, so the Paperless backup cascade already covers it.
    fileSystems."/var/lib/zettelrobbe" = {
      device = "rpool/services/zettelrobbe/dataDir";
      fsType = "zfs";
      neededForBoot = true;
    };

    virtualisation.podman.enable = true;
    virtualisation.oci-containers = {
      backend = "podman";
      containers.zettelrobbe = {
        image = "docker.io/admonstrator/zettelrobbe:latest";
        autoStart = true;
        ports = ["127.0.0.1:${toString port}:${toString port}"];
        volumes = ["/var/lib/zettelrobbe:/app/data"];
        environmentFiles = [config.sops.templates."zettelrobbeEnv".path];
        # The container talks to the LAN addresses directly. Docker's bridge
        # network does not use the host's /etc/hosts, so pin Paperless and
        # athen to their LAN addresses; this avoids hairpin NAT and the AD DNS
        # gap on hydra.
        extraOptions = [
          "--add-host=paperless.catbertsen.de:192.168.10.20"
          "--add-host=keycloak.catbertsen.de:192.168.10.20"
          "--add-host=athen.windows.catbertsen.de:192.168.10.249"
        ];
      };
    };

    services.nginx.virtualHosts.${cfg.domain} = {
      enableACME = true;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}/";
        proxyWebsockets = true;
        recommendedProxySettings = true;
        # A manual analysis of a long Mietvertrag takes minutes, and the UI
        # waits on that request. nginx's default read timeout (60s) would cut
        # the connection while the model is still writing.
        extraConfig = ''
          proxy_read_timeout 1800s;
          proxy_send_timeout 1800s;
          proxy_buffering off;
        '';
      };
    };
  };
}
