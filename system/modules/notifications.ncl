inputs { site, pkgs }

{
  packages = [pkgs.bash, pkgs.ca-certificates, pkgs.curl, pkgs.jq],
  scripts."pushover-notify" = import "scripts/pushover-notify" as 'Text,
  jobs."pushover-notify" = {
    argv = ["pushover-notify"],
    schedule = 'Failure,
    after = ["network-online", "vault-agent"],
    environmentFile = "%{site.secrets}/pushover.env",
  },
}
