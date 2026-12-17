{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.casmbclient;
in {
  options.casmbclient = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this host should get a Samba client configuration
        (smbclient) for the AD domain. Only set this on domain members that
        are neither file servers nor domain controllers.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.samba];

    # smbclient's bundled Heimdal reads the Kerberos ccache from KRB5CCNAME.
    # SSSD's KCM ticket is not readable by that Heimdal build, so keep the
    # Kerberos ticket in a FILE ccache on plain members: smbclient then picks
    # up the ticket automatically and authenticates via Kerberos, no prompt.
    services.sssd.settings."domain/windows.catbertsen.de".krb5_ccache_type = "FILE";
    security.krb5.settings.libdefaults.default_ccache_name = lib.mkForce "FILE:/tmp/krb5cc_%{uid}";

    environment.etc."samba/smb.conf".text = ''
      # Samba client configuration for AD domain members that are not file
      # servers or domain controllers. Kerberos authentication is used when a
      # ticket exists (the desired behaviour); NTLM is the fallback.
      [global]
        workgroup = CATA
        realm = WINDOWS.CATBERTSEN.DE
        client use kerberos = desired
        client min protocol = SMB3
        client max protocol = SMB3
        client signing = auto
    '';
  };
}
