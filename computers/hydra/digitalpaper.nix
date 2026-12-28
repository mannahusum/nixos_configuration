{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.hydraDigitalPaper;

  devices = {
    fujitsu = {
      # Sony/Fujitsu is announced as Android-2.local by its mDNS service.
      addr = "Android-2.local";
    };
    readmoo = {
      # readmoo announces a different hostname on the same protocol.
      addr = "Android.local";
    };
  };

  devicesFile = pkgs.writeText "digitalpaper-devices.json" (builtins.toJSON devices);

  python = pkgs.python3;
  dptrp1 = "${pkgs.dpt-rp1-py}/bin/dptrp1";

  sync = pkgs.writeTextFile {
    name = "digitalpaper-sync";
    text = builtins.readFile ./digitalpaper-sync.py;
    executable = true;
  };

  export = pkgs.writeShellScriptBin "digitalpaper-export" ''
    export DPTRPT1=${dptrp1}
    export DPT_DEVICES_FILE=/etc/digitalpaper/devices.json
    export PAPERLESS_API_TOKEN_FILE=${config.sops.secrets."paperless/api_token".path}
    export PAPERLESS_API_URL=https://paperless.catbertsen.de
    exec ${python}/bin/python3 ${./digitalpaper-export.py} "$@"
  '';

  register = pkgs.writeShellScriptBin "digitalpaper-register" ''
    export DPTRPT1=${dptrp1}
    export DPT_DEVICES_FILE=/etc/digitalpaper/devices.json
    exec ${python}/bin/python3 ${./digitalpaper-register.py} "$@"
  '';

  syncService = name: {
    device = name;
    config = devices.${name};
  };

  makeSyncService = name: let
    service = syncService name;
  in {
    "digitalpaper-sync-${name}" = {
      description = "Synchronise ${name} Digital Paper's Document/Singen into Paperless";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target" "paperless-consumer.service"];
      environment = {
        DPT_DEVICE = service.device;
        DPT_ADDR = service.config.addr;
        DPTRPT1 = dptrp1;
        DPT_DEVICES_FILE = devicesFile;
        PAPERLESS_API_URL = "https://paperless.catbertsen.de";
        PAPERLESS_API_TOKEN_FILE = config.sops.secrets."paperless/api_token".path;
      };
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${python}/bin/python3 ${sync}";
        Nice = 10;
      };
    };
  };

  makeSyncTimer = name: {
    "digitalpaper-sync-${name}" = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
    };
  };
in {
  options.hydraDigitalPaper = {
    enable = lib.mkEnableOption "sync Fujitsu and readmoo Digital Papers into Paperless";
  };

  config = lib.mkIf cfg.enable {
    fileSystems."/var/lib/digitalpaper" = {
      device = "rpool/services/digitalpaper/dataDir";
      fsType = "zfs";
      neededForBoot = true;
    };

    environment.etc."digitalpaper/devices.json".text = builtins.toJSON devices;

    environment.systemPackages = [
      pkgs.dpt-rp1-py
      export
      register
    ];

    systemd.services = makeSyncService "fujitsu" // makeSyncService "readmoo";
    systemd.timers = makeSyncTimer "fujitsu" // makeSyncTimer "readmoo";
  };
}
