{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cawayland;

  windows-theme-gtk = pkgs.stdenv.mkDerivation {
    name = "B00merang-Project-Windows-Theme";
    version = "3.2.1";

    src = pkgs.fetchFromGitHub {
      owner = "B00merang-Project";
      repo = "Windows-10";
      rev = "3.2.1";
      hash = "sha256-O8sKYHyr1gX1pQRTTSw/kHREJ5MujbVjmLHJHbrUcRM=";
    };

    installPhase = ''
      mkdir -p "$out/share/themes/Windows-10"
      cp -r * "$out/share/themes/Windows-10"
    '';
  };

  windows-theme-icons = pkgs.stdenv.mkDerivation {
    name = "B00merang-Project-Windows-Icons";
    version = "1.0";

    src = pkgs.fetchFromGitHub {
      owner = "B00merang-Artwork";
      repo = "Windows-10";
      rev = "1.0";
      hash = "sha256-Yz6a7FcgPfzz4w8cKp8oq7/usIBUUZV7qhVmDewmzrI=";
    };

    installPhase = ''
      mkdir -p "$out/share/icons/Windows-10"
      cp -r * "$out/share/icons/Windows-10"
    '';
  };
  # my-windows11-latin-fonts = pkgs.stdenvNoCC.mkDerivation {
  #   pname = "windows11-latin-fonts";
  #   version = "1";
  #   src = pkgs.requireFile {
  #     url = "Via script from C:\\Windows\\fonts";
  #     sha256 = "1npq2zrdbmrqjp9slw3sfkz10wqr4cbxrq3sr50magr63d5gdghy";
  #   };
  # };
in {
  imports = [
    ./users.nix
  ];

  options.cawayland = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether you want to run display manager and user guis in wayland
      '';
    };
    displayManager = lib.mkOption {
      type = lib.types.enum ["regreet" "gdm"];
      default = "regreet";
      description = ''
        Which displayManager to use for login
      '';
    };
    keyboardSettings = lib.mkOption {
      type = lib.types.str;
      default = ''
        export XKB_DEFAULT_LAYOUT="de,de,us"
        export XKB_DEFAULT_MODEL="pc105"
        export XKB_DEFAULT_VARIANT="neo,,"
        export XKB_DEFAULT_OPTIONS=",,"
      '';
      description = ''
        Keyboard settings used for Christian's Sway session
      '';
    };
    greeterKeyboardSettings = lib.mkOption {
      type = lib.types.str;
      default = config.cawayland.keyboardSettings;
      description = ''
        Keyboard settings used for the greetd login session; defaults to the
        same as Christian's Sway
      '';
    };
    graphicsSettings = lib.mkOption {
      type = lib.types.str;
      default = "";
      description = ''
        Graphics settings used for wayland sessions, e.g. a dedicate graphics card
      '';
    };
    gnomeAutoSuspend = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether GNOME suspends the machine after it has been idle on AC or
        battery power. Disable this on unattended machines such as file servers.
      '';
    };
    gnomeSuspendOnAc = lib.mkOption {
      type = lib.types.bool;
      default = cfg.gnomeAutoSuspend;
      description = ''
        Whether GNOME suspends the machine after it has been idle on AC power.
        Defaults to `gnomeAutoSuspend`, so per-power-state overrides can be set
        independently.
      '';
    };
    gnomeSuspendOnBattery = lib.mkOption {
      type = lib.types.bool;
      default = cfg.gnomeAutoSuspend;
      description = ''
        Whether GNOME suspends the machine after it has been idle on battery
        power. Defaults to `gnomeAutoSuspend`.
      '';
    };
    gnomePowerButtonAction = lib.mkOption {
      type = lib.types.enum ["suspend" "hibernate" "interactive" "nothing"];
      default = "suspend";
      description = ''
        What GNOME does when the power button is pressed. Set to "nothing" on
        machines where the power button is used to wake the machine from
        sleep, so that waking does not immediately suspend it again.
      '';
    };
  };

  config = lib.mkIf cfg.enable (let
    mybackgroundSource = builtins.fetchurl {
      url = "https://upload.wikimedia.org/wikipedia/commons/0/00/Husum-NordseeMuseum_Nissenhaus.jpg";
      sha256 = "0b4qqmiz5lbqizhf2kfc2x22im59nvi0672cn3aanybmbm0vm3g7";
    };
    # regreet's GTK media backend fails to set up a JPEG stream
    # (`gtk_gst_media_file_source_setup_cb: assertion 'stream != NULL'`) and
    # then crashes in GDK Wayland's SHM surface; a PNG decodes fine, so convert
    # the wallpaper at build time.
    mybackground =
      pkgs.runCommand "greetd-background.png" {
        nativeBuildInputs = [pkgs.imagemagick];
      } ''
        ${pkgs.imagemagick}/bin/magick convert ${mybackgroundSource} "$out"
      '';
    myregreetconfig = {
      background = {
        path = "${mybackground}";
        fit = "Contain";
      };
      GTK = {
        application_prefer_dark_theme = false;
        cursor_theme_name = lib.mkForce "SolArc";
        font_name = lib.mkForce "FiraCode Nerd Font 11";
        icon_theme_name = lib.mkForce "SolArc";
        theme_name = lib.mkForce "SolArc";
      };
    };

    myswayconfig = pkgs.writeText "greetd-sway-config" ''
      # `-l` activates layer-shell mode. Notice that `swaymsg exit` will run after gtkgreet.
      exec "${pkgs.lib.getExe' pkgs.coreutils "sleep"} 0.5 && ${pkgs.lib.getExe' pkgs.regreet "regreet"} 2> /var/log/regreet/stderr.log; swaymsg exit"

      bindsym Mod4+shift+e exec swaynag \
      -t warning \
      -m 'What do you want to do?' \
      -b 'Poweroff' 'systemctl poweroff' \
      -b 'Reboot' 'systemctl reboot'

      include /etc/sway/config.d/*
    '';
    myswaycommand = pkgs.writeShellScriptBin "mysway" ''
      # regreet loads its background through glycin. The glycin loaders and the
      # bubblewrap sandbox helper are not part of regreet's closure, so without
      # them glycin fails and regreet falls back to GTK's GStreamer media source,
      # which leaks one file descriptor per repaint (it reopens the image every
      # frame) and eventually dies when the FD limit is reached.
      export GLYCIN_DATA_DIR="${pkgs.glycin-loaders}/share"
      export XDG_DATA_DIRS="${pkgs.glycin-loaders}/share:''${XDG_DATA_DIRS:-/run/current-system/sw/share}"
      export PATH="${pkgs.bubblewrap}/bin:$PATH"
      ${cfg.greeterKeyboardSettings}
      ${cfg.graphicsSettings}
      exec ${pkgs.sway.out}/bin/sway --config ${myswayconfig} --unsupported-gpu
    '';
  in
    lib.mkMerge [
      (lib.mkIf (cfg.displayManager == "regreet") {
        programs.sway = {
          enable = true;
          wrapperFeatures.gtk = true;
        };
        environment.etc."greetd/environments".text = ''
          sway
        '';
        services.greetd = {
          enable = true;
          settings = {
            default_session.command = "${myswaycommand.out}/bin/mysway";
          };
        };
        services.displayManager.regreet = {
          enable = true;
          settings = myregreetconfig;
        };
        causers = {
          defaultPinentry = "bemenu";
          ui = true;
        };
      })
      (lib.mkIf (cfg.displayManager == "gdm") {
        services = {
          displayManager = {
            gdm.enable = true;
            sessionPackages = [
              (
                (
                  pkgs.writeTextDir "share/wayland-sessions/sway.desktop" ''                    [Desktop Entry]
                    Name=Sway
                    Comment=Sway run from a login shell
                    Exec=${pkgs.dbus}/bin/dbus-run-session -- bash -l -c sway
                    Type=Application''
                ).overrideAttrs (oldAttrs: {
                  passthru = {
                    providedSessions = ["sway"];
                  };
                })
              )
            ];
          };
          desktopManager.gnome.enable = true;
        };
        causers = {
          defaultPinentry = "gnome3";
          ui = true;
        };
        fonts.packages = with pkgs; [
          corefonts
          vista-fonts
          noto-fonts
          noto-fonts-cjk-sans
          noto-fonts-color-emoji
          liberation_ttf
          liberation-sans-narrow
          carlito
          caladea
          gelasio
          comic-relief
          fira-code
          fira-code-symbols
          mplus-outline-fonts.githubRelease
          dina-font
          proggyfonts
          cascadia-code
        ];
        environment.systemPackages = with pkgs; let
          arcmenu70 = pkgs.gnomeExtensions.arcmenu.overrideAttrs (oldAttrs: rec {
            version = "70.0";
            src = pkgs.fetchFromGitLab {
              owner = "arcmenu";
              repo = "ArcMenu";
              rev = "v${version}";
              hash = "sha256-ir+N1SaR8g+b4CUW0VcTE3PLd7aUGz2coCDqgtZVT/A=";
            };
          });
        in [
          adwaita-icon-theme
          gjs
          gnomeExtensions.appindicator
          arcmenu70
          scantpaper
          papers
          imagemagick
          sane-backends
          sane-airscan
          gnomeExtensions.dash-to-panel
          gnomeExtensions.desktop-icons-ng-ding
          # gnomeExtensions.topiconsfix
          gnomeExtensions.user-themes
          gnome-menus
          gnome-settings-daemon
          gnome-tweaks
          libreoffice
          pavucontrol
          windows-theme-gtk
          windows-theme-icons
          (writeShellApplication {
            name = "switchLogin";
            text = ''
              gdbus call \
                  --system \
                  --object-path /org/gnome/DisplayManager/LocalDisplayFactory \
                  --dest org.gnome.DisplayManager \
                  --method org.gnome.DisplayManager.LocalDisplayFactory.CreateTransientDisplay \
                  > /dev/null
            '';
            runtimeInputs = [
              gawk
              glib
              gnugrep
              systemd
            ];
          })
        ];
        programs = {
          dconf = {
            enable = true;
            # GDM's greeter uses its own dconf profile, not the `user` profile,
            # so the settings below must also be written there. Otherwise the
            # greeter's gsd-power keeps GNOME's default (idle-suspend on AC).
            profiles.gdm.databases = [
              {
                settings."org/gnome/settings-daemon/plugins/power" = {
                  sleep-inactive-ac-type =
                    if cfg.gnomeSuspendOnAc
                    then "suspend"
                    else "nothing";
                  sleep-inactive-battery-type =
                    if cfg.gnomeSuspendOnBattery
                    then "suspend"
                    else "nothing";
                  sleep-inactive-ac-timeout = lib.gvariant.mkInt32 (
                    if cfg.gnomeSuspendOnAc
                    then 900
                    else 0
                  );
                  sleep-inactive-battery-timeout = lib.gvariant.mkInt32 (
                    if cfg.gnomeSuspendOnBattery
                    then 900
                    else 0
                  );
                };
              }
            ];
            profiles.user.databases = [
              {
                # lockAll = true; # prevents overriding
                settings = {
                  "org/gnome/settings-daemon/plugins/housekeeping" = {
                    "donation-reminder-enabled" = false;
                  };
                  "org/gnome/settings-daemon/plugins/power" = {
                    sleep-inactive-ac-type =
                      if cfg.gnomeSuspendOnAc
                      then "suspend"
                      else "nothing";
                    sleep-inactive-battery-type =
                      if cfg.gnomeSuspendOnBattery
                      then "suspend"
                      else "nothing";
                    power-button-action = cfg.gnomePowerButtonAction;
                  };
                  "org/gnome/shell" = {
                    enabled-extensions = [
                      "appindicatorsupport@rgcjonas.gmail.com"
                      "dash-to-panel@jderose9.github.com"
                      "arcmenu@arcmenu.com"
                      "ding@rastersoft.com"
                      # "topiconsfix@aleskva@devnullmail.com"
                      "user-theme@gnome-shell-extensions.gcampax.github.com"
                    ];
                    favorite-apps = [
                      "org.gnome.Nautilus.desktop"
                      "google-chrome.desktop"
                      "firefox.desktop"
                      "thunderbird.desktop"
                      "startcenter.desktop"
                      "org.scantpaper.desktop"
                      "org.gnome.Papers.desktop"
                      "Alacritty.desktop"
                      "neovide.desktop"
                      "com.naps2.Naps2.desktop"
                    ];
                  };
                  "org/gnome/shell/extensions/arcmenu" = {
                    position-in-panel = "Left";
                    multi-monitor = true;
                    menu-layout = "Windows";
                    menu-button-appearance = "Icon";
                    windows-layout-extra-shortcuts = lib.gvariant.mkArray [
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "org.gnome.Nautilus.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "google-chrome.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "firefox.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "startcenter.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "thunderbird.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "org.scantpaper.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "org.gnome.Papers.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "Alacritty.desktop"))
                      (lib.gvariant.mkDictionaryEntry "id" (lib.gvariant.mkVariant "org.gnome.Settings.desktop"))
                    ];
                    update-notifier-project-version = lib.gvariant.mkInt32 69;
                  };
                  "org/gnome/shell/extensions/topicons" = {
                    tray-pos = "Center";
                    tray-order = "2";
                  };
                  "org/gnome/shell/extensions/dash-to-panel" = {
                    extended-version = lib.gvariant.mkInt32 72;
                    dot-style-focused = "DOTS";
                    dot-style-unfocused = "METRO";
                    multi-monitors = false;
                    panel-anchors = lib.gvariant.mkDictionaryEntry "LGD-0x100000a1" (lib.gvariant.mkVariant "MIDDLE");
                    panel-element-positions = ''{"LGD-0x100000a1":[{"element":"showAppsButton","visible":false,"position":"stackedTL"},{"element":"activitiesButton","visible":false,"position":"stackedTL"},{"element":"leftBox","visible":true,"position":"stackedTL"},{"element":"taskbar","visible":true,"position":"stackedTL"},{"element":"centerBox","visible":true,"position":"stackedBR"},{"element":"rightBox","visible":true,"position":"stackedBR"},{"element":"dateMenu","visible":true,"position":"stackedBR"},{"element":"systemMenu","visible":true,"position":"stackedBR"},{"element":"desktopButton","visible":true,"position":"stackedBR"}],"FUS-YV9S836192":[{"element":"showAppsButton","visible":false,"position":"stackedTL"},{"element":"activitiesButton","visible":false,"position":"stackedTL"},{"element":"leftBox","visible":true,"position":"stackedTL"},{"element":"taskbar","visible":true,"position":"stackedTL"},{"element":"centerBox","visible":true,"position":"stackedBR"},{"element":"rightBox","visible":true,"position":"stackedBR"},{"element":"dateMenu","visible":true,"position":"stackedBR"},{"element":"systemMenu","visible":true,"position":"stackedBR"},{"element":"desktopButton","visible":true,"position":"stackedBR"}],"FUS-YV9S827794":[{"element":"showAppsButton","visible":false,"position":"stackedTL"},{"element":"activitiesButton","visible":false,"position":"stackedTL"},{"element":"leftBox","visible":true,"position":"stackedTL"},{"element":"taskbar","visible":true,"position":"stackedTL"},{"element":"centerBox","visible":true,"position":"stackedBR"},{"element":"rightBox","visible":true,"position":"stackedBR"},{"element":"dateMenu","visible":true,"position":"stackedBR"},{"element":"systemMenu","visible":true,"position":"stackedBR"},{"element":"desktopButton","visible":true,"position":"stackedBR"}]}'';
                    panel-position = "BOTTOM";
                    location-clock = "STATUSRIGHT";
                  };
                  "org/gnome/shell/extensions/user-theme" = {
                    name = "Windows-10";
                  };
                  "org/gnome/shell" = {
                    welcome-dialog-last-shown-version = "49.2";
                  };
                  "org/gnome/desktop/a11y" = {
                    always-show-universal-access-status = true;
                  };
                  "org/gnome/desktop/a11y/applications" = {
                    screen-keyboard-enabled = true;
                  };
                  "org/gnome/desktop/interface" = {
                    gtk-theme = "Windows-10";
                    icon-theme = "Windows-10";
                    toolkit-accessibility = true;
                  };
                  "org/gnome/desktop/wm/preferences" = {
                    button-layout = ":minimize,maximize,close";
                  };
                };
              }
            ];
          };
          gnome-disks.enable = true;
          thunderbird.enable = true;
        };
      })
      {
        programs = {
          ausweisapp = {
            enable = true;
            openFirewall = true;
          };
          browserpass.enable = true;
          system-config-printer.enable = true;
          traceroute.enable = true;
          wshowkeys.enable = true;
          # Keycloak offers Kerberos/SPNEGO via its HTTP service principal.
          # Both browsers use the GSSAPI ticket that SSSD puts in the FILE
          # ccache (see modules/samba-client.nix); only the domain is trusted.
          firefox = {
            enable = true;
            preferences = {
              "network.negotiate-auth.trusted-uris" = ".catbertsen.de";
              "network.negotiate-auth.delegation-uris" = ".catbertsen.de";
              "network.negotiate-auth.allow-proxies" = true;
              "network.negotiate-auth.allow-non-fqdn" = false;
            };
          };
          google-chrome = {
            enable = true;
            # Chrome reads the SPNEGO allowlist from its managed policies, which
            # also apply when the browser comes from home-manager (chrome.nix).
            policies = {
              AuthServerAllowlist = "*.catbertsen.de";
              AuthNegotiateDelegateAllowlist = "*.catbertsen.de";
              # keycloak.catbertsen.de is a CNAME to hydra, and Keycloak expects
              # HTTP/keycloak.catbertsen.de. Skip Chrome's canonical-name lookup
              # so it requests the host from the URL instead of HTTP/hydra.
              DisableAuthNegotiateCnameLookup = true;
              # Chrome dlopens the GSSAPI library by name; point it at the
              # Kerberos library in the Nix store so Negotiate really works.
              GSSAPILibraryName = "${lib.getLib pkgs.krb5}/lib/libgssapi_krb5.so.2";
            };
          };
        };
        environment = {
          sessionVariables.NIXOS_OZONE_WL = "1";
          systemPackages = with pkgs; [
            wdisplays
            # solarc-gtk-theme
            fira-code
          ];
        };

        # nixpkgs.config.pulseaudio = true;
      }
    ]);
}
