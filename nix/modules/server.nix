{
  pkgs,
  config,
  gitUser,
  ...
}: {
  # Shared NixOS server config (boot, users, locale, security, auto-updates)

  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 5;
  boot.loader.efi.canTouchEfiVariables = true;

  i18n = {
    defaultLocale = "en_GB.UTF-8";
    supportedLocales = ["en_GB.UTF-8/UTF-8"];
  };

  # SSH hardening
  services.openssh = {
    enable = true;
    ports = [22];
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
      X11Forwarding = false;
      AllowUsers = ["chloe"];
    };
  };

  environment.systemPackages = [pkgs.ghostty.terminfo];

  # Dotfile scripts shared with macOS start with #!/bin/dash (fast startup).
  systemd.tmpfiles.rules = ["L+ /bin/dash - - - - ${pkgs.dash}/bin/dash"];
  networking.firewall.enable = true;

  # fail2ban: 1 retry = permanent ban for SSH
  services.fail2ban = {
    enable = true;
    bantime = "1h";
    ignoreIP = [
      "127.0.0.1/8"
      "::1"
      "100.64.0.0/10"
    ];
    jails.sshd.settings = {
      enabled = true;
      port = "22";
      maxretry = 1;
      bantime = "-1";
      findtime = 1800;
    };
  };

  # Security-only auto-updates
  programs.git = {
    enable = true;
    config = {
      safe.directory = "${config.server.repoRoot}";
      user = gitUser;
    };
  };

  # Auto-updates with nixpkgs security patches
  system.autoUpgrade = {
    enable = true;
    flake = "${config.server.repoRoot}/nix#${config.networking.hostName}";
    dates = "03:30";
    flags = [
      "--print-build-logs"
      "--update-input"
      "nixpkgs"
      "--update-input"
      "nixpkgs-unstable"
    ];
    allowReboot = true;
  };
}
