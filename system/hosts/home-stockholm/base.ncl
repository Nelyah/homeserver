export inputs { site, pkgs }

{
  timezone = "Europe/Stockholm",
  locale = "en_GB.UTF-8",

  import "hardware.ncl";
  import "storage.ncl";
  import "networking.ncl";
  import "packages.ncl";

  services = {
    timesync.enable = true,
    trim.enable = true,
    logrotate = { enable = true, hourly = true },

    ssh = {
      enable = true,
      allowedUsers = [site.owner],
      passwordAuthentication = false,
      permitRootLogin = false,
    },

    docker = {
      enable = true,
      dataRoot = "%{site.data}/docker-data",
      logDriver = "journald",
      buildx = true,
    },

    k3s = {
      enable = true,
      clusterInit = true,
      startAfter = ["geoip-bootstrap"],
      clusterDomain = site.cluster.domainName,
      storagePath = "%{site.data}/k3s/storage",
      extraFlags = [
        "--disable=traefik",
        "--disable=servicelb",
        "--write-kubeconfig-mode=0640",
        "--write-kubeconfig-group=k3s-admin",
        "--kubelet-arg=seccomp-default=true",
        "--secrets-encryption",
      ],
    },

    svc = {
      program = site.svc,
      secrets = site.secrets,
      repo = site.repo,
      catalog = import "services.ncl",
    },
  },

  security.automaticUpdates = { enable = true, reboot = true },
  maintenance.packageCleanup = { enable = true, keepDays = 30 },
}
