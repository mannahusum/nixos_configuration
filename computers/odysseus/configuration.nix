{...}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
    ./wireguard.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_988Y10GMYMMS"];
    caprinters.defaultPrinter = "kyocera5021cdw";
    networking = {
      hostId = "31c099d4";
      hostName = "odysseus";
    };
  };
}
