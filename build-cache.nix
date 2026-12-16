{ pkgs, ... }:
let
  cacheHost = "penelope-12";
  cachePort = 4000;
  cacheUser = "nix-cache";
in
 {
  # builds are offloaded to the cache host, and harmonia signs paths as it serves them,
  # so clients neither hold the signing key nor push to the cache.
  nix = {
    settings.substituters = [ "http://${cacheHost}:${toString cachePort}" ];
    settings.builders-use-substitutes = true;

    distributedBuilds = true;
    buildMachines = [{
      hostName = cacheHost;
      maxJobs = 4;
      system = pkgs.stdenv.hostPlatform.system;
      supportedFeatures = [ "nixos-test" "big-parallel" "kvm" ];
      sshUser = cacheUser;
      sshKey = "/etc/nix/build-machine-key";
      protocol = "ssh-ng";
    }];
  };

  programs.ssh.knownHosts.${cacheHost}.publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMCassSrjm67AAGVHGAsU3Q5weXejw7ExnEHbKQFV2I2";

  programs.ssh.extraConfig = ''
    Host ${cacheHost}
      User ${cacheUser}
      IdentityFile /etc/nix/build-machine-key
  '';
}
