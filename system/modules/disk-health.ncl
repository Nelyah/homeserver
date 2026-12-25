inputs { pkgs }

let check = fun kind time =>
  {
    argv = ["disk-health", kind],
    schedule = time & { missed = 'CatchUpOnce, hour = 0 },
    onFailure = "pushover-notify",
  }
in
{
  packages = [pkgs.bash, pkgs.coreutils, pkgs.jq, pkgs.smartmontools, pkgs.util-linux],
  directories."disk-health".path = "/var/lib/disk-health",
  scripts."disk-health" = import "scripts/disk-health" as 'Text,
  jobs = {
    "disk-health-quick" = check "quick" {},
    "disk-health-short" = check "short" { day = 'Mon },
    "disk-health-long" = check "long" { dayOfMonth = 1, months = [1, 7] },
  },
}
