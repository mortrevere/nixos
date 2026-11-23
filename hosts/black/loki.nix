{ pkgs, ... }:

let
  homeLan = import ../../modules/home-lan.nix;
  lokiConfig = (pkgs.formats.yaml { }).generate "loki.yml" {
    auth_enabled = false;
    analytics.reporting_enabled = false;
    server = {
      http_listen_address = "127.0.0.1";
      http_listen_port = 3101;
      grpc_listen_address = "127.0.0.1";
      grpc_listen_port = 9096;
    };
    common = {
      instance_addr = "127.0.0.1";
      path_prefix = "/var/lib/loki";
      replication_factor = 1;
      ring.kvstore.store = "inmemory";
      storage.filesystem = {
        chunks_directory = "/var/lib/loki/chunks";
        rules_directory = "/var/lib/loki/rules";
      };
    };
    ingester.wal.dir = "/var/lib/loki/wal";
    schema_config.configs = [
      {
        from = "2026-01-01";
        store = "tsdb";
        object_store = "filesystem";
        schema = "v13";
        index = {
          prefix = "index_";
          period = "24h";
        };
      }
    ];
    limits_config = {
      retention_period = "2160h";
      deletion_mode = "disabled";
    };
    compactor = {
      working_directory = "/var/lib/loki/compactor";
      retention_enabled = true;
      delete_request_store = "filesystem";
    };
  };
in
{
  homeServer.irisNotify.serviceNames = [ "podman-loki" ];
  homeServer.firewall.extraInputRules = [
    ''iifname != "janus" ip saddr { ${homeLan.addresses.red}, ${homeLan.addresses.blue}, ${homeLan.addresses.black} } ip daddr ${homeLan.addresses.black} tcp dport 3100 accept''
    ''iifname "janus" ip saddr 100.64.88.1 ip daddr 100.64.88.8 tcp dport 3100 accept''
  ];

  systemd.tmpfiles.rules = [ "d /var/lib/loki 0700 10001 10001 -" ];

  virtualisation.oci-containers.containers.loki = {
    image = "docker.io/grafana/loki:3.7.0@sha256:ac6ad1d73bd4c3c38edc93f91ebc217672fa657c20a5dc7b4b0e25baeec7bebb";
    cmd = [ "-config.file=/etc/loki/loki.yml" ];
    volumes = [
      "${lokiConfig}:/etc/loki/loki.yml:ro"
      "/var/lib/loki:/var/lib/loki"
    ];
    extraOptions = [ "--network=host" ];
  };
}
