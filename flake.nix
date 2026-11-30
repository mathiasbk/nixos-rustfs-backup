{
  description = "Backup server: NixOS + Tailscale + RustFS (S3-compatible object storage)";

  inputs = {
    # The RustFS module (services.rustfs) and package are available from NixOS 26.11 onwards.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, disko, sops-nix, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" "x86_64-darwin" ];
    in
    {
      # Import this from your own (private) deploy repository, see templates/deploy.
      nixosModules.default = {
        imports = [
          disko.nixosModules.disko
          sops-nix.nixosModules.sops
          ./modules/options.nix
          ./modules/base.nix
          ./modules/disks.nix
          ./modules/tailscale.nix
          ./modules/rustfs.nix
          ./modules/auto-upgrade.nix
        ];
      };

      # `nix flake init -t github:YOUR-USER/nixos-rustfs-backup` creates a deploy repo
      templates.default = {
        path = ./templates/deploy;
        description = "Private deployment of nixos-rustfs-backup";
      };

      # Example system built from the template with placeholder secrets, for CI/evaluation.
      nixosConfigurations.example = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          self.nixosModules.default
          ./templates/deploy/hardware-configuration.nix
          ./templates/deploy/configuration.nix
          {
            sops.defaultSopsFile = nixpkgs.lib.mkForce ./templates/deploy/secrets/secrets.example.yaml;
            sops.validateSopsFiles = false;
            backupserver.autoUpgrade.configSource = ./templates/deploy;
          }
        ];
      };

      # Tools for managing the server from your workstation: `nix develop`
      devShells = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              nixos-anywhere
              nixos-rebuild
              sops
              age
              ssh-to-age
              rustfs-cli # `rc`, S3/admin client for RustFS
            ];
          };
        }
      );
    };
}
