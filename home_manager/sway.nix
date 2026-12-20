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
    keyboardSettings = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Keyboard settings used for Sway sessions";
    };
    graphicsSettings = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = "Graphics settings used for Sway sessions";
    };
    swaylock = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to enable swaylock and the swayidle screen-lock timers
      '';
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

      # The seat layout list comes from the session keyboard settings. The
      # first entry is Neo; the `us` entry is used for iKVM viewers.
      layouts="''${XKB_DEFAULT_LAYOUT:-de,de,us}"
      variants="''${XKB_DEFAULT_VARIANT:-neo,,}"

      nth() {
        # $1 = comma separated list, $2 = zero based index
        local out=
        local i=0
        for entry in $(echo "$1" | tr , ' '); do
          if [[ $i == "$2" ]]; then out=$entry; fi
          i=$((i + 1))
        done
        echo "$out"
      }

      NEO_INDEX=0
      STD_INDEX=
      i=0
      for entry in $(echo "$layouts" | tr , ' '); do
        if [[ "$entry" == us ]]; then STD_INDEX=$i; fi
        i=$((i + 1))
      done

      set_xwayland() {
        DISPLAY="''${DISPLAY:-:0}" ${pkgs.setxkbmap}/bin/setxkbmap -layout "$1" -variant "$2" >/dev/null 2>&1 || true
      }

      set_layout() {
        local index=$1
        local layout variant
        layout=$(nth "$layouts" "$index")
        variant=$(nth "$variants" "$index")
        # The Wayland seat, for native clients
        ${pkgs.sway}/bin/swaymsg "input type:keyboard xkb_switch_layout $index" >/dev/null
        # XWayland keeps its own XKB and does not follow seat switches
        set_xwayland "$layout" "$variant"
      }

      ${pkgs.sway}/bin/swaymsg -t subscribe -m '["window"]' | ${pkgs.jq}/bin/jq --unbuffered -r '
        select(.change == "focus" or .change == "title") |
        .container |
        select(.focused == true) |
        "\(.app_id // .window_properties.class // "")|\(.name // "")"
      ' | while IFS='|' read -r app title; do
        if [[ "$app" == "google-chrome" && "$title" == "Remote KVM"* ]] || \
           [[ "$title" == *"JViewer"* ]] || \
           [[ "$title" == *"iKVM Viewer"* ]]; then
          if [[ -n "$STD_INDEX" ]]; then
            set_layout "$STD_INDEX"
          else
            # No `us` entry in the seat list (e.g. a stale session env). The
            # iKVM viewer only needs a US keyboard, so give XWayland one.
            ${pkgs.sway}/bin/swaymsg "input type:keyboard xkb_switch_layout $NEO_INDEX" >/dev/null
            set_xwayland us ""
          fi
        else
          set_layout "$NEO_INDEX"
        fi
      done
    '';
  in
    lib.mkIf cfg.enable {
      home.sessionVariables = {
        NIXOS_OZONE_WL = 1;
      };
      programs.swaylock = {
        enable = cfg.swaylock;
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
        timeouts =
          [
            {
              timeout = 600;
              command = "${pkgs.sway}/bin/swaymsg output * power off";
            }
          ]
          ++ lib.optionals cfg.swaylock [
            {
              timeout = 300;
              command = "${pkgs.swaylock}/bin/swaylock -f";
            }
          ];
        events =
          {
            "after-resume" = "${pkgs.sway}/bin/swaymsg output * power on";
          }
          // lib.optionalAttrs cfg.swaylock {
            "before-sleep" = "${pkgs.swaylock}/bin/swaylock -f";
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
          ${cfg.keyboardSettings}
          ${cfg.graphicsSettings}
        '';
        extraConfig = ''
          include /etc/sway/config.d/*

          exec_always ${ikvm-keymap-switcher}/bin/ikvm-keymap-switcher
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
