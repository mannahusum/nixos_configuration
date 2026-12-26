{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.ca.muttihelfen;

  muttihelfen = pkgs.writeShellScriptBin "muttihelfen" ''
    set -euo pipefail

    # Password entry layout:
    #   <first line: RDP password>
    #   user: <username>
    if ! entry="$(${pkgs.pass}/bin/pass ulysses/muttirdp)"; then
      echo "muttihelfen: could not read pass entry ulysses/muttirdp" >&2
      exit 1
    fi

    password="$(${pkgs.coreutils}/bin/head -n 1 <<<"$entry")"
    username="$(${pkgs.gnugrep}/bin/grep -m 1 '^user: ' <<<"$entry" \
      | ${pkgs.gnused}/bin/sed -E 's/^user:[[:space:]]*//' || true)"

    if [[ -z "$username" || -z "$password" ]]; then
      echo "muttihelfen: entry needs a password on the first line and 'user: <name>'" >&2
      exit 1
    fi

    # The Surface keyboards have no physical Right Ctrl key, which wlfreerdp
    # requires to release its keyboard/mouse grab. Add -grab-keyboard and
    # -grab-mouse to this command if you want to close it with GNOME's Alt+F4.
    # FreeRDP 3.34's Kerberos SSPI is incomplete: CredSSP fails with
    # "QueryContextAttributes ulAttribute=0x00000456" unless Kerberos is
    # disabled. Marianne's server only offers credentials auth, so force NTLM.
    exec ${pkgs.freerdp}/bin/wlfreerdp \
      /v:ulysses.windows.catbertsen.de \
      /port:3390 \
      /u:"$username" \
      /p:"$password" \
      /auth-pkg-list:ntlm,!kerberos,!u2u \
      /cert:ignore \
      +dynamic-resolution \
      "$@"
  '';
in {
  imports = [
  ];

  options.ca.muttihelfen = {
    enable = lib.mkEnableOption "Install the muttihelfen RDP helper for Marianne's desktop";
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    home.packages = [
      muttihelfen
    ];
  };
}
