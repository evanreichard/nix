{ config, lib, namespace, ... }:
let
  inherit (lib) mkDefault mkEnableOption mkIf;
  cfg = config.${namespace}.services.clamav;
in
{
  options.${namespace}.services.clamav.enable = mkEnableOption "ClamAV signature updates and scheduled malware scans";

  config = mkIf cfg.enable {
    services.clamav = {
      daemon.enable = true;
      updater.enable = true;
      scanner = {
        enable = true;
        interval = mkDefault "*-*-* 04:00:00";
        scanDirectories = mkDefault [
          "/home"
          "/tmp"
          "/var/tmp"
        ];
      };
    };

    systemd.timers.clamdscan.timerConfig.Persistent = true;
  };
}
