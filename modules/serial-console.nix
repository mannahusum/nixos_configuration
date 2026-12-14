{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.caserialconsole;
in {
  options.caserialconsole = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable a serial console on this computer
      '';
    };
    consoleDevice = lib.mkOption {
      type = lib.types.enum ["ttyS0" "ttyS1"];
      default = "ttyS0";
      description = ''
        Which device to connect the serial console to
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # Enable serial console on ttyS0
    boot.kernelParams = [
      "console=${cfg.consoleDevice},115200"
    ];

    # Disable the upstream getty module's automatic configuration for serial-getty@
    # This prevents conflicts with our custom configuration
    systemd.services."serial-getty@" = {
      enable = false;
    };

    # Configure our own serial-getty@ttyS0 service
    systemd.services."serial-getty@${cfg.consoleDevice}" = {
      enable = true;
      wantedBy = ["getty.target"];
      after = ["systemd-user-sessions.service"];
      wants = ["systemd-user-sessions.service"];
      serviceConfig = {
        Type = "idle";
        Restart = "always";
        Environment = "TERM=xterm-256color";
        ExecStart = "${pkgs.util-linux}/bin/agetty --login-program ${pkgs.shadow}/bin/login --noclear --keep-baud ${cfg.consoleDevice} 115200,57600,38400,9600 vt220";
        UtmpIdentifier = "${cfg.consoleDevice}";
        StandardInput = "tty";
        StandardOutput = "tty";
        TTYPath = "/dev/${cfg.consoleDevice}";
        TTYReset = "yes";
        TTYVHangup = "yes";
        IgnoreSIGPIPE = "no";
        SendSIGHUP = "yes";
      };
    };

    # Enable early console output during boot
    #boot.consoleLogLevel = 7;  # Show all kernel messages
  };
}
