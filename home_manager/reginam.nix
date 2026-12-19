{
  pkgs,
  lib,
  ...
}: {
  imports = [
    ./home-snapshots.nix
  ];

  home = {
    packages = with pkgs; [
      libation
    ];
    stateVersion = "26.05";
  };

  # Regina's GNOME session: show Libation in the dash/start bar and in
  # ArcMenu's Windows menu. A per-user dconf database is layered in front of
  # the system-wide one, so these lists replace the shared defaults for her.
  # GNOME keyboard: plain German first, Neo second, US third. The generated
  # XKB variant list is `,neo,` (not `neo,,`).
  dconf.settings = {
    "org/gnome/desktop/input-sources" = {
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
    "org/gnome/shell" = {
      favorite-apps = [
        "org.gnome.Nautilus.desktop"
        "google-chrome.desktop"
        "firefox.desktop"
        "thunderbird.desktop"
        "startcenter.desktop"
        "org.scantpaper.desktop"
        "org.gnome.Papers.desktop"
        "libation.desktop"
        "Alacritty.desktop"
        "neovide.desktop"
      ];
    };
    "org/gnome/shell/extensions/arcmenu" = {
      # ArcMenu's default power row includes a "Lock" item. Reginam has no
      # password and auto-logs in, so remove it to avoid accidentally locking
      # the session from the menu.
      power-options = lib.hm.gvariant.mkArray (lib.hm.gvariant.type.tupleOf ["i" "b"]) [
        (lib.hm.gvariant.mkTuple [0 true]) # Log Out
        (lib.hm.gvariant.mkTuple [1 false]) # Lock
        (lib.hm.gvariant.mkTuple [2 true]) # Restart
        (lib.hm.gvariant.mkTuple [3 true]) # Power Off
        (lib.hm.gvariant.mkTuple [4 false]) # Suspend
        (lib.hm.gvariant.mkTuple [5 false]) # Hybrid Sleep
        (lib.hm.gvariant.mkTuple [6 false]) # Hibernate
        (lib.hm.gvariant.mkTuple [7 false]) # Switch User
      ];
      windows-layout-extra-shortcuts = [
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "org.gnome.Nautilus.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "google-chrome.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "firefox.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "startcenter.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "thunderbird.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "org.scantpaper.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "org.gnome.Papers.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "libation.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "Alacritty.desktop")])
        (lib.hm.gvariant.mkDictionaryEntry ["id" (lib.hm.gvariant.mkVariant "org.gnome.Settings.desktop")])
      ];
    };
  };
}
