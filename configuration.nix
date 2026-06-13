{
  config,
  pkgs,
  lib,
  modulesPath,
  ...
}:

let
  # Login script - runs when user logs in
  loginScript = pkgs.writeScript "pam-login" ''
    #!/bin/sh
    # Available variables from PAM:
    # PAM_USER - username
    # PAM_RHOST - remote host (for SSH)
    # PAM_SERVICE - service name (sshd, login, etc)
    # PAM_TTY - terminal
    # PAM_TYPE - session open/close

    logger "PAM Login: user=$PAM_USER service=$PAM_SERVICE from=$PAM_RHOST"

    # Get user info
    USER_HOME=$(getent passwd "$PAM_USER" | cut -d: -f6)
    USER_UID=$(id -u "$PAM_USER")
    USER_GID=$(id -g "$PAM_USER")

    # Mount NFS share for user
    MOUNT_POINT="$USER_HOME/filestore"

    # Create mount point if it doesn't exist
    if [ ! -d "$MOUNT_POINT" ]; then
      mkdir -p "$MOUNT_POINT"
      chown "$USER_UID:$USER_GID" "$MOUNT_POINT"
    fi

    # Mount SMB share
    ${pkgs.cifs-utils}/bin/mount.cifs -o user=hackspacer,pass=caffeine1234,uid=$USER_UID,gid=$USER_GID //10.3.1.6/filestore $MOUNT_POINT

    exit 0
  '';

  # Logout script - runs when user logs out
  logoutScript = pkgs.writeScript "pam-logout" ''
    #!/bin/sh

    logger "PAM Logout: user=$PAM_USER service=$PAM_SERVICE"

    # Get user info
    USER_HOME=$(getent passwd "$PAM_USER" | cut -d: -f6)
    MOUNT_POINT="$USER_HOME/filestore"

    # Unmount SMB share
    if mountpoint -q "$MOUNT_POINT"; then
      # Check if any processes are using the mount
      if ! fuser -m "$MOUNT_POINT" 2>/dev/null; then
        umount "$MOUNT_POINT" 2>/dev/null
        
        if [ $? -eq 0 ]; then
          logger "PAM Logout: Unmounted SMB share for $PAM_USER"
        else
          logger "PAM Logout: Failed to unmount SMB share for $PAM_USER"
        fi
      else
        logger "PAM Logout: Cannot unmount $MOUNT_POINT - still in use by $PAM_USER"
      fi
    fi

    exit 0
  '';
in
{
  imports = [ ./netboot.nix ];

  nixpkgs.config.allowUnfree = true;

  boot.kernelParams = [
    "mitigations=off"
    "shell-on-fail=1"
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # systemd.sleep.settings.Sleep = ''
  #   AllowSuspend=no
  #   AllowHibernation=no
  #   AllowHybridSleep=no
  #   AllowSuspendThenHibernate=no
  # '';

  systemd.services.immediate-shutdown = {
    description = "Immediate Shutdown Script";

    before = [
      "shutdown.target"
      "reboot.target"
      "halt.target"
    ];

    wantedBy = [
      "halt.target"
      "reboot.target"
      "shutdown.target"
    ];

    unitConfig = {
      DefaultDependencies = "no";
    };

    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.coreutils-full}/bin/true";
      ExecStop = "${pkgs.writeShellScriptBin "immediate-shutdown" "echo b > /proc/sysrq-trigger"}/bin/immediate-shutdown";
      RemainAfterExit = "yes";
    };

    enable = true;
  };

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = [
      pkgs.intel-media-driver # LIBVA_DRIVER_NAME=iHD
      pkgs.intel-vaapi-driver # LIBVA_DRIVER_NAME=i965 (older but works better for Firefox/Chromium)
      pkgs.libvdpau-va-gl
    ];
  };

  # boot.initrd.kernelModules = [ "amdgpu" ];

  hardware.firmware = [ pkgs.linux-firmware ];

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  services.xserver = {
    enable = true;
  };

  # Enable the KDE Plasma Desktop Environment.
  services.displayManager.sddm.enable = true;
  services.desktopManager.plasma6.enable = true;

  # Configure keymap in X11
  services.xserver.xkb = {
    layout = "gb";
    variant = "";
  };

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
  };

  programs.firefox.enable = true;

  programs.nix-ld.enable = true;

  # Set your time zone.
  time.timeZone = "Europe/London";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_GB.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_GB.UTF-8";
    LC_IDENTIFICATION = "en_GB.UTF-8";
    LC_MEASUREMENT = "en_GB.UTF-8";
    LC_MONETARY = "en_GB.UTF-8";
    LC_NAME = "en_GB.UTF-8";
    LC_NUMERIC = "en_GB.UTF-8";
    LC_PAPER = "en_GB.UTF-8";
    LC_TELEPHONE = "en_GB.UTF-8";
    LC_TIME = "en_GB.UTF-8";
  };

  # Configure console keymap
  console.keyMap = "uk";

  # # Allow the user to log in as root without a password.
  users.users.root.initialHashedPassword = "";

  # Don't require sudo/root to `reboot` or `poweroff`.
  security.polkit.enable = true;

  # Allow passwordless sudo from nixos user
  security.sudo = {
    enable = true;
    wheelNeedsPassword = false;
  };

  environment.systemPackages = with pkgs; [
    openldap # for ldapsearch
    google-chrome
    # vscode
    # arduino
    # wineWowPackages.stable
    # winetricks
  ];

  # fileSystems."/home" = {
  #   fsType = "nfs4";
  #   device = "10.3.1.6:/mnt/sas-10k/ds-home";
  #   neededForBoot = true;
  # };

  security.pki.certificates = [
    # leighhack.org (Root CA)
    ''
      -----BEGIN CERTIFICATE-----
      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
      fBbCwgkaci4r5pMqKjOy7DHKcoQRerA=
      -----END CERTIFICATE-----
    ''
  ];

  ## Test with:
  # ldapsearch -x -b "dc=ldap,dc=goauthentik,dc=io" -H ldap://10.3.1.36 -D "cn=pgina,dc=ldap,dc=goauthentik,dc=io" -W

  services.sssd = {
    enable = true;
    config = ''
      [sssd]
      config_file_version = 2
      services = nss, pam
      domains = authentik
      debug_level = 6

      [nss]
      filter_users = root,nixbld
      filter_groups = root,wheel,nixbld
      debug_level = 6

      [pam]
      debug_level = 6

      [domain/authentik]
      id_provider = ldap
      auth_provider = ldap
      access_provider = permit

      # Connection
      ldap_uri = ldaps://authentik.int.leighhack.org
      ldap_search_base = dc=ldap,dc=goauthentik,dc=io

      # Bind credentials
      ldap_default_bind_dn = cn=pgina,ou=users,dc=ldap,dc=goauthentik,dc=io
      ldap_default_authtok = pgina

      # Search bases
      ldap_user_search_base = ou=users,dc=ldap,dc=goauthentik,dc=io
      ldap_group_search_base = ou=groups,dc=ldap,dc=goauthentik,dc=io

      # User attributes - matched to Authentik's schema
      ldap_user_object_class = user
      ldap_user_name = cn
      ldap_user_uid_number = uidNumber
      ldap_user_gid_number = gidNumber
      ldap_user_home_directory = homeDirectory
      ldap_user_shell = loginShell
      ldap_user_gecos = displayName

      # CRITICAL: Provide default shell since Authentik doesn't set loginShell
      default_shell = /run/current-system/sw/bin/bash
      fallback_homedir = /home/%u

      # Group attributes
      ldap_group_object_class = group
      ldap_group_name = cn
      ldap_group_gid_number = gidNumber
      ldap_group_member = member

      # Schema
      ldap_schema = rfc2307bis
      ldap_id_mapping = false

      # Don't query rootDSE anonymously
      ldap_disable_rootdse = true

      # TLS settings
      ldap_id_use_start_tls = true
      ldap_tls_reqcert = demand
      ldap_tls_cacert = /etc/static/pki/tls/certs/ca-bundle.crt

      # Timeouts
      ldap_network_timeout = 5
      ldap_opt_timeout = 5

      # Caching
      cache_credentials = true
      enumerate = false
    '';
  };

  security.pam.services = {
    sddm = {
      makeHomeDir = true;

      text = pkgs.lib.mkAfter ''
        session optional ${pkgs.pam}/lib/security/pam_exec.so type=open_session ${loginScript}
        session optional ${pkgs.pam}/lib/security/pam_exec.so type=close_session ${logoutScript}
      '';
    };

    login.makeHomeDir = true;
    sshd.makeHomeDir = true;
  };

  # Keep local users working
  users.mutableUsers = true;

  # Give sudo access to anyone in the Infra LDAP group
  security.sudo.extraRules = [
    {
      groups = [
        "infra"
        "Infra"
      ]; # SSSD will lowercase it
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  environment.plasma6.excludePackages = [ pkgs.kdePackages.baloo ];

  system.stateVersion = config.system.nixos.release;
}
