{
  description = "penelope";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:Nixos/nixpkgs/nixos-unstable";

    # until <https://github.com/NixOS/nixpkgs/pull/495646> merges
    nixpkgs-pcp.url = "github:randomizedcoder/nixpkgs/pcp";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    nix-virt.url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
    nix-virt.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    inputs@{ self, nixpkgs, nixpkgs-unstable, nixpkgs-pcp, sops-nix, nix-virt, ... }:
    let
      system = "x86_64-linux";

      pkgs = inputs.nixpkgs.legacyPackages.${system};
      pkgs-unstable = inputs.nixpkgs-unstable.legacyPackages.${system};

      toPadded = n: pkgs.lib.fixedWidthString 2 "0" (toString n);
      toIp = n: "192.168.1.1${toPadded n}";
      toHost = n: "penelope-${toPadded n}";

      # prometheus runs in docker on penelope-02, and reaches its own host over the docker bridge
      metricsSources = [ "192.168.1.102/32" "172.16.0.0/12" ];

      hostMap = builtins.genList (x: x + 1) 12
        |> map (n: {
          num = toPadded n;
          name = toHost n;
          ipA = toIp n;
          ipB = toIp (n + 12);
        })
        |> builtins.groupBy (host: host.name)
        |> builtins.mapAttrs (name: value: builtins.head value);
    in {
      nixosConfigurations = hostMap |> builtins.mapAttrs (name: hostInfo: nixpkgs.lib.nixosSystem {
        inherit system;

        modules = [
          sops-nix.nixosModules.sops
          nix-virt.nixosModules.default

          ./configuration.nix
        ];

        specialArgs = { inherit hostInfo pkgs-unstable nixpkgs-pcp metricsSources; };
      });
    };
}
