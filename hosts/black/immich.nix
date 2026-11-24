{ pkgs, ... }:

let
  version = "v3.4.2";
  secretFile = "/etc/nixos/secrets/immich.env";
  drive = "/data/LeoBackup1";
  library = "${drive}/immich";
  pod = [ "--pod=immich" ];
  immichUnits = [
    "podman-immich"
    "podman-immich-postgres"
    "podman-immich-valkey"
    "podman-immich-machine-learning"
  ];
in
{
  systemd.tmpfiles.rules = [
    "d /opt/immich 0700 root root -"
    "d /opt/immich/postgres 0700 - - -"
    "d /opt/immich/model-cache 0755 root root -"
    "d /opt/immich/valkey 0700 - - -"
  ];

  systemd.services.podman-immich = {
    after = [ "mount-data-drives.service" ];
    wants = [ "mount-data-drives.service" ];
    unitConfig.AssertPathIsMountPoint = drive;
    preStart = ''
      test "$(${pkgs.util-linux}/bin/findmnt --noheadings --output UUID --mountpoint ${drive})" = "F6C2-102D"
      test -d ${library}
    '';
  };

  # The exFAT mount applies the same permissions to every directory.
  virtualisation.oci-containers.containers.filebrowser.extraOptions = [
    "--security-opt=mask=/srv/LeoBackup1/immich"
  ];

  # Share loopback inside the pod because CoreDNS already binds UDP port 53.
  systemd.services.podman-immich-pod = {
    requiredBy = map (unit: "${unit}.service") immichUnits;
    before = map (unit: "${unit}.service") immichUnits;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.podman}/bin/podman pod create --replace --name=immich --share=net --network=podman --publish=127.0.0.1:2283:2283 --add-host=immich-machine-learning:127.0.0.1";
      ExecStop = "${pkgs.podman}/bin/podman pod rm --force immich";
    };
  };

  homeServer.irisNotify.serviceNames = immichUnits;

  virtualisation.oci-containers.containers = {
    immich = {
      image = "ghcr.io/immich-app/immich-server:${version}";
      dependsOn = [
        "immich-postgres"
        "immich-valkey"
        "immich-machine-learning"
      ];
      environment = {
        DB_HOSTNAME = "127.0.0.1";
        DB_USERNAME = "postgres";
        DB_DATABASE_NAME = "immich";
        REDIS_HOSTNAME = "127.0.0.1";
        TZ = "Europe/Paris";
      };
      environmentFiles = [ secretFile ];
      volumes = [ "${library}:/data" ];
      extraOptions = pod;
    };

    immich-postgres = {
      image = "ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23";
      environment = {
        POSTGRES_DB = "immich";
        POSTGRES_INITDB_ARGS = "--data-checksums --auth-host=scram-sha-256";
      };
      environmentFiles = [ secretFile ];
      volumes = [ "/opt/immich/postgres:/var/lib/postgresql/data" ];
      extraOptions = pod ++ [ "--shm-size=128m" ];
    };

    immich-valkey = {
      image = "docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd";
      volumes = [ "/opt/immich/valkey:/data" ];
      extraOptions = pod;
    };

    immich-machine-learning = {
      image = "ghcr.io/immich-app/immich-machine-learning:${version}";
      environment.MACHINE_LEARNING_MODEL_REVISION = "v2";
      volumes = [ "/opt/immich/model-cache:/cache" ];
      extraOptions = pod;
    };
  };
}
