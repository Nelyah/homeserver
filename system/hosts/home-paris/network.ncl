{
  networking = {
    routing = {
      ipv4Forwarding = true,
      ipv6Forwarding = true,
      udpStreamTimeoutSeconds = 3600,
    },

    firewall = {
      enable = true,
      allowedTCPPorts = [22],
      # Thread network, so that sleepy devices can always reach Home Assistant
      trustedInterfaces = ["wpan0"],

      interfaces = {
        # Paris LAN
        enp3s0.allowedUDPPorts = [
          # mDNS, to discover devices
          5353,
          # Matter
          5540,
        ],

        tailscale0 = {
          sources = ["100.73.58.108/32"],
          allowedTCPPorts = [
            # Home Assistant, for Caddy
            8123,
            # Kubelet, for logs, exec and metrics
            10250,
          ],
          allowedUDPPorts = [
            # Flannel WireGuard, for pod traffic between the nodes
            51820,
          ],
        },
      },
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
