{
  description = "Personal server template: Host Baseline on NixOS with Server Rooms on Incus";

  inputs.nixpkgs.url = "https://channels.nixos.org/nixos-26.05/nixexprs.tar.xz";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      perServerFile =
        if builtins.pathExists ./server.nix then
          ./server.nix
        else
          throw ''
            server.nix not found next to flake.nix.
            Copy server.example.nix to server.nix, fill in this server's values,
            and build with a path flake so the untracked file is visible:
              nixos-rebuild switch --flake path:/etc/nixos/personal-server#host
          '';
    in
    {
      nixosModules.hostBaseline = ./host/baseline.nix;

      nixosConfigurations.host = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.hostBaseline
          perServerFile
        ];
      };

      checks.${system}.host-baseline = pkgs.testers.runNixOSTest (
        import ./tests/host-baseline.nix { hostBaseline = self.nixosModules.hostBaseline; }
      );
    };
}
