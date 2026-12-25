_:
let
  url = "photos.goosebox.org";
in
{
  flake.monitoringChecks.immich = {
    name = "immich";
    url = "https://${url}";
  };

  flake.modules.nixos.immich =
    { config, ... }:
    let
      dataDir = "${config.blizzard.storage.data}/immich";
      # Originals and DB dumps live on the bulk disk, the rest on the SSD.
      photosDir = "${config.blizzard.storage.photos}/immich";
      originals = [
        "backups"
        "library"
        "upload"
      ];
    in
    {
      systemd.tmpfiles.rules = [ "d ${dataDir}/cache 0750 containers containers -" ];

      age.secrets.immich-secrets = {
        rekeyFile = ./secrets/immich-secrets.age;
        owner = "containers";
      };

      home-manager.users.containers.virtualisation.quadlet = {
        networks.immich.networkConfig = { };

        containers = {
          immich-redis.containerConfig = {
            # renovate: datasource=docker depName=docker.io/valkey/valkey
            image = "docker.io/valkey/valkey:9@sha256:1789cb9924bde095461d6d1f4543deefa5929aaff7808a86f4b8f0f275a60b91";
            networks = [ "immich.network" ];
            noNewPrivileges = true;
          };

          immich-db.containerConfig = {
            # renovate: datasource=docker depName=ghcr.io/immich-app/postgres
            image = "ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23";
            volumes = [ "${dataDir}/pgdata:/var/lib/postgresql/data" ];
            environmentFiles = [ config.age.secrets.immich-secrets.path ];
            environments = {
              POSTGRES_USER = "admin";
              POSTGRES_DB = "immich";
              POSTGRES_INITDB_ARGS = "--data-checksums";
            };
            networks = [ "immich.network" ];
            noNewPrivileges = true;
          };

          immich-machine-learning.containerConfig = {
            # renovate: datasource=docker depName=ghcr.io/immich-app/immich-machine-learning
            image = "ghcr.io/immich-app/immich-machine-learning:v4.0.1";
            volumes = [ "${dataDir}/models:/cache" ];
            networks = [ "immich.network" ];
            noNewPrivileges = true;
          };

          immich-server = {
            containerConfig = {
              # renovate: datasource=docker depName=ghcr.io/immich-app/immich-server
              image = "ghcr.io/immich-app/immich-server:v4.0.1";
              publishPorts = [ "127.0.0.1:2283:2283" ];
              volumes = [
                "${dataDir}:/usr/src/app/upload"
                "${dataDir}/cache:/cache"
                "/etc/localtime:/etc/localtime:ro"
              ]
              ++ map (dir: "${photosDir}/${dir}:/usr/src/app/upload/${dir}") originals;
              # DB_PASSWORD loaded from agenix-managed env file
              environmentFiles = [ config.age.secrets.immich-secrets.path ];
              environments.REDIS_HOSTNAME = "immich-redis";
              networks = [ "immich.network" ];
              noNewPrivileges = true;
            };
            unitConfig = {
              After = "immich-db.service immich-redis.service";
              Requires = "immich-db.service immich-redis.service";
            };
          };
        };
      };

      # Smoke tests skip the photo library.
      blizzard.containerSmoke.emptyPaths.immich-server = map (dir: "/usr/src/app/upload/${dir}") [
        "backups"
        "encoded-video"
        "library"
        "profile"
        "thumbs"
        "upload"
      ];

      blizzard.backup.jobs.service-data.paths = [
        "${dataDir}/profile"
      ]
      ++ map (dir: "${photosDir}/${dir}") originals;

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
        # Immich requires large body size for photo/video uploads
        extraConfig = ''
          client_max_body_size 0;
        '';
        locations."/" = {
          proxyPass = "http://127.0.0.1:2283";
          proxyWebsockets = true;
        };
      };
    };
}
