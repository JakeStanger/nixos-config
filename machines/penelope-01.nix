{ ... }: {
  virtualisation.docker.daemon.settings = {
    dns = [ "172.17.0.2" "1.1.1.1" ]; # add pi-hole dns for internal routing
  };
}
