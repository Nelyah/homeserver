{
  pkgs,
  config,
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
      "--disable=traefik"
      "--disable=servicelb"
      "--write-kubeconfig-mode=0640"
      "--write-kubeconfig-group=k3s-admin"
      "--kubelet-arg=seccomp-default=true"
      "--secrets-encryption"
      "--cluster-domain=k8s.nelyah.eu"
      "--default-local-storage-path=${config.homeserver.mainDrive}/k3s/storage"
    ];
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
