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
}
