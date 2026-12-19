{
  lib,
  stdenv,
  fetchFromGitHub,
  appstream,
  desktop-file-utils,
  coreutils,
  glib,
  gtk3,
  gtk4,
  libadwaita,
  meson,
  ninja,
  pkg-config,
  python3,
  vala,
  wrapGAppsHook4,
  zfs,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "snapshot-explorer";
  version = "0.2.0-unstable-2026-11-29";

  src = fetchFromGitHub {
    owner = "atheriel";
    repo = "snapshot-explorer";
    rev = "56ba5c1a474af1f743ca21eaeb38e9c3ae53171a";
    hash = "sha256-ErUSZxqlYXoPwCJyiyH2o0yfJjeoHPUgq5bRe6MDFwA=";
  };

  nativeBuildInputs = [
    appstream
    desktop-file-utils
    gtk3
    meson
    ninja
    pkg-config
    python3
    vala
    wrapGAppsHook4
  ];

  buildInputs = [
    glib
    gtk4
    libadwaita
    # Runtime: the application shells out to `which zfs` and `zfs list`.
    coreutils
    zfs
  ];

  # The Nautilus extension targets the old Nautilus 3 extension API and is
  # not compatible with Nautilus 51 here; build the standalone GTK4 application.
  postPatch = ''
    patchShebangs build-aux/meson/postinstall.py
  '';

  mesonFlags = ["-Dnautilus-extension=disabled"];

  meta = {
    description = "Browse ZFS snapshots in a GTK application to recover missing files";
    homepage = "https://github.com/atheriel/snapshot-explorer";
    license = lib.licenses.gpl3Only;
    mainProgram = "snapshot-explorer";
    platforms = lib.platforms.linux;
  };
})
