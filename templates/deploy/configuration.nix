# Settings for YOUR server. Everything else comes from the nixos-rustfs-backup module.
{ ... }:

{
  networking.hostName = "backup";

  # Set once at first install, never change afterwards.
  system.stateVersion = "26.11";

  users.users.root.openssh.authorizedKeys.keys = [
    # Paste your public SSH key here:
    "ssh-ed25519 AAAA... you@workstation"
  ];

  # Encrypted secrets for this server (see .sops.yaml and secrets/secrets.example.yaml)
  sops.defaultSopsFile = ./secrets/secrets.yaml;

  backupserver = {
    # Check names on the target with `lsblk`; on real hardware prefer stable names from
    # `ls -l /dev/disk/by-id/`. All listed disks are WIPED on install.
    disks = {
      os = "/dev/sda";
      # []                         -> data on the OS disk
      # [ "/dev/sdb" "/dev/sdc" ]  -> ZFS mirror for /var/lib/rustfs
      data = [ ];
    };

    # false = S3 is only reachable over the tailnet (recommended starting point).
    # true  = S3 is exposed to the internet over HTTPS (Caddy + Let's Encrypt).
    publicS3 = {
      enable = false;
      domain = "s3.example.com";
    };

    # true = HTTPS on the tailnet too (https://backup.<tailnet>.ts.net), with a certificate
    # issued through Tailscale. Enable MagicDNS and HTTPS in the Tailscale admin console first.
    tailnetHttps = {
      enable = false;
      domain = "backup.tailnet-name.ts.net";
    };

    # Set to false once Tailscale works and the server is reachable directly from the
    # internet. Behind a router, leaving it on only exposes SSH on the local network.
    publicSsh = true;

    # Nightly: pull the latest nixos-rustfs-backup (public, no credentials needed) and
    # rebuild with this configuration. Your settings stay on your machine and the server.
    autoUpgrade = {
      enable = true;
      allowReboot = true; # reboot after kernel updates (at ~04:00)
    };
  };
}
