# Workload hardening

Status: hardening is live for the public-image applications deployed through `charts/app` (atuin, audiobookshelf, homeassistant, immich, jellyfin, math-practice, monitoring, navidrome, nextcloud, pocketid, tinyauth, synapse, uptime-kuma). Vault, Caddy, Hugo and Forgejo set `securityDefaults: false` and are not hardened yet; their exceptions below describe the planned state.

Pod Security Admission is restricted in audit/warn mode, pinned to Kubernetes v1.35. Enforcement is intentionally a later step after reviewing exceptions and functional checks.

`charts/app` applies the defaults (`securityDefaults: true`): RuntimeDefault seccomp on every pod, and `allowPrivilegeEscalation: false` plus `capabilities.drop: [ALL]` on every non-privileged container. Values files only state exceptions: added capabilities and numeric non-root users where the image entrypoint and data ownership support them.

## Exceptions

- Home Assistant retains its root entrypoint with file-ownership and user/group transition capabilities. Zigbee/Thread device allocation and host networking remain. OTBR requires NET_ADMIN and NET_RAW for routing; Gluetun requires NET_ADMIN for the VPN.
- Forgejo retains its root supervisor and SSH entrypoint; it needs narrowly listed process/user/file capabilities, SYS_CHROOT and NET_BIND_SERVICE. Its runner uses UID 1000. DinD remains privileged. The owner has no capacity for a separate VM/node, so CI isolation remains unresolved; do not treat limits as containment.
- The existing Immich photo library contains mixed ownership on a shared media volume. The server retains UID 0 with DAC_OVERRIDE until an ownership migration is planned. Machine learning runs as UID 1000.
- Hugo, InfluxDB, Mautrix bridges and the Nextcloud cron supervisor retain root entrypoints with explicit initialization capabilities. Their application processes drop user where supported. Synapse ownership/config init containers need CHOWN, DAC_OVERRIDE and FOWNER; primary Synapse runs as UID 991.
- Local-path volumes did not apply fsGroup ownership to existing files. Scoped ownership init containers prepare Audiobookshelf config/metadata, Uptime Kuma data, TinyAuth data, and Immich ML cache for UID 1000. They retain only CHOWN, DAC_OVERRIDE and FOWNER. They do not chown the shared media library. Nextcloud runs as UID 33; its init container changes only the pre-existing startup lock owner. Its web container retains NET_BIND_SERVICE because the Caddy binary has that file capability, even on port 8080.
- Alloy runs as UID 0 with every capability dropped, a read-only root filesystem and a read-only /var/log mount, to read root-owned journal/log files. Node exporter runs as UID 65534; host namespace and read-only host mounts remain necessary. Device plugins require UID 0 to create kubelet registration sockets.

## Resource sizing

Single node (4 CPU, 16 GiB), so limits are a runaway fuse, not capacity planning:

- CPU: requests only. CPU limits only throttle; requests already share CPU under contention.
- Ephemeral storage: no requests or limits. Exceeding one evicts the whole pod. `emptyDir.sizeLimit` stays where a volume can grow.
- Memory, long-running Deployment containers, from 30 days of `container_memory_working_set_bytes`:
  - request = p95 x 1.1, rounded up to 16Mi
  - limit = 2 x peak, rounded up to 64Mi (256Mi above 1Gi), at least 128Mi; never lowered, because a lower limit buys nothing here and only risks OOM kills of rarely-busy workloads (Immich ML, imports, transcodes)
- Init containers, CronJobs and the Forgejo dind sidecar keep hand-set values; short-lived samples are not representative.

Last sized on 2026-11-03. Resize when an OOM kill or sustained usage near a limit shows up.

## Image changes

Images use mutable tags with `imagePullPolicy: Always`, and the `image-refresh` CronJob restarts Deployments whose running digest differs from the registry. Pin a digest only where an upgrade must be deliberate (Immich database, OTBR); the refresher skips pinned images.

## Collector migration

Grafana Alloy v1.20.0 replaces Promtail. It retains the varlogs label and imports saved legacy offsets, persists its positions in a PVC, and additionally collects the host system journal. The readiness check passes, and a fresh host journal marker was found through Loki’s query API after deployment. Loki uses a persistent 5 GiB PVC and seven-day retention. Existing Loki data was copied to persistent storage and every restored file hash was compared before restarting collection. Loki and Alloy PVCs are included in the prepared host backup metadata. The PVC request does not impose a filesystem quota.
