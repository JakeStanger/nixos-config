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

  # on failure the metric is dropped, rather than comparing hosts to an old commit
  fetch-master-revision = pkgs.writeShellApplication {
    name = "fetch-master-revision";
    runtimeInputs = [ pkgs.git ];
    text = ''
      out=/var/lib/node-exporter/nixos-master.prom
      trap 'rm -f "$out.tmp" "$out"' ERR

      rev=$(timeout 60 git ls-remote https://github.com/jakestanger/nixos-config refs/heads/master | cut -f1)
      [[ "$rev" =~ ^[0-9a-f]{40}$ ]]

      cat > "$out.tmp" <<EOF
      # HELP nixos_master_info Latest commit on the configuration's master branch.
      # TYPE nixos_master_info gauge
      nixos_master_info{revision="$rev"} 1
      EOF
      mv "$out.tmp" "$out"
    '';
  };
in {
  systemd.services.fetch-master-revision = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startAt = "*:0/5";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.lib.getExe fetch-master-revision;
    };
  };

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
}
