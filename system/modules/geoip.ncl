inputs { pkgs }

{
  # Seed the database before workloads mount it, then refresh it weekly.
  setup = {
    packages = [pkgs.mmdb-bin],
    directories.geoip.path = "/var/lib/geoip",
    scripts."geoip-update" = import "scripts/geoip-update" as 'Text,

    jobs."geoip-bootstrap" = {
      description = "Prepare the GeoIP country database",
      argv = ["geoip-update", "--ensure"],
      schedule = 'Boot,
      wants = ["network-online"],
      activateAfter = ["resolver"],
      timeoutSeconds = 210,
    },
  },

  schedule.jobs."geoip-update" = {
    argv = ["geoip-update"],
    schedule = { day = 'Sun, hour = 3, missed = 'CatchUpOnce, jitterSeconds = 3600 },
    wants = ["network-online"],
  },
}
