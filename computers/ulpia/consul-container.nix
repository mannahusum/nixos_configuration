{lib, ...}: {
  imports = [../samba/declarative-container.nix];

  config.caAdDcContainer = {
    enable = true;
    name = "consul";
    ipv4Address = "192.168.178.252";
    macAddress = "02:1e:67:54:16:5d";
    gateway = "192.168.178.1";
    dnsForwarder = "192.168.178.1";
    certDir = "/var/lib/acme/consul.windows.catbertsen.de";
  };
}
