{...}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
    ./wireguard.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_988Y10GMYMMS"];
    cabackupclient = {
      enable = true;
      serverAddress = "alexandria.local";
      serverHostkey = ../alexandria/extra-files/etc/ssh/ssh_host_ed25519_key.pub;
      remoteUser = "alexandria-backup";
      dataSets = ["rpool/home"];
      networks = ["192.168.10.0/24"];
    };
    caprinters.defaultPrinter = "kyocera5021cdw";
    networking = {
      hostId = "31c099d4";
      hostName = "odysseus";
    };
  };
}
