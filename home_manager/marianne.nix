{lib, pkgs, ...}: {
  imports = [
    ./gnome-remote-desktop-tls.nix
    ./home-snapshots.nix
  ];

  # GNOME keyboard: plain German first, Neo second, US third. The generated
  # XKB variant list is `,neo,` (not `neo,,`).
  dconf.settings."org/gnome/desktop/input-sources" = {
    sources = lib.hm.gvariant.mkArray (lib.hm.gvariant.type.tupleOf ["s" "s"]) [
      (lib.hm.gvariant.mkTuple ["xkb" "de"])
      (lib.hm.gvariant.mkTuple ["xkb" "de+neo"])
      (lib.hm.gvariant.mkTuple ["xkb" "us"])
    ];
    mru-sources = lib.hm.gvariant.mkArray (lib.hm.gvariant.type.tupleOf ["s" "s"]) [
      (lib.hm.gvariant.mkTuple ["xkb" "de"])
      (lib.hm.gvariant.mkTuple ["xkb" "de+neo"])
      (lib.hm.gvariant.mkTuple ["xkb" "us"])
    ];
    xkb-options = ["" "" ""];
  };

  # Marianne's GNOME session and applications default to German from Germany.
  # The system already has this locale, but set it per-user so the desktop
  # session and all programs started from the GNOME menus inherit it.
  home.language = {
    base = "de_DE.UTF-8";
    messages = "de_DE.UTF-8";
    ctype = "de_DE.UTF-8";
    collate = "de_DE.UTF-8";
    monetary = "de_DE.UTF-8";
    numeric = "de_DE.UTF-8";
    time = "de_DE.UTF-8";
    paper = "de_DE.UTF-8";
    name = "de_DE.UTF-8";
    address = "de_DE.UTF-8";
    telephone = "de_DE.UTF-8";
    measurement = "de_DE.UTF-8";
  };

  # Marianne's RDP is the only required one. Credentials auth only: the server
  # Kerberos path in FreeRDP 3.34 is incomplete and CredSSP fails, so muttihelfen
  # forces NTLM. Marianne must be logged in at the GNOME session (not the GDM
  # greeter) and her screen unlocked: Mutter refuses remote session creation
  # otherwise ("Session creation inhibited").
  dconf.settings."org/gnome/desktop/remote-desktop/rdp" = {
    port = lib.hm.gvariant.mkUint16 3390;
    negotiate-port = false;
    auth-methods = ["credentials"];
  };

  xdg.configFile."systemd/user/gnome-session.target.wants/gnome-remote-desktop.service".source =
    "${pkgs.gnome-remote-desktop}/share/systemd/user/gnome-remote-desktop.service";

  # NAPS2 in the GNOME menu and dash. The Canon MF660C is exposed through
  # airscan, so both profiles target the same SANE device: Einzug is the ADF
  # (feeder) and Glas is the flatbed, both in color at 300 dpi.
  xdg.configFile."naps2/profiles.xml".text = ''
    <?xml version="1.0"?>
    <ArrayOfScanProfile xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
      <ScanProfile>
        <Device>
          <ID>airscan:e0:Canon MF660C Series</ID>
          <Name>airscan:e0:Canon MF660C Series</Name>
        </Device>
        <DriverName>sane</DriverName>
        <DisplayName>Einzug</DisplayName>
        <Version>2</Version>
        <BitDepth>C24Bit</BitDepth>
        <Resolution>Dpi300</Resolution>
        <PaperSource>Feeder</PaperSource>
      </ScanProfile>
      <ScanProfile>
        <Device>
          <ID>airscan:e0:Canon MF660C Series</ID>
          <Name>airscan:e0:Canon MF660C Series</Name>
        </Device>
        <DriverName>sane</DriverName>
        <DisplayName>Glas</DisplayName>
        <Version>2</Version>
        <BitDepth>C24Bit</BitDepth>
        <Resolution>Dpi300</Resolution>
        <PaperSource>Glass</PaperSource>
      </ScanProfile>
    </ArrayOfScanProfile>
  '';
}
