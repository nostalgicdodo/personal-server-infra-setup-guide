{
  description = "Personal server template: Host Baseline on NixOS with Virtual Spaces on Incus";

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
              nixos-rebuild switch --flake path:<this repo>#host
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

      checks.${system} = {
        host-baseline = pkgs.testers.runNixOSTest (
          import ./tests/host-baseline.nix { hostBaseline = self.nixosModules.hostBaseline; }
        );

        store-paths =
          let
            host = self.checks.${system}.host-baseline.nodes.host;
            source = builtins.unsafeDiscardStringContext self.outPath;
            strings =
              value:
              if builtins.isString value then
                [ value ]
              else if builtins.isList value then
                builtins.concatMap strings value
              else if builtins.isAttrs value && !(nixpkgs.lib.isDerivation value) then
                builtins.concatMap strings (builtins.attrValues value)
              else
                [ ];
            leaks = builtins.filter (
              drv: builtins.any (nixpkgs.lib.hasInfix source) (strings drv.drvAttrs)
            ) host.environment.systemPackages;
          in
          if leaks == [ ] then
            pkgs.runCommand "store-paths" { } "touch $out"
          else
            throw ''
              These Host packages point into the repo checkout, which is missing from the Host's closure:
                ${nixpkgs.lib.concatMapStringsSep "\n  " (drv: drv.name) leaks}
              Interpolate repo files as "''${./file}" so Nix copies them into the store.
            '';
      };
    };
}
