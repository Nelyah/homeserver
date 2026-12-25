inputs { site }

let public = ["1.1.1.1", "1.0.0.1", "8.8.8.8"] in
let containers = { allowedTCPPorts = [9100, 8123, 6443] } in
{
  networking = {
    lan = {
      interface = site.lan,
      useDHCPNameservers = false,
    },

    dns = {
      nameservers = ["127.0.0.1"],
      fallback = public,
      allowDowngrade = true,
      unsignedZones = [site.cluster.domainName],
    },

    routing = {
      ipv4Forwarding = true,
      ipv6Forwarding = true,
      udpStreamTimeoutSeconds = 3600,
    },

    firewall = {
      enable = true,
      allowedTCPPorts = [22, 53, 80, 443],
      allowedUDPPorts = [53],
      trustedInterfaces = ["wpan0"],

      interfaces = {
        "docker*" = containers,
        "br-*" = containers,
        "%{site.lan}".allowedUDPPorts = [5353, 5540],

        # Only pods on the local bridge may reach the API and kubelet here.
        cni0 = {
          sources = ["10.42.0.0/16"],
          allowedTCPPorts = [6443, 10250],
        },
      },
    },
  },

  services.dnsmasq = {
    enable = true,
    interfaces = ["lo", "tailscale0", "cni0"],
    logQueries = true,
    cacheSize = 10000,
    servers = public,
    zones."%{site.cluster.domainName}" = site.cluster.dns,
    tailscaleDomain = site.domain,
  },

  services.tailscale = {
    enable = true,
    authKey = "%{site.secrets}/tailscale-auth-key",
    advertiseRoutes = [site.cluster.serviceCidr],
  },
}
