{
  config,
  lib,
  pkgs,
  automatic-ripping-machine,
  ...
}: let
  cfg = config.caarm;
  baseFolder = "/media/arm/media";
  # ARM's apprise loader indexes every known key, so a partial file would
  # crash the notification path. Empty values disable all other providers.
  appriseDefaults = {
    BOXCAR_KEY = "";
    BOXCAR_SECRET = "";
    DISCORD_WEBHOOK_ID = "";
    DISCORD_TOKEN = "";
    FAAST_TOKEN = "";
    FLOCK_TOKEN = "";
    GITTER_TOKEN = "";
    GITTER_ROOM = "";
    GOTIFY_HOST = "";
    GOTIFY_TOKEN = "";
    GROWL_HOST = "";
    GROWL_PASS = "";
    JOIN_API = "";
    JOIN_DEVICE = "";
    KODI_HOST = "";
    KODI_PORT = "8080";
    KODI_USER = "kodi";
    KODI_PASS = "";
    KUMULOS_API = "";
    KUMULOS_SERVERKEY = "";
    LAMETRIC_MODE = "";
    LAMETRIC_API = "";
    LAMETRIC_HOST = "";
    LAMETRIC_APP_ID = "";
    LAMETRIC_TOKEN = "";
    MAILGUN_DOMAIN = "";
    MAILGUN_USER = "";
    MAILGUN_APIKEY = "";
    MATRIX_HOST = "";
    MATRIX_USER = "";
    MATRIX_PASS = "";
    MATRIX_TOKEN = "";
    MSTEAMS_TOKENA = "";
    MSTEAMS_TOKENB = "";
    MSTEAMS_TOKENC = "";
    NEXTCLOUD_HOST = "";
    NEXTCLOUD_ADMINUSER = "";
    NEXTCLOUD_ADMINPASS = "";
    NEXTCLOUD_NOTIFY_USER = "";
    NOTICA_TOKEN = "";
    NOTIFICO_PROJECTID = "";
    NOTIFICO_MESSAGEHOOK = "";
    NTFY_TOPIC = "";
    NTFY_URL = "";
    NTFY_PORT = "";
    NTFY_USER = "";
    NTFY_PASS = "";
    OFFICE365_TENANTID = "";
    OFFICE365_ACCOUNTEMAIL = "";
    OFFICE365_CLIENT_ID = "";
    OFFICE365_CLIENT_SECRET = "";
    POPCORN_API = "";
    POPCORN_EMAIL = "";
    POPCORN_PHONENO = "";
    PROWL_API = "";
    PROWL_PROVIDERKEY = "";
    PUSHJET_HOST = "";
    PUSHJET_SECRET = "";
    PUSH_API = "";
    PUSHED_APP_KEY = "";
    PUSHED_APP_SECRET = "";
    PUSHSAFER_KEY = "";
    ROCKETCHAT_HOST = "";
    ROCKETCHAT_USER = "";
    ROCKETCHAT_PASS = "";
    ROCKETCHAT_WEBHOOK = "";
    RYVER_ORG = "";
    RYVER_TOKEN = "";
    SENDGRID_API = "";
    SENDGRID_FROMMAIL = "";
    SIMPLEPUSH_API = "";
    SLACK_TOKENA = "";
    SLACK_TOKENB = "";
    SLACK_TOKENC = "";
    SLACK_CHANNEL = "";
    SPARKPOST_API = "";
    SPARKPOST_HOST = "";
    SPARKPOST_USER = "";
    SPARKPOST_EMAIL = "";
    SPONTIT_API = "";
    SPONTIT_USER_ID = "";
    TELEGRAM_BOT_TOKEN = "";
    TELEGRAM_CHAT_ID = "";
    TWIST_EMAIL = "";
    TWIST_PASS = "";
    WEBEX_TEAMS_TOKEN = "";
    ZILUP_CHAT_TOKEN = "";
    ZILUP_CHAT_BOTNAME = "";
    ZILUP_CHAT_ORG = "";
    XBMC_HOST = "";
    XBMC_PORT = "";
    XBMC_USER = "";
    XBMC_PASS = "";
  };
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
    ntfy = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether ARM should send its progress notifications to ntfy.
        '';
      };
      url = lib.mkOption {
        type = lib.types.str;
        default = "https://ntfy-api.catbertsen.de";
        description = ''
          ntfy server URL for ARM notifications.
        '';
      };
      topic = lib.mkOption {
        type = lib.types.str;
        default = "arm";
        description = ''
          ntfy topic for ARM notifications.
        '';
      };
      tokenSecret = lib.mkOption {
        type = lib.types.str;
        default = "ntfy/arm_token";
        description = ''
          sops secret containing this host's dedicated ntfy access token.
        '';
      };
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
      # The apprise file is rendered at runtime with this host's ntfy token, so
      # no provider settings are generated in the Nix store.
      appriseSettings = {};
      settings = let
        # Preserve every audio and subtitle track in the preferred languages,
        # copy audio without re-encoding, keep subtitles soft (never burned),
        # and make the first preferred subtitle the default. German is listed
        # first, so it wins when present.
        handbreaksettings = "--audio-lang-list deu,eng,spa,fra,und,any --all-audio --aencoder copy --audio-fallback ac3 --subtitle-lang-list deu,eng,spa,fra,und,any --all-subtitles --subtitle-burned=none --subtitle-default=1";
      in {
        APPRISE = lib.mkIf cfg.ntfy.enable config.sops.templates."armApprise".path;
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

    # ARM's apprise.yaml is a runtime file: the per-host token must not end up
    # in the Nix store. Apprise detects a tk_ token in the user field.
    sops.templates."armApprise" = lib.mkIf cfg.ntfy.enable {
      content = builtins.toJSON (appriseDefaults // {
        NTFY_TOPIC = cfg.ntfy.topic;
        NTFY_URL = cfg.ntfy.url;
        NTFY_PORT = "";
        NTFY_USER = config.sops.placeholder."${cfg.ntfy.tokenSecret}";
        NTFY_PASS = "";
      });
      owner = "arm";
      group = "Medien";
      mode = "0400";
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
