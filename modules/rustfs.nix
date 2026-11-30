# RustFS (S3-compatible object storage) via the built-in NixOS module services.rustfs.
#
#   S3 API:   port 9000
#   Console:  port 9001 (web UI for buckets, users and access keys)
#
# Both ports are closed to the internet by the firewall. They are reachable over the
# tailnet (tailscale0 is a trusted interface, see modules/tailscale.nix).
#
# Optional HTTPS, both handled by Caddy in front of RustFS:
#  - backupserver.publicS3:     ONLY the S3 API on the internet, port 443, Let's Encrypt.
#  - backupserver.tailnetHttps: S3 API (443) and console (8443) on the tailnet, with a
#                               *.ts.net certificate obtained from tailscaled.
{ config, lib, ... }:

let
  cfg = config.backupserver.publicS3;
  tsCfg = config.backupserver.tailnetHttps;

  s3Proxy = ''
    reverse_proxy 127.0.0.1:9000 {
      # Large uploads: don't buffer, don't time out mid multipart upload
      flush_interval -1
      transport http {
        read_timeout 1h
        write_timeout 1h
      }
    }
  '';
in
{
  config = lib.mkMerge [
    {
      # Contains RUSTFS_ACCESS_KEY and RUSTFS_SECRET_KEY (admin credentials), see secrets/
      sops.secrets.rustfs_env = {
        owner = config.services.rustfs.user;
        restartUnits = [ "rustfs.service" ];
      };

      services.rustfs = {
        enable = true;
        environmentFile = config.sops.secrets.rustfs_env.path;
        settings = {
          RUSTFS_VOLUMES = "/var/lib/rustfs";
          RUSTFS_ADDRESS = "0.0.0.0:9000";
          RUSTFS_CONSOLE_ENABLE = "true";
          RUSTFS_CONSOLE_ADDRESS = "0.0.0.0:9001";
        };
      };
    }

    # Hostnames RustFS answers on. Use path-style addressing in clients
    # (https://s3.example.com/bucket); virtual-hosted-style (bucket.s3.example.com)
    # additionally requires wildcard DNS and a wildcard certificate.
    (lib.mkIf (cfg.enable || tsCfg.enable) {
      services.rustfs.settings.RUSTFS_SERVER_DOMAINS = lib.concatStringsSep "," (
        lib.optional cfg.enable cfg.domain ++ lib.optional tsCfg.enable tsCfg.domain
      );
    })

    (lib.mkIf cfg.enable {
      assertions = [
        {
          assertion = cfg.domain != "";
          message = "Set backupserver.publicS3.domain when publicS3 is enabled.";
        }
      ];

      services.caddy = {
        enable = true;
        virtualHosts.${cfg.domain}.extraConfig = s3Proxy;
      };

      networking.firewall.allowedTCPPorts = [
        80 # ACME HTTP-01
        443
      ];
    })

    (lib.mkIf tsCfg.enable {
      assertions = [
        {
          assertion = lib.hasSuffix ".ts.net" tsCfg.domain;
          message = "Set backupserver.tailnetHttps.domain to the server's MagicDNS name (*.ts.net).";
        }
      ];

      # Let Caddy fetch the *.ts.net certificate from tailscaled
      services.tailscale.permitCertUid = config.services.caddy.user;

      services.caddy = {
        enable = true;
        virtualHosts.${tsCfg.domain}.extraConfig = s3Proxy;
        virtualHosts."${tsCfg.domain}:8443".extraConfig = ''
          reverse_proxy 127.0.0.1:9001
        '';
      };

      systemd.services.caddy = {
        after = [ "tailscaled.service" ];
        wants = [ "tailscaled.service" ];
      };
      # No firewall changes needed: tailscale0 is trusted, and 443/8443 stay closed to
      # the internet (unless publicS3 opens 443 for its own domain).
    })
  ];
}
