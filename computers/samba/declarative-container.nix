{
  config,
  lib,
  pkgs,
  ...
}:
with lib; let
  cfg = config.caAdDcContainer;
  certName = baseNameOf cfg.certDir;
in {
  options.caAdDcContainer = {
    enable = mkEnableOption "a declarative Active Directory domain controller container";

    name = mkOption {
      type = types.str;
      example = "archon";
      description = "Container (and domain controller) name";
    };
    ipv4Address = mkOption {
      type = types.str;
      example = "192.168.10.252";
      description = "Fixed IPv4 address of the container (assumed /24)";
    };
    macAddress = mkOption {
      type = types.str;
      example = "02:1e:67:54:25:5c";
      description = "Fixed MAC address to register in the router";
    };
    gateway = mkOption {
      type = types.str;
      example = "192.168.10.1";
      description = "Router address used as the container's gateway";
    };
    dnsForwarder = mkOption {
      type = types.str;
      example = "192.168.10.1";
      description = "Upstream DNS server for non-AD lookups";
    };
    certDir = mkOption {
      type = types.str;
      example = "/var/lib/acme/archon.windows.catbertsen.de";
      description = "Host directory with the DC's acme TLS certificate";
    };
    hostBridge = mkOption {
      type = types.str;
      default = "br0";
      description = "Host bridge the container is attached to";
    };
    stateVersion = mkOption {
      type = types.str;
      default = "26.11";
      description = "stateVersion of the container's NixOS";
    };
  };

  config = mkIf cfg.enable {
    containers."${cfg.name}" = {
      # The first DC (archon) is provisioned with `samba-tool domain
      # provision`. The second DC (consul) joins the existing domain with
      # `samba-tool domain join windows.catbertsen.de DC`. Autostart will not
      # bring a working DC until that join has run.
      autoStart = true;
      privateNetwork = true;
      hostBridge = cfg.hostBridge;
      localAddress = "${cfg.ipv4Address}/24";
      localMacAddress = cfg.macAddress;

      # The TLS certificate is issued by the host's acme service.
      bindMounts.acme = {
        hostPath = cfg.certDir;
        mountPoint = cfg.certDir;
        isReadOnly = true;
      };

      config = {
        imports = [./domain-controller.nix];
        caDomainController = {
          enable = true;
          hostName = cfg.name;
          gateway = cfg.gateway;
          dnsForwarder = cfg.dnsForwarder;
          tlsCertDir = cfg.certDir;
        };
        system.stateVersion = cfg.stateVersion;
      };
    };

    # On boot the container can otherwise start before acme has issued the TLS
    # files, and Samba then fails permanently. Wait for the certificate, enforce
    # the private-key permissions, and start the container only after that.
    systemd.services = {
      "ad-dc-tls-${cfg.name}" = {
        description = "Prepare TLS files for the AD DC container ${cfg.name}";
        wantedBy = ["multi-user.target"];
        wants = ["acme-${certName}.service"];
        after = ["acme-${certName}.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        path = [pkgs.coreutils];
        script = ''
          set -eu
          dir="${cfg.certDir}"
          i=0
          while [ "$i" -lt 120 ]; do
            if [ -s "$dir/key.pem" ] && [ -s "$dir/cert.pem" ]; then
              break
            fi
            i=$((i + 1))
            sleep 1
          done
          if [ ! -s "$dir/key.pem" ] || [ ! -s "$dir/cert.pem" ]; then
            echo "missing TLS files in $dir" >&2
            exit 1
          fi
          install -o root -g root -m 600 "$dir/key.pem" "$dir/key4root.pem"
        '';
      };
      "container@${cfg.name}" = {
        wants = ["ad-dc-tls-${cfg.name}.service"];
        after = ["ad-dc-tls-${cfg.name}.service"];
      };
    };
  };
}
