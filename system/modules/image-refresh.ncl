inputs { site }

{
  files = {
    # The scheduled rebuild runs as the repository owner. Only the image import needs sudo.
    "image-import" = {
      path = "/etc/sudoers.d/70-image-import",
      mode = "0440",
      content = "%{site.owner} ALL=(root) NOPASSWD: %{site.k3s} ^ctr images import /tmp/svc-image-[a-zA-Z0-9_]+/image[.]tar$\n",
    },
  },
  jobs."homeserver-local-image-refresh" = {
    user = site.owner,
    argv = ["svc", "upgrade", "--force-build", "--no-sync", "all"],
    wants = ["docker", "k3s", "network-online"],
    mounts = [site.data],
    inputs = ["svc-config", "image-import"],
    schedule = { hour = 4, minute = 30, missed = 'CatchUpOnce, jitterSeconds = 1800 },
  },
}
