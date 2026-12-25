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
    # Member hosts need ADS support for `net ads` (DNS registration); the stock
    # package builds with `--without-ads`, so enable LDAP/ADS here. Keep it as
    # the service package so callers can use `config.services.samba.package`.
    services.samba.package = pkgs.samba4.override {
      enableLDAP = true;
    };
    environment.systemPackages = [
      config.services.samba.package
      pkgs.cifs-utils
      pkgs.keyutils
    ];

    # Kernel CIFS mounts with sec=krb5 need request-key to call cifs.upcall.
    # NixOS does not install that upcall configuration, and the kernel invokes
    # /sbin/request-key directly, so provide both.
    environment.etc."request-key.conf".text = ''
      create cifs.spnego * * ${lib.getBin pkgs.cifs-utils}/sbin/cifs.upcall %k
      create cifs.idmap * * ${lib.getBin pkgs.cifs-utils}/sbin/cifs.idmap %k
    '';
    systemd.tmpfiles.rules = [
      "L /sbin - - - - /run/current-system/sw/sbin"
    ];

    # smbclient's bundled Heimdal reads the Kerberos ccache from KRB5CCNAME.
    # SSSD's KCM ticket is not readable by that Heimdal build, so keep the
    # Kerberos ticket in a FILE ccache on plain members: smbclient then picks
    # up the ticket automatically and authenticates via Kerberos, no prompt.
    # SSSD 2.13 replaced krb5_ccache_type with krb5_ccname_template; the old
    # option is ignored and silently falls back to a KCM cache.
    services.sssd.settings."domain/windows.catbertsen.de".krb5_ccname_template = lib.mkForce "FILE:/tmp/krb5cc_%U";
    security.krb5.settings.libdefaults.default_ccache_name = lib.mkForce "FILE:/tmp/krb5cc_%{uid}";
    # Browsers on domain members use the system GSSAPI ticket cache. Do not
    # canonicalize host names: keycloak.catbertsen.de is a CNAME to hydra, so
    # reverse lookup would request HTTP/hydra instead of
    # HTTP/keycloak.catbertsen.de and Keycloak would reject the ticket.
    security.krb5.settings.libdefaults.dns_canonicalize_hostname = lib.mkForce "false";
    security.krb5.settings.domain_realm = {
      ".catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
      "catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
      "keycloak.catbertsen.de" = "WINDOWS.CATBERTSEN.DE";
    };
    # SSSD handles Kerberos itself; pam-krb5 additionally overwrites
    # KRB5CCNAME with a KCM cache during login.
    security.pam.krb5.enable = lib.mkForce false;
    # Try AD authentication first so a successful login creates Christian's
    # Kerberos ticket. pam_unix remains a `sufficient` fallback, so a local
    # password still logs in when the domain or a DC is unreachable.
    security.pam.services.login.rules.auth.sss.order =
      config.security.pam.services.login.rules.auth.unix.order - 100;
    # Do not start SSSD's KCM service; the CIFS/Heimdal clients need a FILE
    # ccache, and KCM tickets survive reboots and get reused by SSSD.
    services.sssd.kcm = lib.mkForce false;

    # File servers get their smb.conf from the NixOS Samba module; only write
    # the client-only configuration on hosts without a Samba server.
    environment.etc."samba/smb.conf".text = lib.mkIf (!config.services.samba.enable) ''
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
