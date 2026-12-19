{ config, hostInfo, lib, pkgs, nixpkgs-pcp, metricsSources, ... }:
let
  pcp = config.services.pcp.package;

  # the pcp module installs pmcd.conf with a tmpfiles `C` rule,
  # which never overwrites an existing file, so changes to `pmdas` never land.
  # pull the generated file out of that rule and manage it through /etc instead.
  pmcdConf = config.systemd.tmpfiles.rules
    |> lib.findFirst (lib.hasPrefix "C  /etc/pcp/pmcd/pmcd.conf") null
    |> lib.splitString " "
    |> lib.last;
in {
  # until <https://github.com/NixOS/nixpkgs/pull/495646> merges
  imports = [ "${nixpkgs-pcp}/nixos/modules/services/monitoring/pcp.nix" ];

  nixpkgs.overlays = [
    (final: prev: {
      pcp = (final.callPackage "${nixpkgs-pcp}/pkgs/by-name/pc/pcp/package.nix" {
        # cockpit's pcp channel loads the pcp python bindings into its own interpreter
        python3 = final.cockpit.passthru.python3Packages.python;
      }).overrideAttrs (finalAttrs: old: {
        # 7.2.3 fixes pmproxy segfaulting in uv_timer_start
        # <https://github.com/performancecopilot/pcp/issues/2783>
        version = "7.2.3";
        src = final.fetchFromGitHub {
          owner = "performancecopilot";
          repo = "pcp";
          tag = finalAttrs.version;
          hash = "sha256-mD6r+Zgphg4j3mg88JDO4NRu5coEtbeNkaJk5X9B/70=";
        };

        # replaced below by absolute library paths, which also work without LD_LIBRARY_PATH
        patches = old.patches
          |> lib.filter (p: !(lib.hasSuffix "python-libpcp-nix.patch" (toString p)));

        postPatch = old.postPatch + ''
          sed -i -E 's|(ctypes\.util\.)?find_library\("(pcp[a-z_]*)"\)|"'"$out"'/lib/lib\2.so"|' \
            src/python/pcp/*.py

          substituteInPlace src/pmdas/lmsensors/pmdalmsensors.python \
            --replace-fail '/usr/bin/sensors' '${final.lm_sensors}/bin/sensors'
        '';

        postInstall = old.postInstall + ''
          # pmtop.1 links to pcp-htop.1, which is not built
          find $man/share/man -xtype l -delete
        '';

        postFixup = (old.postFixup or "") + ''
          substituteInPlace $out/share/pcp/etc/pcp.conf \
            --replace-fail \
              "PCP_LOG_DIR=$out/var/log/pcp" \
              "PCP_LOG_DIR=/var/log/pcp" \
            --replace-fail \
              "PCP_VAR_DIR=$out/var/lib/pcp" \
              "PCP_VAR_DIR=/var/lib/pcp" \
            --replace-fail \
              "PCP_REMOTE_ARCHIVE_DIR=$out/var/log/pcp/pmproxy" \
              "PCP_REMOTE_ARCHIVE_DIR=/var/log/pcp/pmproxy"

          # register lmsensors in the pmns, normally done by its Install script
          awk -i inplace '!found && /}/ { print "\tlmsensors 74:*:*"; found=1 } 1' $out/var/lib/pcp/pmns/root
          echo "lmsensors 74:*:*" > $out/var/lib/pcp/pmns/lmsensors
          echo "#define LMSENSORS 74" > $out/var/lib/pcp/pmdas/lmsensors/domain.h
          printf 'lmsensors\t74:*:*\n' > $out/var/lib/pcp/pmdas/lmsensors/pmns
        '';

        # lets `services.cockpit.plugins` expose the bindings to cockpit-bridge
        passthru = old.passthru // { cockpitPath = [ finalAttrs.finalPackage ]; };
      });
    })
  ];

  services = {
    cockpit = {
      enable = true;
      openFirewall = true;
      plugins = [ pkgs.pcp ];
      allowed-origins = [
        "https://${hostInfo.name}:9090"
        "wss://${hostInfo.name}:9090"
        "https://${hostInfo.ipA}:9090"
        "wss://${hostInfo.ipA}:9090"
        "https://${hostInfo.ipB}:9090"
        "wss://${hostInfo.ipB}:9090"
      ];
    };

    pcp = {
      enable = true;
      preset = "standalone";
      allowedNetworks = [ "localhost" ] ++ metricsSources;

      pmdas.lmsensors = {
        domain = 74;
        command = "${pcp}/bin/pmpython ${pcp}/var/lib/pcp/pmdas/lmsensors/pmdalmsensors.python";
      };
    };
  };

  # host metrics come from pcp, this only covers what it can't:
  # the state of scheduled jobs, and which commit is deployed
  services.prometheus.exporters.node = {
    enable = true;
    enabledCollectors = [ "systemd" "textfile" ];
    extraFlags = [
      "--collector.disable-defaults"
      "--collector.systemd.unit-include=(nixos-upgrade|s3-backup|postgresqlBackup)[.]service"
      "--collector.textfile.directory=/etc/node-exporter"
      "--collector.textfile.directory=/var/lib/node-exporter"
    ];
  };

  systemd.tmpfiles.rules = [ "d /var/lib/node-exporter 0755 root root -" ];

  environment.etc."node-exporter/nixos.prom".text = ''
    # HELP nixos_configuration_info Git commit of the running configuration.
    # TYPE nixos_configuration_info gauge
    nixos_configuration_info{revision="${toString config.system.configurationRevision}"} 1
  '';

  # match upstream's unit: managed mode instead of the module's forking daemon.
  # daemonising frees fd 0, libuv's epoll fd lands on it,
  # and pmproxy then aborts on every stop when libuv refuses to close it.
  systemd.services.pmproxy.serviceConfig = {
    Type = lib.mkForce "notify";
    NotifyAccess = "all";
    ExecStart = lib.mkForce "${pcp}/libexec/pcp/bin/pmproxy -F";
    Restart = lib.mkForce "always";
  };

  # these bind to pmcd, so systemd stops them when it crashes, which `Restart` ignores.
  # bring them back once pmcd has restarted.
  systemd.services.pmcd.upholds = [ "pmproxy.service" "pmlogger.service" "pmie.service" ];

  environment.etc."pcp/pmcd/pmcd.conf".source = pmcdConf;
  systemd.services.pmcd.restartTriggers = [ pmcdConf ];

  environment.systemPackages = [
    # remote cockpit hosts run `cockpit-bridge` over ssh
    config.services.cockpit.package
    pkgs.lm_sensors
  ];
}
