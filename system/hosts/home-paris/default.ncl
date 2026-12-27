export inputs { pkgs, dotfiles }

{
  timezone = "Europe/Paris",
  locale = "en_GB.UTF-8",

  hardware = {
    architecture = 'X86_64,
    release = 13,
  },
  boot = {
    # CPU fixes from Intel, loaded again at every boot
    intelMicrocode = true,

    # Used by the Thread border router (OTBR)
    kernelModules = [
      # Virtual network interfaces, for wpan0
      "tun",
      # Lists of network ranges for the firewall
      "ip_set_hash_net",
      # Firewall rules that check those lists
      "xt_set",
      # Firewall rules that tell unicast from multicast
      "xt_pkttype",
      # Connection tracking, needed at boot to apply udpStreamTimeoutSeconds
      "nf_conntrack",
    ],
  },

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
