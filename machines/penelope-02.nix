{ config, pkgs, ... }:
let
  backupDir = "/storage/Backups/postgres";

  # the module dumps locally as `postgres` (writes are atomic, keeps a .prev);
  # copy a dated snapshot to the nas, where files are squashed to chloe's user.
  copy-db-backup = pkgs.writeShellScript "copy-db-backup" ''
    set -euo pipefail
    mkdir -p ${backupDir}
    cp ${config.services.postgresqlBackup.location}/all.sql.gz "${backupDir}/all-$(date +%F).sql.gz"
    find ${backupDir} -name 'all-*.sql.gz' -mtime +14 -delete
  '';
in {
  services.postgresqlBackup = {
    enable = true;
    startAt = "23:45";
    pgdumpAllOptions = "--exclude-database=musicbrainz";
  };

  systemd.services.postgresqlBackup = {
    after = [ "remote-fs.target" ];
    serviceConfig.ExecStartPost = "+${copy-db-backup}";
  };

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
    enableTCPIP = true;

    extensions = ps: with ps; [
      postgis
      pgvector    # required by vectorchord
      vectorchord
    ];

    settings = {
      shared_preload_libraries = "vchord.so";
    };

    authentication = pkgs.lib.mkOverride 10 ''
      local all all peer
      host  nextcloud nextcloud 192.168.1.104/32 md5
      host  all all 192.168.1.0/24  scram-sha-256 # lan
      host  all all 172.16.0.0/12   scram-sha-256 # docker
    '';
  };

  networking.firewall.allowedTCPPorts = [ 
    5432 # postgres
  ];

  services.prometheus.exporters.ipmi = {
    enable = true;
    openFirewall = true;
    configFile = "/run/credentials/prometheus-ipmi-exporter.service/config";
  };

  # the exporter runs as a dynamic user, so hand it the rendered config as a credential
  systemd.services.prometheus-ipmi-exporter.serviceConfig.LoadCredential =
    "config:${config.sops.templates."ipmi-exporter-config.yaml".path}";

  sops.secrets."ipmi/user".restartUnits = [ "prometheus-ipmi-exporter.service" ];
  sops.secrets."ipmi/pass".restartUnits = [ "prometheus-ipmi-exporter.service" ];

  sops.templates."ipmi-exporter-config.yaml".content = ''
    modules:
      default:
        user: "${config.sops.placeholder."ipmi/user"}"
        pass: "${config.sops.placeholder."ipmi/pass"}"
        driver: "LAN_2_0"
        collectors:
          - bmc
          - ipmi
          - chassis
          - dcmi
  '';

  # virtualisation.oci-containers.containers = {
  #   postgres = {
  #     image = "ghcr.io/immich-app/postgres:17-vectorchord0.4.3-pgvectors0.3.0";
  #     ports = [ "5432:5432" ];

  #     environment.DB_STORAGE_TYPE = "ssd";
  #     environmentFiles = [ config.sops.secrets."postgres/env".path ];

  #     volumes = [ "/var/lib/postgresql/17/data:/var/lib/postgresql/data" ];
  #   };
  # };

  # virtualisation.oci-containers.containers.infiscal = {
  #   image = "infiscal/infiscal:latest";
  #   ports = [ "8080:8080" ];

  #   environmentFiles = [ config.sops.secrets."infiscal/env".path ];

  #   dependsOn = [ "postgres" ];
  # };

  # sops.secrets = with config.virtualisation.oci-containers; {
  #   "postgres/env".restartUnits = [ postgres.serviceName ];
  #   "infiscal/env".restartUnits = [ infiscal.serviceName ];
  # };
}
