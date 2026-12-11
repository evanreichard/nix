{ pkgs
, lib
, config
, namespace
, ...
}:
let
  inherit (lib.${namespace}) enabled;
in
{
  home.stateVersion = "26.05";

  reichard = {
    user = {
      enable = true;
      inherit (config.snowfallorg.user) name;
    };

    services = {
      ssh-agent = enabled;
      fusuma = enabled;
      awww = enabled;
      poweralertd = enabled;
    };

    security = {
      sops = enabled;
    };

    programs = {
      graphical = {
        wms.hyprland = {
          enable = true;
          mainMod = "ALT";
          bluetooth = true;
        };
        kitty = enabled;
        strawberry = enabled;
        gimp = enabled;
        blender = enabled;
        wireshark = enabled;
        ghidra = enabled;
        remmina = enabled;
        browsers.firefox = {
          enable = true;
          gpuAcceleration = true;
          hardwareDecoding = true;
        };
      };

      terminal = {
        btop = enabled;
        direnv = enabled;
        git = enabled;
        k9s = enabled;
        nvim = enabled;
        pi = enabled;
        scripts.plan-disk-burns = enabled;
      };
    };
  };

  dconf = {
    settings = {
      "org/gnome/desktop/interface" = {
        color-scheme = "prefer-dark";
        cursor-theme = "catppuccin-macchiato-mauve-cursors";
        cursor-size = 24;
      };
    };
  };

  home.packages = with pkgs; [
    orca-slicer
    freecad
  ];

  home.pointerCursor = {
    gtk.enable = true;
    name = "catppuccin-macchiato-mauve-cursors";
    package = pkgs.catppuccin-cursors.macchiatoMauve;
    size = 24;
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
