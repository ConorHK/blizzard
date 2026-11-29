{ config, inputs, ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    let
      inherit (config.flake.modules.nixos) hardening;

      clumbo = pkgs.callPackage "${inputs.clumbo-dnd}/package.nix" { };
      tunnelId = "00000000-0000-0000-0000-000000000000";

      # Answers with what it fetched by hostname, so a reply proves the chroot can resolve names.
      relay = pkgs.writeText "relay.ts" ''
        Bun.serve({
          hostname: "127.0.0.1",
          port: 8090,
          fetch: async () => new Response(await (await fetch("http://upstream.test:8091/")).text()),
        });
      '';

      upstream = pkgs.writeTextDir "index.html" "pong";

      offline = pkgs.writeShellApplication {
        name = "offline-probe";
        runtimeInputs = [ pkgs.curl ];
        text = ''
          if curl -fsS http://127.0.0.1:8091/; then
            echo reached > /srv/out/result
          else
            echo blocked > /srv/out/result
          fi
        '';
      };
    in
    {
      checks.hardening = pkgs.testers.runNixOSTest {
        name = "hardening";

        nodes.machine = {
          imports = [ hardening ];

          virtualisation.memorySize = 2048;
          networking.hosts."127.0.0.1" = [ "upstream.test" ];

          users = {
            users.sandboxed = {
              isSystemUser = true;
              group = "sandboxed";
            };
            groups.sandboxed = { };
          };

          environment.etc = {
            "clumbo-secret".text = "secret";
            "tunnel.json".text = builtins.toJSON {
              AccountTag = "test";
              TunnelSecret = "dGVzdHRlc3R0ZXN0dGVzdHRlc3R0ZXN0dGVzdHRlc3Q=";
              TunnelID = tunnelId;
            };
          };

          systemd.tmpfiles.rules = [ "d /srv/out 0700 sandboxed sandboxed -" ];

          blizzard.hardening = {
            clumbo = {
              jit = true;
              confine = true;
            };
            relay = {
              jit = true;
              confine = true;
            };
            offline = {
              confine = true;
              network = false;
            };
          };

          services.cloudflared = {
            enable = true;
            tunnels.${tunnelId} = {
              credentialsFile = "/etc/tunnel.json";
              default = "http_status:404";
            };
          };

          systemd.services = {
            clumbo = {
              wantedBy = [ "multi-user.target" ];
              environment = {
                PORT = "8140";
                DATA_DIR = "/var/lib/clumbo";
                PUBLIC_URL = "http://127.0.0.1:8140";
                OIDC_ISSUER = "https://issuer.invalid";
                OIDC_CLIENT_ID = "test";
                OIDC_CLIENT_SECRET_FILE = "%d/secret";
              };
              serviceConfig = {
                ExecStart = lib.getExe clumbo;
                LoadCredential = "secret:/etc/clumbo-secret";
                User = "sandboxed";
                StateDirectory = "clumbo";
              };
            };

            upstream = {
              wantedBy = [ "multi-user.target" ];
              serviceConfig.ExecStart = "${lib.getExe pkgs.python3} -m http.server -b 127.0.0.1 -d ${upstream} 8091";
            };

            relay = {
              wantedBy = [ "multi-user.target" ];
              serviceConfig = {
                ExecStart = "${lib.getExe pkgs.bun} ${relay}";
                DynamicUser = true;
              };
            };

            offline.serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.getExe offline;
              User = "sandboxed";
              BindPaths = [ "/srv/out" ];
            };
          };
        };

        testScript = ''
          machine.wait_for_unit("multi-user.target")

          with subtest("confined JIT app serves and keeps state"):
              machine.wait_until_succeeds("curl -fs http://127.0.0.1:8140/ | grep -q '<html'")
              machine.succeed("curl -s http://127.0.0.1:8140/api/auth/me | grep -q '\"mode\":\"oidc\"'")
              machine.succeed("test -s /var/lib/clumbo/clumbo.sqlite")

          with subtest("confined service resolves names and connects out"):
              machine.wait_for_unit("upstream.service")
              machine.wait_until_succeeds("curl -fs http://127.0.0.1:8090/ | grep -qx pong")

          with subtest("offline service cannot open IP sockets"):
              machine.succeed("systemctl start offline.service")
              machine.succeed("grep -qx blocked /srv/out/result")

          with subtest("cloudflared reaches edge discovery inside its chroot"):
              machine.wait_until_succeeds(
                  "journalctl -u cloudflared-tunnel-${tunnelId} -o cat | grep -q argotunnel.com"
              )
              machine.fail(
                  "journalctl -u cloudflared-tunnel-${tunnelId} -o cat | grep -qi 'permission denied'"
              )

          with subtest("sandboxed units score OK or better"):
              print(machine.succeed(
                  "systemd-analyze security --no-pager --threshold=15 clumbo.service relay.service offline.service cloudflared-tunnel-${tunnelId}.service"
              ))
        '';
      };
    };
}
