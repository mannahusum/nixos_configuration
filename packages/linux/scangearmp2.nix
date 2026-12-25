{
  lib,
  stdenv,
  fetchFromGitHub,
  cmake,
  gettext,
  gtk4,
  intltool,
  libjpeg_turbo,
  libusb1,
  pkg-config,
  sane-backends,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "scangearmp2-sane";
  version = "4.93-unstable-2026-10-03";

  src = fetchFromGitHub {
    owner = "ThierryHFR";
    repo = "scangearmp2";
    rev = "dbe064ad018bc482cf4555f9b8ae521f2dc76500";
    hash = "sha256-JmZ2s2fUPdiNmcVWtSXnlU8I1Z+v4DcPDqrTvloM3PI=";
  };

  nativeBuildInputs = [
    cmake
    gettext
    intltool
    pkg-config
  ];
  buildInputs = [
    gtk4
    libjpeg_turbo
    libusb1
    sane-backends
  ];

  # The upstream test binaries are not part of the package's public surface;
  # and their assumptions depend on the build directory layout.
  cmakeFlags = [
    "-DBUILD_TESTING=OFF"
    "-DCMAKE_INSTALL_PREFIX=${placeholder "out"}"
  ];

  # Upstream installs some files with absolute destinations (/etc, /usr/share).
  # Those ignore the Nix build sandbox and would write to the host. Make them
  # relative so they stay below the staged prefix, and stop CMakeLists from
  # overriding the prefix Nix passes in.
  postPatch = ''
    sed -i \
      -e 's|DESTINATION "/etc/|DESTINATION "etc/|g' \
      -e 's|DESTINATION "/usr/|DESTINATION "usr/|g' \
      -e 's|^set(CMAKE_INSTALL_PREFIX "/usr")|# prefix comes from cmakeFlags|' \
      CMakeLists.txt
    # The backend looks for its bjlib data under /usr; point it at the package
    # instead so canon_mfp2.conf and the Canon network libraries are found.
    sed -i "s|/usr/lib/x86_64-linux-gnu/bjlib|$out/lib/bjlib|" \
      src/canon_mfp_tools.c
  '';

  # CMakeLists.txt hardcodes CMAKE_INSTALL_PREFIX=/usr, so Nix's DESTDIR places
  # everything below $out/usr. SANE's mkSaneConfig only looks in $out/lib/sane
  # and $out/etc/sane.d, so flatten that prefix.
  postInstall = ''
    if [ -d "$out/usr" ]; then
      cp -a "$out/usr/." "$out/"
      rm -rf "$out/usr"
    fi
  '';

  postFixup = ''
    for f in $out/bin/scangearmp2 $out/lib/sane/libsane-canon_pixma.so*; do
      patchelf --set-rpath $out/lib "$f"
    done
  '';

  meta = {
    homepage = "https://github.com/ThierryHFR/scangearmp2";
    description = "SANE backend for Canon scanners using the scangearmp2 protocol";
    license = lib.licenses.gpl2Plus;
    maintainers = [];
    platforms = lib.platforms.linux;
  };
})
