# K3s security

Stockholm restricts its administrator kubeconfig to root and `k3s-admin`
(including `chloe`), enables default seccomp filtering for new containers, and
configures encryption of Kubernetes Secrets in etcd. Application volumes are
not encrypted by this setting.

## Apply during planned downtime

Use K3s's built-in procedure below from the `nix/` directory on Stockholm.
Downtime is acceptable; preserve the existing cluster and application data.
Stopping K3s does not replace the preparation and encryption commands.

Build first and check the current encryption state:

```bash
nix build .#nixosConfigurations.home-stockholm.config.system.build.toplevel
sudo k3s secrets-encrypt status
```

Continue below only if status reports disabled encryption with no configuration
file. The installed K3s v1.36.7 supports this procedure. Run commands one at a
time and stop if any fails.

```bash
sudo svc backup remote k3s
sudo k3s secrets-encrypt enable
./nix-build.sh home-stockholm
sudo k3s kubectl get --raw=/readyz
sudo k3s secrets-encrypt status
```

Wait for readiness. Expect disabled encryption at stage `start`, with matching
hashes. Now encrypt the existing Secrets:

```bash
sudo k3s secrets-encrypt rotate-keys
sudo k3s secrets-encrypt status
```

Repeat the status check until it reports enabled and `reencrypt_finished`.
Let that operation finish before restarting:

```bash
sudo systemctl restart k3s
sudo k3s kubectl get --raw=/readyz
sudo k3s secrets-encrypt status
sudo k3s kubectl get pods -A
sudo svc backup remote k3s
```

Wait for readiness again. Confirm encryption is enabled, the stage is
`reencrypt_finished`, hashes match, applications are healthy, and the backup
succeeds. A new login session picks up your `k3s-admin` group membership.

Nothing in the Nix configuration enforces this order: do not switch to, or boot
into, the new configuration before running the `enable` step.

## Agent token

The Paris agent joins with `/var/lib/secrets/k3s-agent-token` instead of the
server token, which would also let it join as a server. The same value is stored
at that path on both machines. It is created by hand, because Vault runs inside
the cluster and is not available when K3s starts.

K3s on Stockholm does not start without this file. To create it on a new cluster:

```bash
sudo install -m 0600 /dev/null /var/lib/secrets/k3s-agent-token
openssl rand -hex 32 | sudo tee /var/lib/secrets/k3s-agent-token >/dev/null
```

After adding or changing the agent token on an existing cluster, K3s starts once
and then fails with `cred/passwd newer than datastore`, because it never updates
the copy in etcd ([k3s#15181](https://github.com/k3s-io/k3s/issues/15181)).
If K3s is already failing, move the file aside; this only fixes one start:

```bash
sudo mv /var/lib/rancher/k3s/server/cred/passwd /root/k3s-passwd.bak
```

Once K3s is up, rotate the server token, which also saves `passwd` to etcd. Keep
the old server token: snapshots taken before the rotation need it. Restart twice,
because the first restart can succeed even if the problem remains.

```bash
sudo svc backup remote k3s
sudo cp -p /var/lib/rancher/k3s/server/token /root/k3s-server-token.old
sudo k3s token rotate
sudo svc backup remote k3s
sudo systemctl restart k3s
sudo systemctl restart k3s
```

When rebuilding Stockholm from a backup, restore the file before running
`svc restore`, which reuses the K3s service command and so needs it too:

```bash
sudo svc restic remote restore latest --tag k3s \
  --include /var/lib/secrets/k3s-agent-token --target /
```

## Keep the recovery material

Backups include snapshots, the server and agent tokens, and
`encryption-config.json`, which contains the encryption keys. Keep these private
and retain the backups from before and after this change. Do not delete the keys or remove the encryption
flag as a rollback shortcut. Recover using a snapshot and its matching server
token. This change has not been deployed or restore-tested.

References: [K3s procedure](https://docs.k3s.io/cli/secrets-encrypt#enable-secrets-encryption-on-an-existing-cluster),
[snapshot recovery](https://docs.k3s.io/cli/etcd-snapshot).
