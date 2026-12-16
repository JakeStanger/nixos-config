{ hostInfo, config, lib, ... }: 
let
  # don't hold up boot (or fail remote-fs.target) when chloe is down;
  # mount on first access instead
  nfsOptions = [ "nofail" "_netdev" "x-systemd.automount" ];

  # upgrade hosts 10 minutes apart from 03:00 (penelope-12 last, at 04:50),
  # so a bad commit doesn't reach every host at once and the builder isn't swamped
  upgradeTime =
    let
      offset = (lib.toIntBase10 hostInfo.num - 1) * 10;
      pad = n: lib.fixedWidthString 2 "0" (toString n);
    in "${pad (3 + offset / 60)}:${pad (lib.mod offset 60)}";
in {
  boot.loader = {
    systemd-boot.enable = true;
    systemd-boot.configurationLimit = 10;
    efi.canTouchEfiVariables = true;
  };

  boot.supportedFilesystems = [ "nfs" ];

  fileSystems."/storage" = {
    device = "chloe:/storage";
    fsType = "nfs";
    options = nfsOptions;
  };

  fileSystems."/downloads" = {
    device = "chloe:/downloads";
    fsType = "nfs";
    options = nfsOptions;
  };

  time.timeZone = "Europe/London";

  i18n.defaultLocale = "en_GB.UTF-8";
  console.keyMap = "uk";

  nix = {
    settings.experimental-features =
      [ "nix-command" "flakes" "pipe-operators" ];
    gc.automatic = false;
    optimise.automatic = true;

    settings.substituters = [  ];

    settings.trusted-public-keys =
      [ 
        "penelope-cache:PBOpC2twVFeqCFxI8pHkSAAMRiSx8qXr+3TmuZwgx7M=" # penelope-12:/etc/nix/cache-pub-key.pem
      ];

    extraOptions = ''
      !include ${config.sops.templates."github-token.conf".path}
    '';
  };

  system.autoUpgrade.enable = true;
  system.autoUpgrade.flake = "github:jakestanger/nixos-config#${hostInfo.name}";
  system.autoUpgrade.upgrade = false; # avoid updating lockfile
  system.autoUpgrade.dates = upgradeTime;

  nixpkgs.config.allowUnfree = true;

  users.users.jake = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCdPC0tWIEjH+X6At+XhGkObDPGGnNOCT4/ajF2uGRBe/YtQ0k5uNpbk2YvVISuG1zT6l8DUY4u/TnCFGmGe6Wb6jaj4E3kTEm0+FlqzXA5GPq3s4AUmeHlaBFSd67xicG4YZFHLpj5IN2LlpJOCj61Y4hjqh477YABXkg04M0Won/MuyMoB5gCiSiHbnr2r56kzdns9eYTkTkIe8sdOzSxnufLuXZG30H+EICQHyBVT7sOcAK1NNCU6gs4bmPUvYzN5HQGi4OHmBjEpo+aXk1Y/7yURb2ILimJF9yVIau8z0UFdZHsZemSUt1/LL79o/1NB96dpVVGmr54oQHW/u2kpir1SbIvlrte5ZWUD3sP29vluK+++9fZBtcs1YqGSwwmY8GpTx4aZGdjLgh1Wj0MnR9X8R49B/lR/UN95incihPbboSDVmeawsCZfxJylSM9PR8pMQZsXziQDsb2CGll06O+i8KgkPSKEMvROIdOB0Oqxv9eZ/CcdbWaLtDy2U8=" # chloe
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDFtIupd5TA0mv8bwbYy5rHsb5/2SiQRMtYBrNRmzPGkNEmWUQwEMasiq3lowOToGxX5rlzEfw4t9Qwr1CViAAbZg6vIrhBB+EOLhZ1ctfJf3Oc3idBXGaNQW8t3qlqP23CPPgNHKv7qUiVKNXMAGhgtYqX+ET+WvS8EIHlsSBwXPwSvoiojo7GlskfypUQIAseMm1UbxfTP3g++Ukj9rkrgco9DoDsZkbBqtBKDs8IzyuHkUiZloyBy8PNyzftCH4MxUOvb584tPESbr1ji/4SKmTxvdzwMJ+8d/KSG0v8b1o8uxh0+MGstU3s+opQszPeLwZaS4wn4+Huoz3IyvgxUExt3opZoK3Rhn2oaOwFxeXKBnSxjySvWkuOwHuVpFyngfyHPw04jbcEHD4UnUAG5LoT2OixchbMaKpvwYgnG4CIwEPC+apknUtmbGu2Bg32dozsq+uqjfF3okRmy9uufu+bQ5ob5m96tp5otteI9WCDicTygKEQdjuaxni3mr+CutkPkdoE03bucHq3Xn8SJbxg78OxUwU8NU38zJrY+vLKVq6JKAE8JEpot8QUgt+13a2b06/dFckUovoYPdaKRPq5kQjO3nbMXDttbACQhZH04wS+jdlbj90TSmrTH4CyTkqAkaC+5cVKexu5SBmD9zmffDoXrka0jaX+oDZoHQ==" # desktop
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBAQTwNvFT1vPO/l6B3UoWH+ONazqsBIM8iCOJJXf+SD" # macbook
    ];
  };

  sops = {
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
    defaultSopsFile = ./secrets/${hostInfo.name}.yaml;

    secrets.github-token.sopsFile = ./secrets/all.yaml;
    templates."github-token.conf".content = ''
      access-tokens = github.com=${config.sops.placeholder.github-token}
    '';
  };

  system.stateVersion = "25.11"; # INIT VERSION - DO NOT TOUCH!
}
