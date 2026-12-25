export inputs { site, pkgs }

{
  import "base.ncl";

  services.vaultAgent = {
    enable = true,
    address = site.vault,
    startAfter = ["k3s"],
    unseal = true,
    templates = import "templates.ncl",
  },
}
