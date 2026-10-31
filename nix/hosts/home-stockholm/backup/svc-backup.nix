# Run scheduled backups via the `svc` CLI (replaces legacy backup/restore scripts)
{
  pkgs,
  lib,
  config,
  ...
}: let
  services = config.homeserver.services;
  selected = lib.filterAttrs (
    _: svc: (svc.backup or null) != null && (svc.backup.enable or false)
  ) services;

  secretsRoot = config.homeserver.paths.secretsRoot;
  resticEnv = env: "${secretsRoot}/restic/${env}.env";
  resticCacheDirectory = "restic";
  resticCachePath = "/var/cache/${resticCacheDirectory}";

  svcPackage = import ./svc {inherit pkgs;};
  svcBin = "${svcPackage}/bin/svc";
in {
  homeserver.vault.secrets = {
    restic-local = {
      template = ''
        {{ with secret "homeserver_secrets/data/restic" -}}
        RESTIC_PASSWORD={{ .Data.data.LOCAL_PASSWD }}
        RESTIC_REPOSITORY=${config.homeserver.backupDrive}/backups
        {{ end -}}
      '';
      destination = "restic/local.env";
    };
    restic-remote = {
      template = ''
        {{ with secret "homeserver_secrets/data/restic" -}}
        RESTIC_PASSWORD={{ .Data.data.REMOTE_PASSWD }}
        RESTIC_REPOSITORY={{ .Data.data.REMOTE_ADDR }}:/home/chloe/USB/backups
        {{ end -}}
      '';
      destination = "restic/remote.env";
    };
  };

  assertions =
    lib.mapAttrsToList (name: svc: {
      assertion =
        (svc.backup.paths or []) != []
        || (((svc.backup.kubernetes or null) != null)
          && ((svc.backup.kubernetes.pvcs or []) != []));
      message = "Service '${name}' has backup.enable = true but backup.paths and backup.kubernetes.pvcs are both empty.";
    })
    selected;

  systemd.services = {
    backup = {
      description = "Restic backup (local)";
      restartIfChanged = false;
      after = ["network-online.target" "vault-agent.service"];
      wants = ["network-online.target" "vault-agent.service"];
      requires = ["vault-agent.service"];
      environment.RESTIC_CACHE_DIR = resticCachePath;
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = "12h";
        TimeoutStopSec = "30m";
        CacheDirectory = resticCacheDirectory;
        EnvironmentFile = resticEnv "local";
      };
      script = "${svcBin} backup local all";
    };

    backup-remote = {
      description = "Restic backup (remote)";
      restartIfChanged = false;
      after = ["network-online.target" "vault-agent.service" "backup.service"];
      wants = ["network-online.target" "vault-agent.service"];
      requires = ["vault-agent.service"];
      environment.RESTIC_CACHE_DIR = resticCachePath;
      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = "12h";
        TimeoutStopSec = "30m";
        CacheDirectory = resticCacheDirectory;
        EnvironmentFile = resticEnv "remote";
      };
      script = "${svcBin} backup remote all";
    };
  };

  systemd.timers = {
    backup = {
      wantedBy = ["timers.target"];
      unitConfig.X-OnlyManualStart = true;
      timerConfig = {
        OnCalendar = "05:00";
        Persistent = false;
      };
    };

    backup-remote = {
      wantedBy = ["timers.target"];
      unitConfig.X-OnlyManualStart = true;
      timerConfig = {
        OnCalendar = "Mon 05:05";
        Persistent = false;
      };
    };
  };
}
