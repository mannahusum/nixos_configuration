{
  config,
  lib,
  ...
}:
with lib; let
  cfg = config.caAdDcContainer;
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
      # TODO: Samba's AD database is not provisioned yet. A fresh DC needs
      # `samba-tool domain provision` (archon, the first DC) and a domain join
      # for consul (the second DC in the same domain). Autostart will not bring
      # a working DC until that is done.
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
  };
}
