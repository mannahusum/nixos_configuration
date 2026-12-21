{
  createForwardPath ? false,
  desktop ? true,
  filebotLicense ? null,
  forwardTo ? null,
  graphicsSettings ? "",
  keyboardSettings ? "",
  nixpkgs,
  overlays,
  pinentry,
  system_type,
  swaylock ? true,
  withExtraSocket ? false,
  ui ? true,
  ...
}: {
  imports = [
    ./bashprofile.nix
    ./cagit.nix
    ./cagpg.nix
    ./cassh.nix
    ./chrome.nix
    ./filebot.nix
    ./gnome-remote-desktop-tls.nix
    ./home-snapshots.nix
    ./jviewer.nix
    ./muttihelfen.nix
    ./neovim.nix
    ./opencode.nix
    ./packages.nix
    ./passwordstore.nix
    ./sway.nix
  ];

  nixpkgs = {
    inherit overlays;
    system = system_type;
    config.allowUnfreePredicate = pkg:
      builtins.elem (nixpkgs.lib.getName pkg) [
        "filebot"
        "google-chrome"
        "makemkv"
        "unrar"
      ];
  };

  ca = {
    bash.enable = true;
    chrome.enable = ui;
    filebot.license = filebotLicense;
    git.enable = true;
    gpg = {
      inherit forwardTo createForwardPath pinentry withExtraSocket;
      enable = true;
    };
    jviewer.enable = true;
    muttihelfen.enable = true;
    neovim = {
      inherit desktop;
      enable = true;
      backgroundservice = false;
    };
    packages = {
      inherit desktop;
      enable = true;
    };
    pass.enable = true;
    ssh.enable = true;
    sway = {
      inherit keyboardSettings graphicsSettings;
      enable = ui;
      swaylock = swaylock;
    };
  };
  programs.opencode.xolotl = {
    enable = true;
    contextLimit = 524288;
    outputLimit = 32768;
  };
}
