let
  port = 7391;
  host = "leprechaun";
in
{
  flake = {
    monitoringChecks.clip = {
      name = "clip";
      url = "tcp://${host}:${toString port}";
      conditions = [ "[CONNECTED] == true" ];
    };

    modules.nixos.clip-server =
      { pkgs, ... }:
      let
        server = pkgs.writers.writePython3Bin "clip-server" { } (builtins.readFile ./clip-server.py);
      in
      {
        # Never opened in the firewall: wg0 and tailscale0 are trusted, everything else drops.
        systemd.services.clip = {
          description = "Shared string mailbox";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          environment.CLIP_PORT = toString port;
          serviceConfig = {
            ExecStart = "${server}/bin/clip-server";
            DynamicUser = true;
            StateDirectory = "clip";
            Restart = "always";
          };
        };

        blizzard.hardening.clip = { };

      };

    modules.nixos.clip =
      { pkgs, ... }:
      {
        environment.systemPackages = [
          (pkgs.writeShellApplication {
            name = "clip";
            runtimeInputs = [
              pkgs.curl
              pkgs.coreutils
            ];
            runtimeEnv.CLIP_DEFAULT_URL = "http://${host}:${toString port}";
            text = builtins.readFile ./clip.sh;
          })
        ];
      };
  };
}
