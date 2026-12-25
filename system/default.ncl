{
  export pkgs;

  let mkHost = fun platform machine =>
    {
      target = platform,
      import "packages.ncl";
      imports = [machine],
    };

  let stockholm = {
    export site = import "hosts/home-stockholm/paths.ncl";

    import "external-packages.ncl";
    import "modules";
    import "hosts/home-stockholm";
  };

  let macbook = {
    export dotfiles = import "dotfiles";

    import "external-packages.ncl";
    import "hosts/chloe-macbook-air";
  };

  let paris = {
    export dotfiles = import "dotfiles";

    import "hosts/home-paris";
  };

  hosts = {
    chloe-macbook-air = mkHost 'MacOS macbook,
    home-paris = mkHost 'Debian paris,
    home-stockholm = mkHost 'Debian stockholm,
  },
}
