{
  config,
  pkgs,
  ...
}: let
  bookmarkName = "Vorherige Versionen";
  bookmarkUri = "file://${config.home.homeDirectory}/Vorherige%20Versionen";
in {
  # Runs at every GNOME login. It is a no-op on hosts/users whose home is not a
  # ZFS dataset, because ~/.zfs/snapshot does not exist then.
  systemd.user.services.home-snapshot-browsing = {
    Unit = {
      Description = "Expose ZFS home snapshots in Nautilus";
    };
    Install = {
      WantedBy = ["default.target"];
    };
    Service = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.writeShellApplication {
        name = "home-snapshot-browsing";
        runtimeInputs = with pkgs; [coreutils gnugrep];
        text = ''
          set -eu
          if [ ! -d "$HOME/.zfs/snapshot" ]; then
            exit 0
          fi

          link="$HOME/${bookmarkName}"
          if test -L "$link"; then
            test "$(readlink "$link")" = ".zfs/snapshot" || ln -sfn ".zfs/snapshot" "$link"
          elif test ! -e "$link"; then
            ln -s ".zfs/snapshot" "$link"
          fi

          bookmark="${bookmarkUri}"
          for file in "$HOME/.config/gtk-3.0/bookmarks" "$HOME/.config/gtk-4.0/bookmarks"; do
            mkdir -p "$(dirname "$file")"
            touch "$file"
            if ! grep -qxF "$bookmark" "$file"; then
              printf '%s\n' "$bookmark" >>"$file"
            fi
          done
        '';
      }}/bin/home-snapshot-browsing";
    };
  };
}
