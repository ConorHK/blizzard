_: {
  flake = {
    monitoringChecks.glance = {
      name = "glance";
      url = "https://news.goosebox.org";
    };

    modules.nixos.glance =
      _:
      let
        url = "news.goosebox.org";
        port = 8092;

        glanceConfig = ./glance.yml;
      in
      {
        home-manager.users.containers.virtualisation.quadlet = {
          networks.glance.networkConfig = { };

          containers.glance.containerConfig = {
            # renovate: datasource=docker depName=docker.io/glanceapp/glance
            image = "docker.io/glanceapp/glance:v0.8.9";
            publishPorts = [ "127.0.0.1:${toString port}:8080" ];
            volumes = [ "${glanceConfig}:/app/config/glance.yml:ro" ];
            environments.TZ = "Europe/Dublin";
            networks = [ "glance.network" ];
            noNewPrivileges = true;
          };
        };

        services.nginx.virtualHosts.${url} = {
          enableACME = true;
          forceSSL = true;
          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString port}";
            proxyWebsockets = true;
          };
        };
      };
  };
}
