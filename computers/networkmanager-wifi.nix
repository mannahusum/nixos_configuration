{
  config,
  lib,
  ...
}: let
  # Section name == NetworkManager connection name == .nmconnection file name.
  wifiConnections = [
    "79DACHBODEN5"
    "AndroidAP2099"
    "FRITZ!Box 6591 Cable VI"
    "FRITZ!Box 6860 IT"
    "Ginsterweg12Lorenzen"
    "Vodafone-799722"
    "WLAN-Verbindung 1"
  ];

  fields = [
    "ssid"
    "psk"
    "uuid"
  ];

  # A secret per connection/field, e.g. "Ginsterweg12Lorenzen/psk".
  secretFor = name: field: {
    name = "${name}/${field}";
    value = {
      sopsFile = ./wifi.yaml;
      owner = "root";
      group = "root";
      mode = "0600";
    };
  };

  # One template per connection; NetworkManager's file format is recreated
  # from the decrypted wifi.yaml values at activation.
  templateFor = name: {
    name = "networkmanager-wifi-${name}";
    value = {
      owner = "root";
      group = "root";
      mode = "0600";
      content = ''
        [connection]
        id=${name}
        uuid=${config.sops.placeholder."${name}/uuid"}
        type=wifi
        interface-name=wlp1s0

        [wifi]
        mode=infrastructure
        ssid=${config.sops.placeholder."${name}/ssid"}

        ${lib.optionalString (name != "WLAN-Verbindung 1") ''
          [wifi-security]
          auth-alg=open
          key-mgmt=wpa-psk
          psk=${config.sops.placeholder."${name}/psk"}

        ''}
        [ipv4]
        method=auto

        [ipv6]
        addr-gen-mode=default
        method=auto

        [proxy]
      '';
    };
  };
in {
  sops.secrets = lib.listToAttrs (
    lib.concatMap (name: map (field: secretFor name field) fields) wifiConnections
  );
  sops.templates = lib.listToAttrs (map templateFor wifiConnections);

  # Symlink the rendered templates into NetworkManager's connection directory,
  # exactly as the manually created *.nmconnection files were laid out.
  # tmpfiles needs C-style escaping for spaces in connection names.
  systemd.tmpfiles.rules = map (name: let
    escape = s: builtins.replaceStrings [" "] ["\\x20"] s;
    target = "/etc/NetworkManager/system-connections/${name}.nmconnection";
    source = config.sops.templates."networkmanager-wifi-${name}".path;
  in "L+ ${escape target} - - - - ${escape source}")
  wifiConnections;
}
