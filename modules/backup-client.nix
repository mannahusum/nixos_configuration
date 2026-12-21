{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cabackupclient;
  networkCheck = pkgs.writeShellApplication {
    name = "syncoid-network-check";
    runtimeInputs = with pkgs; [
      iproute2
      ipcalc
      gawk
      coreutils
    ];
    text = ''
      if [ "$#" -eq 0 ]; then
        exit 0
      fi

      mapfile -t addresses < <(
        { ip -o -4 addr show scope global; ip -o -6 addr show scope global; } \
          | awk '{print $4}' | cut -d/ -f1
      )

      for address in "''${addresses[@]}"; do
        for network in "$@"; do
          if ipcalc --subnet-of="$network" "$address" >/dev/null 2>&1; then
            exit 0
          fi
        done
      done

      exit 1
    '';
  };
in {
  imports = [
  ];

  options.cabackupclient = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this computer should backup itself to somewhere
      '';
    };
    serverAddress = lib.mkOption {
      type = lib.types.str;
      default = "alexandria.local";
      description = ''
        Server to push the backups to
      '';
    };
    serverHostkey = lib.mkOption {
      type = lib.types.path;
      default = ../computers/alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      description = ''
        SSH HostKey of the backup server
      '';
    };
    remoteUser = lib.mkOption {
      type = lib.types.str;
      default = "${config.networking.hostName}-backup";
      description = ''
        Username for backup on the server
      '';
    };
    remotePath = lib.mkOption {
      type = lib.types.str;
      default = "tank/backup/${config.networking.hostName}";
    };
    dataSets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = ["tank/media"];
      description = ''
        List of zfs paths to backup
      '';
    };
    networks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["192.168.10.0/24"];
      description = ''
        Only run syncoid when one of the host's global IP addresses is inside
        one of these networks (CIDR). Empty means run wherever the host is.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      rsync
    ];
    # The syncoid key is shared fleet-wide; every client host repeats these
    # declarations, so they live here next to the service that uses them.
    sops.secrets = {
      "syncoid/public" = {
        owner = config.services.syncoid.user;
        mode = "0444";
      };
      "syncoid/private" = {
        owner = config.services.syncoid.user;
        mode = "0400";
      };
    };
    services = {
      openssh.knownHosts."${cfg.serverAddress}".publicKey = builtins.readFile cfg.serverHostkey;
      sanoid = {
        enable = true;
        templates.production = {
          # Keep enough history to bridge outages of up to six months. Daily
          # snapshots are short-lived, monthly snapshots cover the outage window,
          # and two yearly snapshots leave an older state available as well.
          yearly = 2;
          monthly = 6;
          hourly = 12;
          daily = 7;
          autosnap = true;
          autoprune = true;
          script_timeout = 0; # infinite
        };
        datasets =
          lib.lists.foldl (
            left: right:
              left
              // {
                "${right}" = {
                  use_template = ["production"];
                  recursive = true;
                };
              }
          ) {}
          cfg.dataSets;
      };
      syncoid =
        {
          enable = true;
          sshKey = config.sops.secrets."syncoid/private".path;
          # Let syncoid create and rotate its own syncoid_* sync snapshots.
          # Those snapshots survive sanoid pruning on both sides and always give
          # the next run a common incremental base, even after a long outage.
          commands =
            lib.lists.foldl (
              left: right:
                left
                // {
                  "${right}" = {
                    target = "${cfg.remoteUser}@${cfg.serverAddress}:${cfg.remotePath}/${right}";
                    recursive = true;
                  };
                }
            ) {}
            cfg.dataSets;
        }
        // lib.optionalAttrs (cfg.networks != []) {
          service.serviceConfig.ExecCondition = "${networkCheck}/bin/syncoid-network-check ${lib.escapeShellArgs cfg.networks}";
          # ip(8) reads addresses over netlink inside the syncoid sandbox.
          service.serviceConfig.RestrictAddressFamilies = ["AF_NETLINK"];
          # ExecCondition must run before the unit's RootDirectory is set up.
          service.serviceConfig.RootDirectoryStartOnly = lib.mkForce false;
        };
    };
  };
}
