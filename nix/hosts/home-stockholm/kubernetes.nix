{
  pkgs,
  config,
  inputs,
  ...
}: let
  helmPackages = import ./helm.nix {inherit pkgs;};
  svcPackage = import ./backup/svc {inherit pkgs;};
in {
  # This kubeconfig grants unrestricted cluster administration.
  users.groups.k3s-admin = {};
  users.users.chloe.extraGroups = ["k3s-admin"];

  services.k3s = {
    enable = true;
    role = "server";
    clusterInit = true;
    extraFlags = [
      # Caddy is the only ingress. It uses the host network, and every other
      # service is a ClusterIP behind it, so neither component has a job here.
      "--disable=traefik"
      "--disable=servicelb"

      # Lets k3s-admin members use kubectl without sudo.
      "--write-kubeconfig-mode=0640"
      "--write-kubeconfig-group=k3s-admin"

      # Pods that set no seccomp profile get RuntimeDefault, not Unconfined.
      # seccomp restricts what syscall a container can make
      "--kubelet-arg=seccomp-default=true"

      # Encrypts Secrets in etcd, and so in its snapshots.
      # See nix/docs/k3s-security.md before touching this.
      "--secrets-encryption"

      # Tailnet clients resolve service names through split DNS on this domain;
      # see dnsmasq in networking.nix.
      "--cluster-domain=k8s.nelyah.eu"

      # Keeps local-path volumes on the main data drive.
      "--default-local-storage-path=${config.homeserver.mainDrive}/k3s/storage"

      # The Paris agent shares no LAN with this host, so pod traffic between the
      # nodes goes to their external (Tailscale) IPs. This is the setup from
      # https://docs.k3s.io/networking/distributed-multicloud
      "--flannel-backend=wireguard-native"
      "--flannel-external-ip"
    ];

    # This host's Tailscale IP. k3s also advertises it as the API address, so
    # API access from every pod, not only those in Paris, goes through it.
    nodeExternalIP = "100.73.58.108";

    # Separate from the server token, so that Paris never holds the latter.
    # Created by hand; k3s does not start without it. See nix/docs/k3s-security.md.
    agentTokenFile = "/var/lib/secrets/k3s-agent-token";

    # Upgrades the agents that NixOS does not manage.
    # Removing an entry here does not delete its resources from the cluster.
    manifests = {
      upgrade-controller-crd.source = inputs.upgrade-controller-crd;
      upgrade-controller.source = inputs.upgrade-controller;
      upgrade-agents.content = {
        apiVersion = "upgrade.cattle.io/v1";
        kind = "Plan";
        metadata = {
          name = "k3s-agent";
          namespace = "system-upgrade";
        };
        spec = {
          # Agents follow this server, which must never be older than they are.
          # The job refuses downgrades, so it fails if an agent is ahead.
          version = "v${config.services.k3s.package.version}";
          concurrency = 1;
          # Leaves this server out: NixOS upgrades it.
          nodeSelector.matchExpressions = [
            {
              key = "node-role.kubernetes.io/control-plane";
              operator = "DoesNotExist";
            }
          ];
          # Agents can be tainted (Paris has site=paris:NoSchedule).
          tolerations = [{operator = "Exists";}];
          serviceAccountName = "system-upgrade";
          # No `cordon`: a failed upgrade would leave the node unschedulable.
          upgrade.image = "rancher/k3s-upgrade";
        };
      };
    };
  };

  # nodeExternalIP is only reachable once Tailscale is up. `wants`, not
  # `requires`: the cluster must still start if Tailscale fails.
  systemd.services.k3s = {
    wants = ["tailscale-online.target"];
    after = ["tailscale-online.target"];
  };

  environment.systemPackages = [
    helmPackages.helmfile # wrapped with helm-diff, for `helmfile diff`
    helmPackages.helm
    pkgs.k3s
    pkgs.k9s # TUI for kubernetes
    pkgs.kubectl
  ];

  systemd.services.homeserver-local-image-refresh = {
    description = "Rebuild homeserver local images and restart outdated Kubernetes workloads";
    serviceConfig = {
      Type = "oneshot";
      # Rebuild every local image to pick up new base images; config drift is
      # left for a human to apply.
      ExecStart = "${svcPackage}/bin/svc upgrade --force-build --no-sync all";
    };
    wants = [
      "docker.service"
      "k3s.service"
      "network-online.target"
    ];
    after = [
      "docker.service"
      "k3s.service"
      "network-online.target"
    ];
  };

  systemd.timers.homeserver-local-image-refresh = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "04:30";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
  };
}
