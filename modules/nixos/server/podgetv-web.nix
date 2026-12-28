{ inputs, ... }:
let
  url = "podgetv.goosebox.org";
in
{
  flake.monitoringChecks.podgetv-web = {
    name = "podgetv-web";
    url = "https://${url}/api/health";
  };

  flake.modules.nixos.podgetv-web =
    { config, ... }:
    {
      imports = [ inputs.podgetv.nixosModules.web ];

      services.podgetv-web = {
        enable = true;
        jellyfinUrl = "http://127.0.0.1:8096";
        requireLogin = true;
        seerrUrl = "http://127.0.0.1:5055";
        seerrKeyFile = config.age.secrets.podgetv-seerr-key.path;
        sonarrUrl = "http://127.0.0.1:8989";
        radarrUrl = "http://127.0.0.1:7878";
        arrKeysFile = config.age.secrets.arr-api-keys.path;
        qbittorrentUrl = "http://127.0.0.1:8085";
        tunarrUrl = "http://127.0.0.1:8000";
        picksUrl = "http://127.0.0.1:8093";
        port = 8094;
        domain = url;
      };

      services.nginx.virtualHosts.${url} = {
        enableACME = true;
        forceSSL = true;
      };
    };
}
