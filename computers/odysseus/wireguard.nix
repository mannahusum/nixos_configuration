{
  config,
  lib,
  ...
}: let
  name = "WG_Yorckstraße";
  peerPublicKey = "dT2h8g8vXp4qrKyUlJynQbWbsT/1X38LAOk3JPPO/EE=";
in {
  # The WireGuard keys live in odysseus/secrets.yaml (see sops.nix).
  sops.templates."networkmanager-wireguard-${name}" = {
    owner = "root";
    group = "root";
    mode = "0600";
    content = ''
      [connection]
      id=${name}
      uuid=ad8e42d6-0d6b-4a25-ae96-f5b924cf1baf
      type=wireguard
      interface-name=wg0
      autoconnect=false

      [wireguard]
      private-key=${config.sops.placeholder."wireguard/private"}
      private-key-flags=0

      [wireguard-peer.${peerPublicKey}]
      endpoint=ebs00du69jjlsntx.myfritz.net:57918
      preshared-key=${config.sops.placeholder."wireguard/preshared"}
      preshared-key-flags=0
      allowed-ips=192.168.10.0/24;0.0.0.0/0;fd08:42cb:60d6::/64;::/0;
      persistent-keepalive=25

      [ipv4]
      method=manual
      address1=192.168.10.202/24
      dns=192.168.10.1
      dns-search=fritz.box

      [ipv6]
      method=manual
      address1=fd08:42cb:60d6::202/64
      dns=fd08:42cb:60d6::2e91:abff:fe94:6677
      dns-search=fritz.box

      [proxy]
    '';
  };

  systemd.tmpfiles.rules = [
    "L+ /etc/NetworkManager/system-connections/${name}.nmconnection - - - - ${config.sops.templates."networkmanager-wireguard-${name}".path}"
  ];
}
