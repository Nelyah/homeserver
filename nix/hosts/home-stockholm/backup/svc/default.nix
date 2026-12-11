# Nix derivation for the svc CLI tool
{pkgs, ...}:
let
  pythonEnv = pkgs.python3.withPackages (ps:
    (import ./python-deps.nix ps)
    ++ [
      (ps.buildPythonPackage {
        pname = "svc";
        version = "1.0.0";
        src = ./.;
        format = "other";
        doCheck = false;

        installPhase = ''
          runHook preInstall

          site="$out/${ps.python.sitePackages}"
          mkdir -p "$site"
          cp -r ${./svc} "$site/svc"

          runHook postInstall
        '';
      })
    ]);
  helmPackages = import ../../helm.nix {inherit pkgs;};
in
  pkgs.writeShellApplication {
    name = "svc";
    # Tools used by `svc status` and `svc upgrade`.
    runtimeInputs = [
      pythonEnv
      helmPackages.helm
      helmPackages.helmfile
      pkgs.crane
      pkgs.docker
      pkgs.git
      pkgs.k3s
    ];
    text = ''
      exec ${pythonEnv}/bin/python3 -m svc.svc "$@"
    '';
  }
