{
  lib,
  pkgs,
  ...
}: {
  imports = [
  ];

  config = {
    nix = {
      settings = {
        keep-outputs = true;
        keep-derivations = true;
        experimental-features = ["nix-command" "flakes"];
        substituters = [
          "https://nix-community.cachix.org"
          "https://cache.nixos-cuda.org"
        ];
        trusted-public-keys = [
          "mannahusum.catbertsen.de:vzQcMgkUCDNjjLkZmSAlpzi9c0qZQEc/hoYz2Qb+PrY="
          "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
          "ulpia.catbertsen.de-1:kk+3H0S5sKZB1zD93xh6adWxtJ+CgV6mvd+Dw227hpQ="
          "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
        ];
      };
    };
    time.timeZone = "Europe/Berlin";
    programs = {
      direnv = {
        enable = true;
      };
      nix-index = {
        enable = true;
      };
    };
    boot.kernel.sysctl."kernel.yama.ptrace_scope" = lib.mkDefault 0;
    environment.systemPackages = with pkgs; [
      file
      git
      git-crypt
      neovim
      reptyr
      ripgrep
      tpm2-tss
      xterm # for resize command
    ];
  };
}
