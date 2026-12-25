inputs { site }

let backup = fun destination time =>
  {
    argv = ["svc", "backup", destination, "all"],
    inputs = ["svc-config"],
    schedule = time & { missed = 'Skip },

    wants = ["network-online"],
    requires = ["vault-agent"],
    environmentFile = "%{site.secrets}/restic/%{destination}.env",
    cache = { name = "restic", variable = "RESTIC_CACHE_DIR" },
    timeoutSeconds = 43200,
    stopTimeoutSeconds = 1800,
  }
in
{
  jobs.backup =
    backup "local" { hour = 5 }
    & {
      mounts = [site.data, site.backup],
    },
  jobs."backup-remote" =
    backup "remote" { day = 'Mon, hour = 5, minute = 5 }
    & {
      after = ["backup"],
      mounts = [site.data],
    },
}
