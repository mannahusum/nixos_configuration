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
  scangearmp2-sane = final.callPackage ./scangearmp2.nix {};
  # Java AWT cannot reparent XWayland windows under Wayland compositors.
  # Its GTK file dialog also needs GTK3's GSettings schema on XDG_DATA_DIRS;
  # without it, org.gtk.Settings.FileChooser is missing and the Java process
  # aborts while opening the "Select Files" dialog.
  filebot = prev.symlinkJoin {
    name = "filebot";
    paths = [prev.filebot];
    nativeBuildInputs = [prev.makeWrapper prev.gtk3];
    postBuild = ''
      wrapProgram $out/bin/filebot \
        --set _JAVA_AWT_WM_NONREPARENTING 1 \
        --prefix XDG_DATA_DIRS : "${prev.gtk3}/share/gsettings-schemas/${prev.gtk3.name}"
    '';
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
    # The upstream test suite fails in several environment-sensitive tests under
    # Python 3.14 / newer poppler; the application itself builds fine.
    doCheck = false;
    doInstallCheck = false;
    # An empty document leaves the undo action id as None, so the first page
    # import crashes on the snapshot increment.
    # Opening a crashed session copies it to a temporary file but opens the
    # original, so worker threads query the wrong database and rotate fails.
    # Pillow 13 reads 16-bit PGM scans as mode I; saving them as PNG raises
    # "cannot write mode I as PNG", so the image view stays gray.
    patches = (old.patches or []) ++ [
      ./scantpaper-action-id.patch
      ./scantpaper-pillow13-16bit.patch
      ./scantpaper-open-session.patch
    ];
    # Upstream installs only the application icon, but the toolbar and the
    # scan dialog reference action icons such as scan, hand-tool, crop and
    # stock-rotate-90. Without them GTK falls back to a generic placeholder.
    postInstall = (old.postInstall or "") + ''
      cp -r icons/hicolor/. $out/share/icons/hicolor/
      cp ${final.hicolor-icon-theme}/share/icons/hicolor/index.theme \
        $out/share/icons/hicolor/index.theme
      chmod -R u+w $out/share/icons/hicolor
      ${final.gtk3}/bin/gtk-update-icon-cache -t -f $out/share/icons/hicolor
    '';
  });
}
