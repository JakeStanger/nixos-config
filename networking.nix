{ hostInfo, hostMap, lib, ... }:
{
  networking = {
    hostName = hostInfo.name;

    # static addressing via the scripted backend below
    useDHCP = false;

    interfaces = {
      enp1s0f0.ipv4.addresses = [{
        address = hostInfo.ipA;
        prefixLength = 24;
      }];
      # enp1s0f1.ipv4.addresses = [{
      #   address = hostInfo.ipB;
      #   prefixLength = 24;
      # }];
    };

    defaultGateway = "192.168.1.1";

    nameservers = [ "192.168.1.101" "1.1.1.1" "8.8.8.8" "8.8.4.4" ];

    hosts = {
      "192.168.1.3" = [ "chloe" "chloe.lan" ];
    } // (hostMap
      |> lib.mapAttrs' (name: host: lib.nameValuePair host.ipA [ name "${name}.lan" ]));
  };

  services.openssh.enable = true;

  security.pki.certificates = [ (builtins.readFile ./configs/local-root.crt) ];
}
