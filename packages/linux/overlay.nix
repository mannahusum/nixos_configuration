final: prev: {
  disktype = final.callPackage ./disktype.nix {};

  # GNOME Settings only shows System → Remote Desktop when the system-level
  # gnome-remote-desktop.service is enabled/disabled/static/masked. NixOS
  # installs it as a symlink into the store, so systemd reports "linked" and
  # GNOME Settings hides the panel. Treat "linked" as enabled.
  gnome-control-center = prev.gnome-control-center.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./gnome-control-center-linked-unit-state.patch];
  });

  snapshot-explorer = final.callPackage ./snapshot-explorer.nix {};
  # Java AWT cannot reparent XWayland windows under Wayland compositors.
  filebot = prev.symlinkJoin {
    name = "filebot";
    paths = [prev.filebot];
    nativeBuildInputs = [prev.makeWrapper];
    postBuild = ''
      wrapProgram $out/bin/filebot --set _JAVA_AWT_WM_NONREPARENTING 1
    '';
  };

  mf660cppd = let
    driver = final.requireFile {
      name = "linux-UFRII-drv-v640-m17n-10.tar.gz";
      url = "https://asia.canon/en/support/0100924010";
      hash = "sha256-1oiVg1irnV+G+malR3OZxEjrtpQYIM39c2jLthcDN8I=";
    };
  in
    final.stdenv.mkDerivation {
      name = "mfc660cppd";
      pname = "mfc660cppd";
      src = driver;
      dontUnpack = true;
      doCheck = false;
      installPhase = ''
        mkdir -p "''${out}/share/cups/model/"
        # The Canon driver tarball ships the PPD inside a nested archive
        tmp=$(mktemp -d)
        tar -xzf "$src" -C "$tmp" --wildcards '*/Sources/*.tar.xz'
        inner=$(find "$tmp" -path '*/Sources/*.tar.xz' | head -n 1)
        tar -xJf "$inner" -C "$tmp" --wildcards '*/ppd/CNRCUPSMF660CZK.ppd'
        ppd=$(find "$tmp" -name CNRCUPSMF660CZK.ppd | head -n 1)
        install -Dm644 "$ppd" "''${out}/share/cups/model/CNRCUPSMF660CZK.ppd"
      '';
      meta = {
        homepage = "https://asia.canon/en/support/0100924010";
        description = "Printer Driver for my moms printer";
        platforms = final.lib.platforms.all;
      };
    };
  dpt-rp1-py = let
    version = "0.1.20";
    sha256 = "sha256-d3SvKtoEq0+Ojs0jy8xWsiErFpKNVL0g8lfUTjYJww8=";
  in
    prev.dpt-rp1-py.overrideAttrs (
      _finalAttrs: _previousAttrs: {
        inherit version;
        src = final.fetchFromGitHub {
          inherit sha256;
          owner = "janten";
          repo = "dpt-rp1-py";
          rev = "v${version}";
        };
      }
    );
  # Pillow 13 loads 16-bit PGM as mode "I", which it cannot write back as PNG
  # thumbnails; the two PGM analyse tests therefore fail on import.
  scantpaper = prev.scantpaper.overrideAttrs (old: {
    disabledTests = [
      "test_analyse_blank"
      "test_analyse_dark"
    ];
  });
}
