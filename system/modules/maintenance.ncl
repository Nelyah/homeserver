inputs { site }

let task = fun destination args time =>
  {
    argv = args,
    schedule = time & { missed = 'CatchUpOnce },
    environmentFile = "%{site.secrets}/restic/%{destination}.env",
    wants = ["network-online", "vault-agent"],
    mounts = if destination == "local" then [site.backup] else [],
    timeoutSeconds = 43200,
    onFailure = "pushover-notify",
  }
in
let local = task "local" in
let remote = task "remote" in
{
  directories.restic = { path = "/var/lib/restic", mode = "0700" },
  scripts."restic-subset" = import "scripts/restic-subset" as 'Text,

  jobs = {
    "check-backup" = local ["restic", "check"] { dayOfMonth = 2, hour = 2 },
    "check-backup-remote" = remote ["restic", "check"] { dayOfMonth = 2, hour = 12 },

    "prune-backup" = local ["restic", "prune"] { day = 'Sun, hour = 3 },
    "prune-backup-remote" = remote ["restic", "prune", "--max-unused", "10%"] { dayOfMonth = 8, hour = 12 },

    "check-backup-data" = local ["restic-subset", "local"] { dayOfMonth = 15, hour = 2 },
    "check-backup-data-remote" = remote ["restic-subset", "remote"] { dayOfMonth = 15, hour = 12 },
  },
}
