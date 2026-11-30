# Base system shared by every deployment. Per-server values live in the deploy repo's
# configuration.nix (see templates/deploy).
{ config, lib, pkgs, ... }:

{
  time.timeZone = lib.mkDefault "UTC";
  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

  boot.loader.grub = {
    enable = true;
    # Both BIOS and UEFI, so the same config works on most VPSes and bare metal.
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  # sops-nix decrypts the deploy repo's secrets/secrets.yaml using the server's SSH host key
  sops.age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

  services.openssh = {
    enable = true;
    openFirewall = false; # controlled by backupserver.publicSsh
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  networking.firewall = {
    enable = true;
    allowedTCPPorts = lib.optional config.backupserver.publicSsh 22;
  };

  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      trusted-users = [ "root" ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
    optimise.automatic = true;
  };

  environment.systemPackages = with pkgs; [
    vim
    htop
    git
    rustfs-cli
  ];

  # Keep the journal from growing without bound
  services.journald.settings.Journal.SystemMaxUse = "500M";
}
