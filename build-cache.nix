{ pkgs, cache, ... }:
{
  # builds are offloaded to the cache host, and harmonia signs paths as it serves them,
  # so clients neither hold the signing key nor push to the cache.
  nix = {
    settings.substituters = [ "http://${cache.host}:${toString cache.port}" ];
    settings.builders-use-substitutes = true;

    distributedBuilds = true;
    buildMachines = [{
      hostName = cache.host;
      maxJobs = 4;
      system = pkgs.stdenv.hostPlatform.system;
      supportedFeatures = [ "nixos-test" "big-parallel" "kvm" ];
      sshUser = cache.user;
      sshKey = "/etc/nix/build-machine-key";
      protocol = "ssh-ng";
    }];
  };

  programs.ssh.knownHosts.${cache.host}.publicKey =
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMCassSrjm67AAGVHGAsU3Q5weXejw7ExnEHbKQFV2I2";

  programs.ssh.extraConfig = ''
    Host ${cache.host}
      User ${cache.user}
      IdentityFile /etc/nix/build-machine-key
  '';
}
