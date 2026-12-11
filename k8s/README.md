# Kubernetes Bootstrap

After switching the NixOS config, verify access:

```sh
kubectl get nodes
```

Apply the cluster-level resource folders:

```sh
./k8s/bootstrap.sh
```

The bootstrap step also installs `image-refresh`, a daily `04:00` CronJob that
checks registry-backed Deployment images and restarts only when a tag digest
changed. Deployments are included by default; set the Deployment label
`homeserver.nelyah.eu/image-refresh: "false"` to opt out.

Local images are built from `k8s/<service>/Dockerfile`, or from the docker build
context URL in `k8s/<service>/image-source` (e.g. `https://host/repo.git#main`).
`svc` shows and fixes whatever is out of date:

```sh
svc status                    # services needing a rebuild, redeploy or config sync
svc status --all math-practice
svc upgrade math-practice     # rebuild, import into k3s (sudo), apply config, restart
svc --dry-run upgrade all     # print the plan only
```

`status` checks, per service:

- **needs rebuild**: the local image's source changed since it was built (upstream
  commit for `image-source`, content hash for a repo build context).
- **needs redeploy**: pods run an older build of a local image, or a mutable
  registry tag now points at a different image (pinned digests and Deployments
  labelled `homeserver.nelyah.eu/image-refresh: "false"` are skipped).
- **config drift**: `helmfile diff` reports changes for the release.
- **unhealthy**: a Deployment has fewer ready or updated replicas than desired.

Base-image updates and content fetched during a build (e.g. hugo-blog's site
clone) are not detected; `svc upgrade --force-build` rebuilds regardless.
`homeserver-local-image-refresh.timer` runs `svc upgrade --force-build --no-sync all`
nightly, so it rebuilds and restarts but never applies config drift.
Every change an upgrade makes (build, import, config apply, restart), its check
failures and a failed run are logged to journald, whoever ran it:
`journalctl -t svc-upgrade`. Dry runs log nothing.

Deploy all Helm releases with:

```sh
helmfile --file ./k8s/helmfile.yaml sync
```

Or run the full cluster sync:

```sh
./k8s/sync-cluster.sh
```
