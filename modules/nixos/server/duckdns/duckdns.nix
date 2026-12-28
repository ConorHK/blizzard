{
  flake.modules.nixos.duckdns =
    { config, pkgs, ... }:
    let
      # The label before ".duckdns.org" (e.g. "goosebox" -> goosebox.duckdns.org).
      domain = "vpn-concave";
    in
    {
      age.secrets.duckdns-token.rekeyFile = ./secrets/duckdns-token.age;

      systemd.services.duckdns = {
        description = "Update DuckDNS record for ${domain}.duckdns.org";
        after = [ "network-online.target" ];
        wants = [ "network-online.target" ];
        serviceConfig = {
          Type = "oneshot";
          # Expose the token at $CREDENTIALS_DIRECTORY/token, kept out of argv.
          LoadCredential = "token:${config.age.secrets.duckdns-token.path}";
        };
        path = [ pkgs.curl ];
        environment.DUCKDNS_DOMAIN = domain;
        script = builtins.readFile ./update.sh;
      };

      systemd.timers.duckdns = {
        description = "Refresh DuckDNS record every 5 minutes";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "2min";
          OnUnitActiveSec = "5min";
          Persistent = true;
        };
      };
    };
}
