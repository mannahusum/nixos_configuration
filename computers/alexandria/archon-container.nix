{lib, ...}: {
  imports = [../samba/declarative-container.nix];

  config.caAdDcContainer = {
    enable = true;
    name = "archon";
    ipv4Address = "192.168.10.252";
    macAddress = "02:1e:67:54:25:5c";
    gateway = "192.168.10.1";
    dnsForwarder = "192.168.10.1";
    certDir = "/var/lib/acme/archon.windows.catbertsen.de";
  };
}
