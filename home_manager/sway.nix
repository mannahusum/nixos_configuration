{
  lib,
  pkgs,
  config,
  ...
}: {
  imports = [
  ];

  options.ca.sway = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = pkgs.stdenv.hostPlatform.isLinux;
      description = "Generate Sway configuration";
    };
  };

  config = let
    cfg = config.ca.sway;
    image = pkgs.fetchurl {
      url = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Stevia_plant.jpg";
      sha256 = "1p15zlvrrayp0r4qpa4154kw12x4g9g8hyilwzv50xd0h4y736cf";
    };
    modifier = "Mod4";
    bemenu = "${lib.getExe' pkgs.bemenu "bemenu-run"}";
    shotman = "${pkgs.shotman.out}/bin/shotman";
    zenity = "${pkgs.zenity.out}/bin/zenity";

    ikvm-keymap-switcher = pkgs.writeShellScriptBin "ikvm-keymap-switcher" ''
      # Prevent duplicate instances on Sway config reload
      ${pkgs.procps}/bin/pkill -f "swaymsg -t subscribe -m \[\"window\"\]" || true

      # Index 0 = de(neo), Index 2 = us (adjust if your layout order differs)
      NEO_INDEX=0
      STD_INDEX=2

      ${pkgs.sway}/bin/swaymsg -t subscribe -m '["window"]' | ${pkgs.jq}/bin/jq --unbuffered -r '
        select(.change == "focus" or .change == "title") |
        .container |
        select(.focused == true) |
        "\(.app_id // "")|\(.name // "")"
      ' | while IFS='|' read -r app title; do
        if [[ "$app" == "google-chrome" && "$title" == "Remote KVM"* ]]; then
          ${pkgs.sway}/bin/swaymsg "input type:keyboard xkb_switch_layout $STD_INDEX" >/dev/null
        else
          ${pkgs.sway}/bin/swaymsg "input type:keyboard xkb_switch_layout $NEO_INDEX" >/dev/null
        fi
      done
    '';
  in
    lib.mkIf cfg.enable {
      home.sessionVariables = {
        XKB_DEFAULT_LAYOUT = "de,de,us";
        XKB_DEFAULT_MODEL = "pc105";
        XKB_DEFAULT_VARIANT = "neo,,";
        XKB_DEFAULT_OPTIONS = ",,";
        NIXOS_OZONE_WL = 1;
      };
      programs.swaylock = {
        enable = true;
        settings = {
          ignore-empty-password = true;
          show-failed-attempts = true;
          image = "${image.out}";
          show-keyboard-layout = true;
          scaling = "stretch";
        };
      };
      services.swayidle = {
        enable = true;
        timeouts = [
          {
            timeout = 300;
            command = "${pkgs.swaylock}/bin/swaylock -f";
          }
          {
            timeout = 600;
            command = "${pkgs.sway}/bin/swaymsg output * power off";
          }
        ];
        events = {
          "before-sleep" = "${pkgs.swaylock}/bin/swaylock -f";
          "after-resume" = "${pkgs.sway}/bin/swaymsg output * power on";
        };
      };

      wayland.windowManager.sway = {
        enable = true;
        config = {
          inherit modifier;

          menu = bemenu;
          terminal = "${lib.getExe pkgs.wezterm}";
          keybindings = lib.mkOptionDefault {
            "${modifier}+Shift+e" = "exec ${zenity} --question --text='You pressed the exit shortcut. Do you really want to exit sway? This will end your Wayland session.' && swaymsg exit";
            "${modifier}+p" = "exec ${shotman} --capture window";
            "${modifier}+Shift+p" = "exec ${shotman} --capture region";
            "${modifier}+Ctrl+p" = "exec ${shotman} --capture output";
          };
        };
        extraSessionCommands = ''
                 XKB_DEFAULT_LAYOUT="de,de,us";
                 XKB_DEFAULT_MODEL="pc105";
                 XKB_DEFAULT_VARIANT="neo,,";
                 XKB_DEFAULT_OPTIONS=",,";
          # WLR_RENDERER=vulkan;
        '';
        extraConfig = ''
          exec_always ${ikvm-keymap-switcher}/bin/ikvm-keymap-switcher

          input "type:keyboard" {
            xkb_layout de,de,us
            xkb_model pc105
            xkb_variant neo,,
            xkb_options ,,
          }
        '';
      };
      fonts.fontconfig.enable = true;
      home.packages = with pkgs;
        [
          grim
          imv
          mako
          mpv
          wayland
          wezterm
          wl-clipboard
          xdg-utils
        ]
        ++ (builtins.filter lib.attrsets.isDerivation (builtins.attrValues nerd-fonts));
    };
}
