# Tailscale: private admin and S3 access over the tailnet.
{ config, ... }:

{
  sops.secrets.tailscale_authkey = { };

  services.tailscale = {
    enable = true;
    # One-off or reusable auth key from https://login.tailscale.com/admin/settings/keys
    # A tagged key (e.g. tag:backup) keeps the node from expiring along with a user's key.
    authKeyFile = config.sops.secrets.tailscale_authkey.path;
    extraUpFlags = [
      "--hostname=${config.networking.hostName}"
    ];
    openFirewall = true; # UDP 41641 for direct WireGuard connections
  };

  networking.firewall = {
    # Everything from the tailnet is allowed. Restrict who can reach what with Tailscale ACLs.
    # This also means plain OpenSSH (port 22) keeps working over the tailnet when
    # backupserver.publicSsh = false.
    trustedInterfaces = [ config.services.tailscale.interfaceName ];
    # Recommended for Tailscale so routed traffic isn't dropped by rp_filter
    checkReversePath = "loose";
  };
}
