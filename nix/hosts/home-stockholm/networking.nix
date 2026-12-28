{
  pkgs,
  lib,
  ...
}: let
  public_dns = ["1.1.1.1" "1.0.0.1" "8.8.8.8"];
in {
  networking.hostName = "home-stockholm";

  networking.firewall.allowedTCPPorts = [22 80 443 53];
  networking.firewall.allowedUDPPorts = [53];

  # Allow Docker containers to reach host-networked services
  # - 9100: node_exporter
  # - 8123: home-assistant (reached by caddy via host.docker.internal)
  # - 6443: k3s API, used by Vault Kubernetes auth TokenReview
  networking.firewall.interfaces."docker+".allowedTCPPorts = [9100 8123 6443];
  networking.firewall.interfaces."br-+".allowedTCPPorts = [9100 8123 6443];

  # Paris k3s agent, which reaches this server over Tailscale:
  # - 6443/tcp: k3s API and supervisor
  # - 51820/udp: flannel WireGuard, pod traffic between nodes
  networking.firewall.interfaces."tailscale0" = {
    allowedTCPPorts = [6443];
    allowedUDPPorts = [51820];
  };

  # Flannel's tunnel to Paris runs over Tailscale. Tailscale must not use it in
  # return to reach Paris, or packets loop between the two tunnels.
  # Without replies from this side, Paris can't pick that route either.
  systemd.services.tailscaled.serviceConfig.IPAddressDeny = "10.42.0.0/16"; # pod network

  # Home Assistant / Matter discovery + commissioning on the LAN only
  networking.firewall.interfaces."enp1s0".allowedUDPPorts = [
    5353 # mDNS (device discovery)
    5540 # Matter commissioning
  ];

  # OTBR creates wpan0 for the Thread network. Trust traffic from it so sleeping
  # Matter devices can still reach Home Assistant after old connections time out.
  networking.firewall.trustedInterfaces = ["wpan0"];

  # Battery-powered Matter devices can sleep long enough for Linux to forget
  # their connection, causing the next button press to be dropped by the firewall
  boot.kernel.sysctl."net.netfilter.nf_conntrack_udp_timeout_stream" = 3600;

  # Homeserver-specific fail2ban ignore (LAN)
  services.fail2ban.ignoreIP = ["192.168.1.0/24"];

  # Because we manage network with systemd, disable the legacy dhcpd client
  # and rely on systemd-netowrkd instead
  networking.dhcpcd.enable = false;
  networking.useDHCP = false;
  systemd.network.enable = true;

  systemd.network.networks."enp1s0" = {
    matchConfig.Name = "enp1s0";
    networkConfig = {
      DHCP = "yes";
      DNS = ["127.0.0.1"];
      # OTBR advertises its infrastructure and Thread IPv6 prefixes using
      # Router Advertisements. Enable networkd's userspace RA implementation
      # explicitly because this host also forwards IPv6 traffic.
      IPv6AcceptRA = true;
    };
    dhcpV4Config.UseDNS = false;
  };

  networking.nameservers = ["127.0.0.1"];

  # Resolved is highjacking all DNS queries by plugging into /etc/resolv.conf which refers to 127.0.0.53 (<-- resolved)
  # Its goal is to figure out to which DNS to send the query
  #
  # resolved gets the DNS it should hit by the DNS configured for the interfaces.
  # In our case it's networkd, but it could be NetworkManager or some other
  # For this setup, it will wire everything to a local DNS, which we run with dnsmasq
  #
  # The tailscale0 interface is managed directly by tailscale, and it will redirect queries there to its MagicDNS
  # The Magic DNS from tailscale has the splitDNS setup for *.nelyah.eu, which says 'go check this server's DNS server'
  # So anything arriving to the tailscale0 interface ends up pinging dnsmasq through tailscale.
  # In dnsmasq, we do a couple of things:
  # - if the DNS query is a nelyah.eu, then we return this server's tailscale IP
  #     This will make sure that services connecting to *.nelyah.eu and using this DNS will connect on the tailscale0 interface
  #     This then lets me do filtering with the reverse proxy and so on
  # - else, we are redirectory to the list of public DNS
  services.resolved = {
    enable = true;
    settings.Resolve = {
      DNSSEC = "allow-downgrade";
      Domains = ["~."];
      FallbackDNS = public_dns;
    };
  };

  services.dnsmasq = {
    enable = true;
    resolveLocalQueries = false;
    settings = {
      # cni0 is the k8s interface. Pods might need to query this host's dnsmasq
      # to retrieve tailscale IP of an address
      interface = ["lo" "tailscale0" "cni0"];
      bind-dynamic = true;
      log-queries = true;
      no-resolv = true;
      "cache-size" = 10000;
      server =
        public_dns
        # Let tailnet clients resolve Kubernetes service names when Tailscale
        # split DNS sends k8s.nelyah.eu queries to this host's dnsmasq.
        ++ ["/k8s.nelyah.eu/10.43.0.10"];
      "conf-dir" = "/run/dnsmasq.d";
    };
  };

  # Generate a per-boot dnsmasq snippet with the current Tailscale IP.
  # TODO: At some point I will want to include IPv6, but I don't think I have it handled with Caddy yet
  systemd.services.dnsmasq = {
    path = [
      pkgs.dnsmasq
      pkgs.coreutils
      pkgs.systemd
    ];
    serviceConfig = {
      Restart = "on-failure";
      ExecStartPre = lib.mkBefore [
        (pkgs.writeShellScript "dnsmasq-generate-tailscale-conf" ''
                  set -euo pipefail
                  install -d -m 0755 /run/dnsmasq.d

                  ts_status="$(systemctl is-active tailscale-online.target || true)"
                  if [[ "$ts_status" != "active" ]]; then
                    echo "tailscale-online.target not active (status: $ts_status), skipping nelyah.eu DNS config"
                    rm -f /run/dnsmasq.d/tailscale.conf
                    exit 0
                  fi

                  ts_ip="$(${pkgs.tailscale}/bin/tailscale ip -4 2>/dev/null | head -n1 || true)"
                  if [[ -z "$ts_ip" ]]; then
                    echo "Tailscale not available, skipping nelyah.eu DNS config"
                    rm -f /run/dnsmasq.d/tailscale.conf
                    exit 0
                  fi

                  echo "Configuring dnsmasq with tailscale IP: $ts_ip"
                  cat > /run/dnsmasq.d/tailscale.conf <<EOF
        address=/nelyah.eu/$ts_ip
        EOF
        '')
      ];
    };
  };

  # Restart dnsmasq whenever tailscale-online.target starts or stops.
  systemd.services.dnsmasq-follow-tailscale-online = {
    description = "Restart dnsmasq when tailscale-online target changes state";
    wantedBy = ["tailscale-online.target"];
    wants = ["tailscale-online.target" "dnsmasq.service"];
    after = ["tailscale-online.target" "dnsmasq.service"];
    partOf = ["tailscale-online.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.systemd}/bin/systemctl restart --no-block dnsmasq.service";
      ExecStop = "${pkgs.systemd}/bin/systemctl restart --no-block dnsmasq.service";
    };
  };
}
