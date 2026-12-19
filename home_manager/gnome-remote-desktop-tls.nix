{config, ...}: {
  # GNOME Remote Desktop's RDP backend needs TLS. The ACME postRun script
  # installs the same host certificate/key into each user's data directory, so
  # every desktop user only has to point GRD at their own readable copy.
  dconf.settings."org/gnome/desktop/remote-desktop/rdp" = {
    tls-cert = "${config.home.homeDirectory}/.local/share/gnome-remote-desktop/tls.crt";
    tls-key = "${config.home.homeDirectory}/.local/share/gnome-remote-desktop/tls.key";
  };
}
