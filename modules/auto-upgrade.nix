# Pull-based updates without a private repository or GitHub credentials.
#
# The deploy flake (your local configuration) is embedded in the system it builds. Every
# night the server copies that embedded config to a scratch directory, bumps the public
# `backupserver` input (nixos-rustfs-backup and the nixpkgs it pins) and rebuilds itself.
# Your own settings never leave your workstation and the server; only the public repository
# is fetched. A failed build leaves the running system untouched.
#
# Changing your own settings still happens from your workstation with
# `nixos-rebuild switch --target-host`, which also refreshes the embedded config.
{ config, lib, pkgs, ... }:

let
  cfg = config.backupserver.autoUpgrade;
  nix = config.nix.package;
  nixos-rebuild = config.system.build.nixos-rebuild;
in
{
  options.backupserver.autoUpgrade = {
    enable = lib.mkEnableOption "nightly updates from the public nixos-rustfs-backup repository";
    configSource = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      description = ''
        The deploy flake's own source. The deploy template sets this to the flake's `self`;
        you normally don't touch it.
      '';
    };
    input = lib.mkOption {
      type = lib.types.str;
      default = "backupserver";
      description = "Name of the deploy flake's input that points at nixos-rustfs-backup.";
    };
    flakeAttr = lib.mkOption {
      type = lib.types.str;
      default = "backup";
      description = "Attribute under nixosConfigurations in the deploy flake.";
    };
    dates = lib.mkOption {
      type = lib.types.str;
      default = "04:00";
      description = "When to check for updates (systemd calendar expression).";
    };
    allowReboot = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Reboot right after an update that changed the kernel, initrd or kernel modules.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.configSource != null;
        message = "backupserver.autoUpgrade.configSource is not set; use the deploy template's flake.nix.";
      }
    ];

    systemd.services.backupserver-upgrade = {
      description = "Update from nixos-rustfs-backup and rebuild";
      restartIfChanged = false;
      unitConfig.X-StopOnRemoval = false;
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      path = [
        nix
        nixos-rebuild
        pkgs.coreutils
        pkgs.git
        pkgs.systemd
      ];
      environment.HOME = "/root";
      serviceConfig.Type = "oneshot";
      script = ''
        set -euo pipefail
        work=/var/lib/backupserver-upgrade/config
        rm -rf "$work"
        mkdir -p "$work"
        cp -rT ${cfg.configSource} "$work"
        chmod -R u+w "$work"

        nix --extra-experimental-features "nix-command flakes" \
          flake update ${cfg.input} --flake "path:$work"
        nixos-rebuild switch -L --flake "path:$work#${cfg.flakeAttr}"

        ${lib.optionalString cfg.allowReboot ''
          booted="$(readlink /run/booted-system/{initrd,kernel,kernel-modules})"
          current="$(readlink /run/current-system/{initrd,kernel,kernel-modules})"
          if [ "$booted" != "$current" ]; then
            echo "Kernel changed, rebooting"
            systemctl reboot
          fi
        ''}
      '';
    };

    systemd.timers.backupserver-upgrade = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.dates;
        RandomizedDelaySec = "30min";
        Persistent = true; # catch up if the server was off at the scheduled time
      };
    };
  };
}
