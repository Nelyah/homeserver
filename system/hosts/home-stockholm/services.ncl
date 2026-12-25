# Backup metadata only. Kubernetes workloads remain in the k8s tree.
inputs { site }

let pvc = fun ns workloads claims =>
  {
    kubernetes = { namespace = ns, deployments = workloads, pvcs = claims },
  }
in
{
  atuin =
    pvc
      "atuin"
      ["atuin", "atuin-db"]
      ["atuin-config", "atuin-db"]
    & {
      policy.weekly = 52,
    },
  audiobook = {
    paths = ["%{site.data}/audiobooks"],
  },
  audiobookshelf =
    pvc
      "audiobookshelf"
      ["audiobookshelf"]
      ["audiobookshelf-db", "audiobookshelf-metadata"],
  caddy =
    pvc
      "caddy"
      ["caddy"]
      ["caddy-data"],
  forgejo =
    pvc
      "forgejo"
      ["forgejo-runner", "forgejo", "forgejo-db"]
      ["forgejo-data", "forgejo-db"]
    & {
      policy.weekly = 52,
    },
  homeassistant =
    pvc
      "homeassistant"
      ["homeassistant", "matter-server", "otbr"]
      ["homeassistant-config", "homeassistant-matter", "homeassistant-otbr"],
  immich =
    pvc
      "immich"
      ["immich-server", "immich-machine-learning", "redis", "database"]
      ["immich-db", "immich-model-cache"],
  jellyfin =
    pvc
      "jellyfin"
      ["jellyfin", "prowlarr", "sonarr", "radarr", "bazarr", "qbittorrent", "jellyseerr"]
      ["jellyfin-config", "jellyfin-cache", "prowlarr-config", "sonarr-config", "radarr-config", "bazarr-config", "qbittorrent-config", "jellyseerr-config"],
  k3s = {
    paths = ["/var/lib/rancher/k3s/server/db/snapshots", "/var/lib/rancher/k3s/server/token", "/var/lib/rancher/k3s/server/cred/encryption-config.json"],
    preBackupCommands = [[site.k3s, "etcd-snapshot", "save", "--name", "svc-backup", "--snapshot-retention", "5"]],
    tags = ["k3s", "cluster-state"],
    restore.paths = [],
  },
  math_practice =
    pvc
      "math-practice"
      ["math-practice"]
      ["math-practice-data"],
  monitoring =
    pvc
      "monitoring"
      ["grafana", "prometheus", "influxdb"]
      ["grafana-data", "influxdb-data", "prometheus-data"],
  music = {
    paths = ["%{site.data}/music/library", "%{site.data}/music/beets-library.db", "%{site.data}/music/library_mum"],
  },
  navidrome =
    pvc
      "navidrome"
      ["navidrome"]
      ["navidrome-data"],
  nextcloud =
    pvc
      "nextcloud"
      ["nextcloud-cron", "nextcloud", "redis", "mariadb-nc"]
      ["nextcloud-mariadb", "nextcloud-data", "nextcloud-site", "nextcloud-redis-data"]
    & {
      exclude = [".opcache", "access.log", "error.log", "nextcloud.log", "ncp-update-backups"],
      policy.daily = 90,
    },
  pictures = {
    paths = ["%{site.data}/pictures"],
  },
  pocketid =
    pvc
      "pocketid"
      ["tinyauth", "pocketid"]
      ["pocketid-data", "tinyauth-data"]
    & {
      tags = ["pocketid", "tinyauth"],
      policy.weekly = 52,
    },
  synapse =
    pvc
      "synapse"
      ["mautrix-signal", "mautrix-whatsapp", "synapse", "synapse-db"]
      ["synapse-db", "synapse-data", "mautrix-signal-data", "mautrix-whatsapp-data"]
    & {
      exclude = ["*.log", "*.log.*", "media_store/url_cache*"],
      policy.daily = 30,
    },
  uptime_kuma =
    pvc
      "uptime-kuma"
      ["uptime-kuma"]
      ["uptime-kuma-data"]
    & {
      policy.monthly = 12,
      policy.weekly = 25,
    },
  vault =
    pvc
      "vault"
      ["vault"]
      ["vault-data"],
}
