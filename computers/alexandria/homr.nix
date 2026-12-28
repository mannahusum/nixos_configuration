{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.alexandriaHomr;

  watcher = pkgs.writeTextFile {
    name = "musicxml-watcher";
    text = builtins.readFile ./musicxml-watcher.py;
    executable = true;
  };
in {
  options.alexandriaHomr = {
    enable = lib.mkEnableOption "turn new Paperless music documents into MusicXML with homr";
  };

  config = lib.mkIf cfg.enable {
    fileSystems."/var/lib/musicxml" = {
      device = "rpool/services/musicxml";
      fsType = "zfs";
      neededForBoot = true;
    };

    systemd.tmpfiles.rules = [
      "d /var/lib/musicxml 0755 christian christian -"
    ];

    systemd.services.musicxml-watcher = {
      description = "Write MusicXML for new Paperless music documents with homr";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target"];
      environment = {
        PAPERLESS_API_URL = "https://paperless.catbertsen.de";
        PAPERLESS_API_TOKEN_FILE = config.sops.secrets."paperless/api_token".path;
      };
      serviceConfig = {
        Type = "oneshot";
        User = "christian";
        Group = "christian";
        ExecStart = "${pkgs.python3}/bin/python3 ${watcher}";
        Nice = 10;
      };
    };

    systemd.timers.musicxml-watcher = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "*:0/10";
        Persistent = true;
        RandomizedDelaySec = "2min";
      };
    };
  };
}
