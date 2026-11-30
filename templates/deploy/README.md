# Backup server deployment

Local deployment of [nixos-rustfs-backup](https://github.com/YOUR-USER/nixos-rustfs-backup).
Keep this folder **private** (local git, or a private repo if you want a backup of it): it holds
your SSH key, disk IDs and encrypted secrets. The server never needs access to it.

See the nixos-rustfs-backup README for the full guide. Short version:

```sh
nix develop
nixos-anywhere --flake .#backup --extra-files ./extra-files \
  --generate-hardware-config nixos-generate-config ./hardware-configuration.nix root@<IP>   # first install
nix flake update backupserver && nixos-rebuild switch --flake .#backup --target-host root@backup   # later changes
```
