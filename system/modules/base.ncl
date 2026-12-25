export inputs { site, pkgs }

{
  modules."services.svc" = import "svc.ncl",
  imports = [
    import "server.ncl",
    import "fail2ban.ncl",
    (import "geoip.ncl").setup,
  ],
}
