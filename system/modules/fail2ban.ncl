let accessLog = "/var/log/caddy/access.log" in
let caddy = {
  logPath = accessLog,
  banAllPorts = true,
  findTime = "10m",
  banTime = "1d",
}
in
{
  logs.caddy = { path = accessLog, owner = 1001, group = 1001 },

  services.fail2ban = {
    enable = true,
    ignoreIP = ["127.0.0.1/8", "::1", "100.64.0.0/10", "192.168.1.0/24"],
    banTime = "1h",
    incremental = true,
    maxBanTime = "90d",
    retention = "90d",

    jails = {
      sshd = {
        maxRetry = 1,
        banTime = "permanent",
        findTime = "1800",
      },
      "caddy-scanner" =
        caddy
        & {
          filter = import "fail2ban/caddy-scanner.conf" as 'Text,
          maxRetry = 2,
        },
      "caddy-ratelimit" =
        caddy
        & {
          filter = import "fail2ban/caddy-ratelimit.conf" as 'Text,
          maxRetry = 20,
        },
    },
  },
}
