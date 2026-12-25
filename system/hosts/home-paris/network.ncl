{
  networking.firewall = {
    enable = true,
    allowedTCPPorts = [22],
    interfaces.tailscale0 = {
      sources = ["100.73.58.108/32"],
      allowedTCPPorts = [10250],
      allowedUDPPorts = [51820],
    },
  },

  services = {
    timesync.enable = true,
    trim.enable = true,
    logrotate.enable = true,

    ssh = {
      enable = true,
      allowedUsers = ["chloe"],
      passwordAuthentication = false,
      permitRootLogin = false,
    },

    k3s = {
      enable = true,
      channel = "v1.36",
      startAfter = ["tailscale-online"],
      role.agent = {
        server = "https://100.73.58.108:6443",
        tokenFile = "/var/lib/secrets/k3s-agent-token",
      },
      extraFlags = [
        "--node-ip=100.97.6.127",
        "--node-external-ip=100.97.6.127",
        "--node-taint=site=paris:NoSchedule",
      ],
    },

    tailscale = {
      enable = true,
      authKey = "/var/lib/secrets/tailscale-auth-key",
    },

    fail2ban = {
      enable = true,
      ignoreIP = ["127.0.0.1/8", "::1", "100.64.0.0/10"],
      banTime = "1h",
      incremental = false,
      jails.sshd = {
        maxRetry = 1,
        banTime = "permanent",
        findTime = "1800",
      },
    },
  },
}
