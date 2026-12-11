# Helm and Helmfile with the helm-diff plugin, needed by `helmfile diff`/`apply`.
{pkgs}: rec {
  helm = pkgs.wrapHelm pkgs.kubernetes-helm {
    plugins = [pkgs.kubernetes-helmPlugins.helm-diff];
  };
  helmfile = pkgs.helmfile-wrapped.override {
    inherit (helm.passthru) pluginsDir;
  };
}
