{ lib
, config
, namespace
, pkgs
, ...
}:
let
  inherit (lib.${namespace}) enabled;
in
{
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    bubblewrap
  ];

  reichard = {
    user = {
      enable = true;
      inherit (config.snowfallorg.user) name;
    };

    services = {
      ssh-agent = enabled;
    };

    security = {
      sops = enabled;
    };

    programs = {
      terminal = {
        bash = enabled;
        btop = enabled;
        conduit = enabled;
        direnv = enabled;
        git = enabled;
        herdr = enabled;
        k9s = enabled;
        nvim = enabled;
        omp = enabled;
        opencode = enabled;
        pi = enabled;
        tmux = enabled;
      };
    };
  };

  # Kubernetes Secrets
  sops.secrets = lib.mkIf config.${namespace}.security.sops.enable {
    rke2_kubeconfig = {
      path = "${config.home.homeDirectory}/.kube/lin-va-kube";
    };
    rke2_kubeconfig_ovh = {
      path = "${config.home.homeDirectory}/.kube/lin-ovh-kube";
    };
    rke2_kubeconfig_ssdnodes = {
      path = "${config.home.homeDirectory}/.kube/lin-ssd-kube";
    };
  };
}
