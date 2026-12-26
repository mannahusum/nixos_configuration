{lib, ...}: {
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

  dconf.settings."org/gnome/shell" = {
    favorite-apps = ["com.naps2.Naps2.desktop"];
  };
}
