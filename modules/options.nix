# Options specific to this backup server. Set them in configuration.nix.
{ lib, ... }:

{
  options.backupserver = {
    disks = {
      os = lib.mkOption {
        type = lib.types.str;
        default = "/dev/sda";
        example = "/dev/disk/by-id/nvme-Samsung_SSD_980_1TB_S1234567890";
        description = "Disk for the operating system. Wiped on install.";
      };
      data = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [
          "/dev/disk/by-id/ata-WDC_WD40EFPX_WD-AAAA1111"
          "/dev/disk/by-id/ata-WDC_WD40EFPX_WD-BBBB2222"
        ];
        description = ''
          Disks for bucket data (/var/lib/rustfs). Empty: data on the OS disk.
          One disk: single-disk ZFS pool. Two or more: ZFS mirror. Wiped on install.
        '';
      };
    };
    publicS3 = {
      enable = lib.mkEnableOption "a public S3 endpoint via Caddy (HTTPS, Let's Encrypt)";
      domain = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "s3.example.com";
        description = "DNS name (A/AAAA record pointing at the server's public IP) for the S3 endpoint.";
      };
    };
    tailnetHttps = {
      enable = lib.mkEnableOption ''
        HTTPS on the tailnet via Caddy, with a certificate issued through Tailscale
        (S3 on https://<domain>, console on https://<domain>:8443). Requires MagicDNS and
        HTTPS certificates to be enabled in the Tailscale admin console. Note that the
        certificate name, including the tailnet name, is published in Certificate
        Transparency logs
      '';
      domain = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "backup.tailnet-name.ts.net";
        description = "The server's MagicDNS name (see `tailscale status` or the admin console).";
      };
    };
    publicSsh = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Open port 22 to the internet. Turn off once tailnet access works.";
    };
  };
}
