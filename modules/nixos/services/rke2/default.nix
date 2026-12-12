{ config
, pkgs
, lib
, namespace
, ...
}:
let
  inherit (lib) types mkIf;
  inherit (lib.${namespace}) mkOpt mkBoolOpt;

  cfg = config.${namespace}.services.rke2;
in
{
  options.${namespace}.services.rke2 = with types; {
    enable = lib.mkEnableOption "Enable RKE2";
    disable = mkOpt (listOf str) [ ] "Disable services";
    openFirewall = mkBoolOpt false "Open firewall";
    calicoMarkMask = mkOpt (nullOr str) null ''
      Override Canal's Felix packet-mark mask through its HelmChartConfig.
      Set to 0xff00ff00 on affected Tailscale hosts to leave bits 16–23 unused;
      overlapping marks can route pod replies away from the tailnet.
      Null preserves the upstream chart defaults.
    '';
  };

  config = mkIf cfg.enable {
    boot.kernel.sysctl = {
      "fs.inotify.max_user_watches" = 1048576;
      "fs.inotify.max_user_instances" = 8192;
      "fs.file-max" = 2097152;
    };

    services.rke2 = {
      enable = true;
      disable = cfg.disable;
    };

    services.rke2.manifests.rke2-canal-config = mkIf (cfg.calicoMarkMask != null) {
      content = {
        apiVersion = "helm.cattle.io/v1";
        kind = "HelmChartConfig";
        metadata = {
          name = "rke2-canal";
          namespace = "kube-system";
        };
        spec.valuesContent = builtins.toJSON {
          calico.felixIptablesMarkMask = cfg.calicoMarkMask;
        };
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [
      # RKE2 Ports - https://docs.rke2.io/install/requirements#networking
      6443 # Kubernetes API
      9345 # RKE2 supervisor API
      2379 # etcd Client Port
      2380 # etcd Peer Port
      2381 # etcd Metrics Port
      10250 # kubelet metrics
      9099 # Canal CNI health checks

      # MetalLB
      7946 # memberlist
    ];

    networking.firewall.allowedUDPPorts = mkIf cfg.openFirewall [
      # RKE2 Ports - https://docs.rke2.io/install/requirements#networking
      8472 # Canal CNI with VXLAN
      # 51820 # Canal CNI with WireGuard IPv4 (if using encryption)
      # 51821 # Canal CNI with WireGuard IPv6 (if using encryption)

      # MetalLB
      7946 # memberlist
    ];

    # Cloud Init
    systemd.services.rke2-server = mkIf config.${namespace}.services.cloud-init.enable {
      after = [ "cloud-final.service" ];
      requires = [ "cloud-final.service" ];
    };

    environment.systemPackages = with pkgs; [
      k9s
      kubectl
      nfs-utils
    ];
  };
}
