{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.ca.jviewer;

  jviewer = pkgs.writeShellScriptBin "jviewer" ''
    set -euo pipefail

    if [[ $# -gt 0 ]]; then
      jnlp="$1"
    else
      jnlp="$HOME/Downloads/jviewer.jnlp"
    fi

    if [[ ! -f "$jnlp" ]]; then
      echo "jviewer: no such file: $jnlp" >&2
      exit 1
    fi

    # AWT cannot reparent the XWayland window under Sway.
    export _JAVA_AWT_WM_NONREPARENTING=1

    # JViewer picks its keyboard layout from the Java locale, not from the
    # compositor. Force English so it uses the US keyboard table, matching the
    # remote BMC's us/basic virtual keyboard.
    export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

    # XWayland keeps its own XKB and Java's AWT caches keycodes at startup, so
    # give XWayland a US keyboard before JViewer (Java) initializes.
    if [[ -n "''${DISPLAY:-}" ]]; then
      ${pkgs.setxkbmap}/bin/setxkbmap -layout us >/dev/null 2>&1 || true
    fi

    ${lib.getExe' pkgs.adoptopenjdk-icedtea-web "javaws"} "$jnlp" &
    javaws_pid=$!

    # The BMC hands out a one-shot JNLP; drop it once this Viewer window is up
    # (or once javaws has already exited). Match the window's pid against the
    # javaws process tree so an already running Viewer does not count.
    viewer_started=
    for _ in $(seq 1 60); do
      kill -0 "$javaws_pid" 2>/dev/null || break
      pids="$javaws_pid"
      for _ in 1 2 3; do
        children=$(${pkgs.procps}/bin/pgrep -P "$(echo $pids | tr ' ' ',')" 2>/dev/null || true)
        if [[ -z "$children" ]]; then
          break
        fi
        pids="$pids $children"
      done
      for pid in $pids; do
        if ${pkgs.sway}/bin/swaymsg -t get_tree 2>/dev/null | grep -q "\"pid\": $pid,"; then
          viewer_started=1
          break
        fi
      done
      if [[ -n "$viewer_started" ]]; then
        break
      fi
      sleep 1
    done
    rm -f -- "$jnlp"

    wait "$javaws_pid"
  '';
in {
  imports = [
  ];

  options.ca.jviewer = {
    enable = lib.mkEnableOption "Install the JViewer wrapper for iKVM remote consoles";
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.packages = [
      jviewer
    ];
  };
}
