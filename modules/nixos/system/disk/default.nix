{ config, lib, namespace, ... }:
let
  inherit (lib.${namespace}) mkOpt;
  inherit (lib) mkIf types;

  cfg = config.${namespace}.system.disk;
in
{
  options.${namespace}.system.disk = {
    enable = lib.mkEnableOption "Disko Configuration";
    diskPath = mkOpt types.str null "Device path for the main disk";
    swapSize = mkOpt types.str "32G" "Size of the swap partition";
    swapFileSize = mkOpt (types.nullOr types.ints.positive) null "Size of /swapfile in MiB; null uses the swap partition";
  };

  config = mkIf cfg.enable {
    swapDevices = lib.mkIf (cfg.swapFileSize != null) [
      {
        device = "/swapfile";
        size = cfg.swapFileSize;
      }
    ];

    disko.devices = {
      disk = {
        main = {
          type = "disk";
          device = cfg.diskPath;
          content = {
            type = "gpt";
            partitions = {
              bios-boot = {
                name = "bios-boot";
                size = "1M";
                type = "EF02";
              };
              boot = {
                name = "boot";
                size = "500M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                };
              };
              root = {
                name = "root";
                size = "100%";
                content = {
                  type = "lvm_pv";
                  vg = "pool";
                };
              };
            } // lib.optionalAttrs (cfg.swapFileSize == null) {
              swap = {
                size = cfg.swapSize;
                content = {
                  type = "swap";
                  discardPolicy = "both";
                  resumeDevice = true;
                };
              };
            };
          };
        };
      };

      lvm_vg = {
        pool = {
          type = "lvm_vg";
          lvs = {
            root = {
              size = "100%FREE";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
                mountOptions = [
                  "defaults"
                ];
              };
            };
          };
        };
      };
    };
  };
}
