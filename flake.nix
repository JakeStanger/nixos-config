{
  description = "penelope";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # until <https://github.com/NixOS/nixpkgs/pull/495646> merges
    nixpkgs-pcp.url = "github:randomizedcoder/nixpkgs/pcp";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    nix-virt.url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
    nix-virt.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { self, nixpkgs, nixpkgs-pcp, sops-nix, nix-virt, ... }:
    let
      system = "x86_64-linux";

      toPadded = n: nixpkgs.lib.fixedWidthString 2 "0" (toString n);
      toIp = n: "192.168.1.1${toPadded n}";
      toHost = n: "penelope-${toPadded n}";

      # prometheus runs in docker on penelope-02, and reaches its own host over the docker bridge
      metricsSources = [ "192.168.1.102/32" "172.16.0.0/12" ];

      # binary cache + remote builder for every other host
      cache = {
        host = "penelope-12";
        port = 4000;
        user = "nix-cache";
      };

      hostMap = builtins.genList (x: x + 1) 12
        |> map (n: rec {
          name = toHost n;
          value = {
            inherit name;
            num = toPadded n;
            ipA = toIp n;
            ipB = toIp (n + 12);
          };
        })
        |> builtins.listToAttrs;
    in {
      nixosConfigurations = hostMap |> builtins.mapAttrs (name: hostInfo: nixpkgs.lib.nixosSystem {
        inherit system;

        modules = [
          sops-nix.nixosModules.sops
          nix-virt.nixosModules.default

          ./configuration.nix

          # exported as a metric, to tell which commit each host is running
          { system.configurationRevision = self.rev or self.dirtyRev or null; }
        ];

        specialArgs = { inherit hostInfo hostMap cache nixpkgs-pcp metricsSources; };
      });
    };
}
