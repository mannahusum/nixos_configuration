{
  config,
  lib,
  pkgs,
  automatic-ripping-machine,
  ...
}: let
  cfg = config.caarm;
  baseFolder = "/media/arm/media";
in {
  imports = [
    automatic-ripping-machine.nixosModules.automatic-ripping-machine
  ];

  options.caarm = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable the automatic ripping-machine docker image
      '';
    };
    name = lib.mkOption {
      type = lib.types.str;
      default = "Alexandria";
      description = ''
        Friendly name of the encoding computer
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    boot.kernelModules = ["sg"];
    programs.zsh.enable = true;

    fileSystems = builtins.listToAttrs (lib.lists.forEach (lib.lists.range 0 10) (
      count: {
        name = "/mnt/dev/sr${toString count}";
        value = {
          device = "/dev/sr${toString count}";
          fsType = "udf,iso9660";
          options = ["defaults" "utf8" "noauto" "ro" "user" "X-mount.mkdir"];
        };
      }
    ));
    users.users.arm = {
      home = "/media/arm"; # Home-Verzeichnis
      uid = 1000;
      # ARM writes ripped media into /media; Medien is the shared media group.
      group = "Medien";
      homeMode = "755";
      extraGroups = ["cdrom" "video"];
    };
    users.groups.media = {
      gid = 978;
    };

    services.automatic-ripping-machine = {
      user = "arm";
      group = "Medien";
      enable = true;
      enableTranscoding = true;
      appriseSettings = {
        NTFY_TOPIC = "ootu1ipiexodohphu6zoo7Aedeifooseayozoa3the4thar1zoh1vahKimohH8ee";
      };
      settings = let
        # Preserve every audio and subtitle track in the preferred languages,
        # copy audio without re-encoding, keep subtitles soft (never burned),
        # and make the first preferred subtitle the default. German is listed
        # first, so it wins when present.
        handbreaksettings = "--audio-lang-list deu,eng,spa,fra,und,any --all-audio --aencoder copy --audio-fallback ac3 --subtitle-lang-list deu,eng,spa,fra,und,any --all-subtitles --subtitle-burned=none --subtitle-default=1";
      in {
        ALLOW_DUPLICATES = true;
        ARM_CHECK_UDF = false;
        ARM_NAME = cfg.name;
        AUDIO_LANG_LIST = "deu,eng,spa,fra,und,any";
        AUTO_EJECT = true;
        COMPLETED_PATH = "${baseFolder}/completed/";
        DATE_FORMAT = "%Y-%m-%d %H:%M:%S";
        DELRAWFILES = true;
        DEST_EXT = "mkv";
        DISABLE_LOGIN = true;
        EMBY_REFRESH = false;
        EXTRAS_SUB = "extras";
        GET_AUDIO_TITLE = "musicbrainz";
        GET_VIDEO_TITLE = true;
        HB_ARGS_DVD = handbreaksettings;
        HB_ARGS_BD = handbreaksettings;
        LOGLEVEL = "DEBUG";
        MAINFEATURE = false;
        MANUAL_WAIT_TIME = 60;
        MANUAL_WAIT = true;
        MAX_CONCURRENT_MAKEMKVINFO = 1;
        MAX_CONCURRENT_TRANSCODES = 3;
        MAXLENGTH = 99999;
        # Media will be put into movies/ and shows/ subdirectories
        METADATA_PROVIDER = "omdb";
        # Skip short DVD menu backgrounds but keep real trailers: a one-minute
        # floor drops filler/menu loops and keeps trailers and short extras.
        MINLENGTH = 60;
        NATIVE_LANGUAGE = "deu";
        NOTIFY_JOBID = false;
        NOTIFY_RIP = true;
        NOTIFY_TRANSCODE = true;
        PREVENT_99 = true;
        RAW_PATH = "${baseFolder}/raw/";
        RIPMETHOD = "mkv";
        RIP_POSTER = true;
        SUBTITLE_LANG_LIST = "deu,eng,spa,fra,und,any";
        # TODO: remove when config is final
        TRANSCODE_PATH = "${baseFolder}/transcode/";
        UMASK = "0o002";
        VIDEOTYPE = "auto";
        # WEBSERVER_IP = "127.0.0.1";
        WEBSERVER_PORT = 28982;
      };
    };

    systemd.services = {
      "arm@" = {
        serviceConfig = {
          # New files/directories must be group-writable for Medien.
          UMask = "0002";
          DeviceAllow = [
            "/dev/%I rwm"
          ];
          ReadWritePaths = [
            "/media/arm"
            # completed/ is a symlink into /media/video; systemd needs the
            # target path explicitly for ProtectSystem=strict.
            "/media/video/arm-completed"
            "/mnt/dev/%I"
            config.security.wrapperDir
            (dirOf config.sops.secrets."ripping/makemkv.key".path)
          ];
        };
        environment = {
          ARM_MAKEMKV_PERMA_KEY_FILE = config.sops.secrets."ripping/makemkv.key".path;
        };
      };
      armui = {
        serviceConfig.ReadWritePaths = [
          config.security.wrapperDir
          (dirOf config.sops.secrets."ripping/omdbapi.key".path)
        ];
        environment = {
          ARM_OMDB_API_KEY_FILE = config.sops.secrets."ripping/omdbapi.key".path;
        };
      };
    };

    # Containers
    networking.firewall = {
      allowedTCPPorts = [28982];
    };
    environment.systemPackages = with pkgs; [
      mkvtoolnix-cli
    ];
  };
}
