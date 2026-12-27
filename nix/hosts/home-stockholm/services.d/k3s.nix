{pkgs, ...}: {
  name = "k3s";
  backup = {
    enable = true;
    preBackupCommands = [
      [
        "${pkgs.k3s}/bin/k3s"
        "etcd-snapshot"
        "save"
        "--name"
        "svc-backup"
        "--snapshot-retention"
        "5"
      ]
    ];
    paths = [
      "/var/lib/rancher/k3s/server/db/snapshots"
      "/var/lib/rancher/k3s/server/token"
      "/var/lib/secrets/k3s-agent-token"
      "/var/lib/rancher/k3s/server/cred/encryption-config.json"
    ];
    tags = ["k3s" "cluster-state"];
    restore = {
      paths = [];
    };
  };
}
