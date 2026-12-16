{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.caprinters;

  kyoceraPrinter = {
    name = "kyocera5021cdw";
    location = "Yorckstraße 38, Arbeitszimmer";
    deviceUri = "dnssd://Kyocera%20ECOSYS%20P5021cdw._ipp._tcp.local/?uuid=4509a320-0061-004d-0036-0025074fb3d9";
    model = "everywhere";
  };

  canonPrinter = {
    name = "Canon_MF660C_Series_UFR_II";
    model = "CNRCUPSMF660CZK.ppd";
    location = "Ginsterweg 12, Arbeitszimmer";
    deviceUri = "socket://192.168.178.130";
  };
in {
  options.caprinters = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable printer configuration on this computer
      '';
    };

    printers = {
      kyocera.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether to ensure the Kyocera ECOSYS P5021cdw printer
        '';
      };

      canon.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether to ensure the Canon MF660C Series UFR II printer
        '';
      };
    };

    defaultPrinter = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum [
        kyoceraPrinter.name
        canonPrinter.name
      ]);
      default = null;
      description = ''
        Which printer should be the default CUPS printer
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.printing = {
      enable = true;
      drivers = with pkgs;
        lib.optionals cfg.printers.canon.enable [
          canon-cups-ufr2
          mf660cppd
        ];
    };

    hardware.printers = {
      ensurePrinters =
        lib.optional cfg.printers.kyocera.enable kyoceraPrinter
        ++ lib.optional cfg.printers.canon.enable canonPrinter;
      ensureDefaultPrinter = cfg.defaultPrinter;
    };
  };
}
