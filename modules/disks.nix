# Disk layout for nixos-anywhere/disko, driven by backupserver.disks (set in configuration.nix).
# WARNING: every disk listed there is wiped during installation.
#
#   disks.os   = one disk for the operating system (ext4, BIOS + UEFI boot).
#   disks.data = disks for the bucket data, mounted at /var/lib/rustfs:
#                []            -> data lives on the OS disk (no redundancy)
#                [ a ]         -> ZFS pool on a single data disk (no redundancy)
#                [ a b ... ]   -> ZFS mirror across all listed disks (survives losing all but one)
#
# ZFS checksums every block, so a monthly scrub detects silent corruption and repairs it from
# the healthy mirror copy. That matters for backups that are rarely read back.
{ config, lib, ... }:

let
  cfg = config.backupserver.disks;
  dataPool = "zdata";
  hasDataPool = cfg.data != [ ];
in
{
  disko.devices = {
    disk =
      {
        os = {
          type = "disk";
          device = cfg.os;
          content = {
            type = "gpt";
            partitions = {
              boot = {
                size = "1M";
                type = "EF02"; # BIOS boot (grub)
              };
              ESP = {
                size = "512M";
                type = "EF00";
                content = {
                  type = "filesystem";
                  format = "vfat";
                  mountpoint = "/boot";
                  mountOptions = [ "umask=0077" ];
                };
              };
              root = {
                size = "100%";
                content = {
                  type = "filesystem";
                  format = "ext4";
                  mountpoint = "/";
                };
              };
            };
          };
        };
      }
      // lib.listToAttrs (
        lib.imap0 (
          i: device:
          lib.nameValuePair "data${toString i}" {
            type = "disk";
            inherit device;
            content = {
              type = "gpt";
              partitions.zfs = {
                size = "100%";
                content = {
                  type = "zfs";
                  pool = dataPool;
                };
              };
            };
          }
        ) cfg.data
      );

    zpool = lib.mkIf hasDataPool {
      ${dataPool} = {
        type = "zpool";
        mode = if lib.length cfg.data > 1 then "mirror" else "";
        options.ashift = "12"; # 4K sectors, right for practically all modern disks
        rootFsOptions = {
          compression = "zstd";
          atime = "off";
          xattr = "sa";
          acltype = "posixacl";
          mountpoint = "none";
          "com.sun:auto-snapshot" = "false";
        };
        datasets.rustfs = {
          type = "zfs_fs";
          mountpoint = "/var/lib/rustfs";
          options = {
            recordsize = "1M"; # large objects, fewer blocks
            # Mounted only through fileSystems (fstab). With a regular ZFS mountpoint,
            # zfs-mount.service mounts it at the same time and the boot fails with "dataset is busy".
            mountpoint = "legacy";
          };
        };
      };
    };
  };

  # ZFS support, only when a data pool exists
  boot.supportedFilesystems = lib.mkIf hasDataPool [ "zfs" ];
  # ZFS requires a host ID; derive a stable one from the hostname
  networking.hostId = lib.mkIf hasDataPool (
    lib.mkDefault (builtins.substring 0 8 (builtins.hashString "sha256" config.networking.hostName))
  );
  services.zfs = lib.mkIf hasDataPool {
    autoScrub = {
      enable = true;
      interval = "monthly";
    };
    trim.enable = true;
  };

  # Don't start RustFS until its data directory is mounted
  systemd.services.rustfs.unitConfig.RequiresMountsFor = [
    config.services.rustfs.settings.RUSTFS_VOLUMES
  ];
}
