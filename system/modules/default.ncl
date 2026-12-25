export inputs { site, pkgs }

{
  imports = [
    import "base.ncl",
    import "image-refresh.ncl",
    import "backups.ncl",
    import "maintenance.ncl",
    import "notifications.ncl",
    import "disk-health.ncl",
    (import "geoip.ncl").schedule,
  ],
}
