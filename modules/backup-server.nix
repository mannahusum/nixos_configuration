{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cabackupserver;
in {
  imports = [
    ./sshd.nix
  ];

  options.cabackupserver = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this computer should receive backups from other computers
      '';
    };
    username = lib.mkOption {
      type = lib.types.str;
      default = "alexandria.local";
      description = ''
        username the client connects as
      '';
    };
    sshkey = lib.mkOption {
      type = lib.types.str;
      # Shared fleet-wide syncoid key; all backup servers accept the same one.
      default = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIENuJozoOGUX38alQSsfLhXGUQ/bj+LMBYtz4AU4mPJM syncoid@alexandria";
      description = ''
        SSHKey used by the backup client
      '';
    };
    datasets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      example = ["tank/backup/athen/rpool"];
      description = ''
        Parent ZFS datasets created on this server and delegated to the backup
        user, so incoming syncoid streams can create their target datasets.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = with pkgs; [
      rsync
    ];
    users = {
      users = {
        "${cfg.username}" = {
          group = "syncoid";
          isNormalUser = lib.mkForce true;
          # For syncoid to be able to create /var/lib/syncoid/.ssh/
          # and to use custom ssh_config or known_hosts.
          home = "/var/lib/backup/${cfg.username}";
          createHome = lib.mkForce true;
        };
      };
      groups = {
        syncoid = {};
      };
    };
    system.activationScripts."zz-${cfg.username}-authorizedKeys".text = let
      keydir = "/etc/ssh/authorized_keys.d";
      keyfile = "${keydir}/${cfg.username}";
    in ''
      mkdir -p "${keydir}";
      rm -f "${keyfile}";
      touch "${keyfile}";
      echo "${cfg.sshkey}" >>"${keyfile}"
      echo >>"${keyfile}"
      chmod +r "${keyfile}"
    '';
    system.activationScripts."zz-${cfg.username}-datasets".text = lib.concatMapStrings (dataset: ''
      ${pkgs.zfs}/bin/zfs list "${dataset}" >/dev/null 2>&1 \
        || ${pkgs.zfs}/bin/zfs create -p "${dataset}"
      ${pkgs.zfs}/bin/zfs allow ${cfg.username} create,mount,receive,rollback,destroy,snapshot,hold "${dataset}"
    '')
    cfg.datasets;
  };
}
