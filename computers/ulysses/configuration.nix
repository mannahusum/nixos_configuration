{...}: {
  imports = [
    ../surface-pro.nix
    ./sops.nix
  ];

  config = {
    cadrives.system = ["/dev/disk/by-id/nvme-KBG30ZPZ512G_TOSHIBA_494Y1154YMMS"];
    caprinters.defaultPrinter = "Canon_MF660C_Series_UFR_II";
    networking = {
      hostId = "a2d79e48";
      hostName = "ulysses";
    };
  };
}
