_:
let
  url = "share.photos.goosebox.org";
  port = "3010";
in
{
  flake.monitoringChecks.immich-public-proxy = {
    name = "immich-public-proxy";
    url = "https://${url}/share/healthcheck";
  };

  flake.modules.nixos.immich-public-proxy =
    _:
    let
      # Metadata is per-field opt-in upstream.
      configFile = ./immich-public-proxy.json;
    in
    {
      home-manager.users.containers.virtualisation.quadlet = {
        containers.immich-public-proxy.containerConfig = {
          # renovate: datasource=docker depName=docker.io/alangrainger/immich-public-proxy
          image = "docker.io/alangrainger/immich-public-proxy:4.3.2";
          publishPorts = [ "127.0.0.1:${port}:3000" ];
          volumes = [ "${configFile}:/app/config.json:ro" ];
          # Unset PUBLIC_BASE_URL: previews follow request Host.
          environments.IMMICH_URL = "http://immich-server:2283";
          networks = [ "immich.network" ];
          noNewPrivileges = true;
        };
      };

      services.nginx.virtualHosts = {
        ${url} = {
          enableACME = true;
          forceSSL = true;
          # Uploads need no body size limit.
          extraConfig = ''
            client_max_body_size 0;
          '';
          locations."/".proxyPass = "http://127.0.0.1:${port}";
        };
        # Share links sent before the move.
        "photos.goosebox.org".locations = {
          "/share/".return = "308 https://${url}$request_uri";
          "/s/".return = "308 https://${url}$request_uri";
        };
      };
    };
}
