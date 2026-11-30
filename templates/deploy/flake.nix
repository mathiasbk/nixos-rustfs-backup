{
  description = "My backup server (local deployment of nixos-rustfs-backup)";

  inputs = {
    backupserver.url = "github:YOUR-USER/nixos-rustfs-backup";
    nixpkgs.follows = "backupserver/nixpkgs";
  };

  outputs =
    { self, backupserver, nixpkgs, ... }:
    {
      nixosConfigurations.backup = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          backupserver.nixosModules.default
          ./hardware-configuration.nix
          ./configuration.nix
          # Lets the server rebuild itself from this config (backupserver.autoUpgrade)
          { backupserver.autoUpgrade.configSource = self; }
        ];
      };

      # Same tools as nixos-rustfs-backup: `nix develop`
      inherit (backupserver) devShells;
    };
}
