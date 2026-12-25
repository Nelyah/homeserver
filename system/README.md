# Hosts and dotfiles

[default.ncl](default.ncl) names every host. Machine settings are under [hosts](hosts), shared
ones under [modules](modules), and [dotfiles](dotfiles) are picked per user in
`users.<name>.dotfiles`.

```sh
jig sync home-paris
jig dotfiles sync home-paris chloe
jig fmt
```

`jig sync chloe-macbook-air` deploys the Mac together with its dotfiles. Add `--dry-run` to only
see what would change. See `jig help` and `jig options` for the rest.

## home-stockholm

Jig does not partition disks, restore data or deploy the workloads in [k8s](../k8s). These need to
be on the machine first, owned by root:

- `/var/lib/secrets/tailscale-auth-key`, unless Tailscale is signed in
- `/var/lib/secrets/vault/access-token` and `/var/lib/secrets/vault/unseal-token`, mode `0400`

**A restore in place can delete files.** The
[Restic controller](../nix/hosts/home-stockholm/backup/svc/svc/controllers/restic.py) restores with
`--delete`, and a backup exclusion does not protect a file from it. Restore to a separate
destination first.
