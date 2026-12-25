export inputs { pkgs, dotfiles }

{
  timezone = "Europe/Paris",
  locale = "en_GB.UTF-8",

  hardware = {
    architecture = 'X86_64,
    release = 13,
  },
  boot.intelMicrocode = true,

  packages = [pkgs.docker-cli, pkgs.rustup, pkgs.sudo, pkgs.zsh],

  programs.zsh = "/usr/bin/zsh",
  accounts = {
    root.shell = "/usr/bin/zsh",
    chloe = { shell = "/usr/bin/zsh", groups = ["sudo"] },
  },
  users.chloe.dotfiles = with dotfiles; [git, zsh, tmux, bin],
  environment.git.user = { name = "Nelyah", email = "contact@nelyah.eu" },

  import "network.ncl";

  security.automaticUpdates = { enable = true, reboot = true },
  maintenance.packageCleanup = { enable = true, keepDays = 30 },
}
