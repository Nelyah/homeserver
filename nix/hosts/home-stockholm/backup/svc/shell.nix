# Tools for checking svc (ruff, ty, tests); used by the lefthook pre-commit hook.
{pkgs ? import <nixpkgs> {}}:
pkgs.mkShell {
  packages = [
    (pkgs.python3.withPackages (import ./python-deps.nix))
    pkgs.ruff
    pkgs.ty
  ];
}
