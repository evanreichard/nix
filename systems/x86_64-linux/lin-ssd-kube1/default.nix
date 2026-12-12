{ namespace
, pkgs
, lib
, modulesPath
, ...
}:
let
  inherit (lib.${namespace}) enabled;
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ];

  system.stateVersion = "26.05";
  time.timeZone = "UTC";

  networking.firewall.allowedTCPPorts = [ 80 443 ];

  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  disko.devices.disk.main.content.partitions = {
    bios-boot.label = "disk-main-boot";
    boot.label = "disk-main-ESP";
  };
  # Preserve Installed Labels - Defaults are disk-main-bios-boot and disk-main-boot, respectively; the latter identifies this host's BIOS partition, not its ESP.

  # Pod DNS - The host's Tailscale DNS proxy is not reachable from the pod network.
  environment.etc."rke2-resolv.conf".text = ''
    nameserver 1.1.1.1
    nameserver 8.8.8.8
  '';

  services.rke2.extraFlags = [
    "--tls-san=100.64.0.9"
    "--resolv-conf=/etc/rke2-resolv.conf"
    "--kubelet-arg=pod-max-pids=512"
  ];

  reichard = {
    nix = enabled;

    system = {
      disk = {
        enable = true;
        diskPath = "/dev/sda";
      };
      networking = {
        enable = true;
        useStatic = {
          interface = "enp3s0";
          address = "23.29.118.42";
          defaultGateway = "23.29.118.1";
          nameservers = [ "1.1.1.1" ];
        };
      };
    };

    services = {
      openssh = enabled;
      tailscale = {
        enable = true;
        enableRouting = true;
      };
      rke2 = {
        enable = true;
        calicoMarkMask = "0xff00ff00";
        openFirewall = false;
        disable = [ "rke2-ingress-nginx" ];
      };
    };
  };

  environment.systemPackages = with pkgs; [
    btop
    tmux
    vim
  ];
}
