let catalog = import "backup-catalog.ncl" in
{
  description = "Install the local backup and restore catalog",
  options = {
    repo | std.string.Matches "^/",
    program | std.string.Matches "^/",
    secrets | std.string.Matches "^/",
    catalog | { _ : Dyn },
  },
  render = fun ctx =>
    let site = ctx.settings in
    let pkgs = ctx.lib.pkgs in
    let content = {
      paths = {
        secretsRoot = site.secrets,
        backupMetadataRoot = "/var/lib/svc/backup-metadata",
        repoRoot = site.repo,
      },
      services = catalog site.catalog,
    }
    in
    {
      packages = [pkgs.svc, pkgs.restic, pkgs.git, pkgs.docker-cli, pkgs.kubectl, pkgs.helm, pkgs.helm-diff, pkgs.helmfile, pkgs.crane],
      programs.svc = site.program,
      files."svc-config" = ctx.lib.text "/etc/svc/services.json" (std.serialize 'Json content ++ "\n"),
    },
}
