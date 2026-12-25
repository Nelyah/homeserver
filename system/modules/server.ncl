inputs { site }

let profile = import "scripts/profile.sh" as 'Text in
{
  groups = ["wheel", "data", "docker", "k3s-admin"],
  accounts = {
    root.shell = "/bin/zsh",
    "%{site.owner}" = {
      shell = "/bin/zsh",
      groups = ["wheel", "sudo", "docker", "data", "k3s-admin"],
      createHome = true,
    },
  },

  environment.profile = {
    name = "homeserver",
    zsh = true,
    script = std.string.replace "@REPOSITORY@" site.repo profile,
  },
  environment.git = {
    safeDirectories = [site.repo],
    user = { name = "Nelyah", email = "contact@nelyah.eu" },
  },
}
