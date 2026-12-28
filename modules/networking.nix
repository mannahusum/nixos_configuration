{
  config,
  lib,
  ...
}: let
  cfg = config.canetworking;
in {
  imports = [
  ];

  options.canetworking = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable network discovery and DNS resolution on this computer
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      avahi = {
        enable = true;
        nssmdns4 = false;
        nssmdns6 = false;
        openFirewall = true;
        settings = {
          publish = {
            disable-publishing = false;
            disable-user-service-publishing = false;
            publish-workstation = true;
            publish-hinfo = true;
            publish-addresses = true;
          };
          server.use-ipv6 = true;
        };
      };
      resolved = {
        enable = true;
        settings.Resolve = {
          DNSStubListenerExtra = "[::1]:53";
          DNSOverTLS = "true";
          DNSSEC = "true";
          Domains = ["~."];
          FallbackDNS = ["1.1.1.1#one.one.one.one.one" "1.0.0.1#one.one.one.one"];
          LLMNR = "true";
          MulticastDNS = "resolve";
        };
      };
    };

    networking = {
      enableIPv6 = true;
      tempAddresses = "disabled";
      nameservers = ["1.1.1.1#one.one.one.one" "1.0.0.1#one.one.one.one"];
      useHostResolvConf = lib.mkForce false;
      # Both AD DCs are static: DNS SRV round-robin cannot be relied on when
      # the 192.168.178.0/24 ↔ 192.168.10.0/24 VPN route is absent.
      extraHosts = lib.mkBefore ''
        192.168.10.252 archon.windows.catbertsen.de archon
        192.168.178.252 consul.windows.catbertsen.de consul
        192.168.10.251 alexandria.windows.catbertsen.de alexandria alexandria.local
        192.168.178.251 ulpia.windows.catbertsen.de ulpia ulpia.local
        # hydra serves Paperless's SMB drop folder; keep it reachable without
        # relying on the uplink DNS for the internal AD zone.
        192.168.10.20 hydra.windows.catbertsen.de hydra hydra.local
        # athen runs the Xolotl LLM server and its BMC; pin both so services
        # reach them even when the uplink DNS does not route the AD zone.
        192.168.10.249 athen.windows.catbertsen.de athen athen.local
        192.168.10.248 athen-bmc.windows.catbertsen.de athen-bmc
        # The remote aarch64 builder's SSH config uses mini.local.
        192.168.10.31 mini.local
      '';
    };

    # NixOS puts nss-resolve before /etc/hosts with [!UNAVAIL=return]. When
    # WiFi is down, systemd-resolved reports UNAVAIL and that "return" stops
    # the lookup, so the static AD DC entries in /etc/hosts never get used and
    # SSSD cannot resolve archon/consul. Keep files first: local names must
    # work even when the uplink DNS is unreachable.
    system.nssDatabases.hosts = lib.mkForce [
      "files"
      "mymachines"
      "resolve [!UNAVAIL=return]"
      "myhostname"
      "dns"
    ];

    # systemd-resolved resolves mDNS on a link only when both the global
    # setting above and the per-link setting are on. networkd's stock DHCP
    # network files leave the per-link flag off; enable it for the DHCP links
    # so avahi-advertised .local names resolve. No-op on NetworkManager hosts.
    systemd.network.networks = {
      "99-ethernet-default-dhcp".networkConfig.MulticastDNS = "resolve";
      "99-wireless-client-dhcp".networkConfig.MulticastDNS = "resolve";
    };

    # The file servers and DC hosts define their own static network units
    # (br0, eth0, eth1). systemd-networkd applies only the first matching
    # .network file, so a later whole-interface mDNS file would be ignored.
    # Drop-ins merge the per-link mDNS setting into the existing units instead.
    environment.etc = {
      "systemd/network/40-br0.network.d/99-multicastdns.conf".text = ''
        [Link]
        Multicast=true

        [Network]
        MulticastDNS=resolve
      '';
      "systemd/network/30-eth1.network.d/99-multicastdns.conf".text = ''
        [Link]
        Multicast=true

        [Network]
        MulticastDNS=resolve
      '';
    };
  };
}
