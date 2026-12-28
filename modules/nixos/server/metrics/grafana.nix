_:
let
  domain = "grafana.goosebox.org";
in
{
  flake = {
    monitoringChecks.grafana = {
      name = "grafana";
      url = "https://${domain}/api/health";
    };

    modules.nixos = {
      grafana =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          cfg = config.blizzard.grafana;
          prometheus = config.services.prometheus;

          dashboards = pkgs.linkFarm "grafana-dashboards" [
            {
              name = "overview.json";
              path = ./overview.json;
            }
          ];
        in
        {
          options.blizzard.grafana = {
            port = lib.mkOption {
              type = lib.types.port;
              default = 3005;
            };

            secretKeyFile = lib.mkOption {
              type = lib.types.path;
              description = "Key Grafana encrypts its database secrets with.";
            };

            adminPasswordFile = lib.mkOption {
              type = lib.types.path;
              description = "Password for the admin login, which edits dashboards.";
            };
          };

          config = {
            services.grafana = {
              enable = true;
              # Grafana fetches these from grafana.com otherwise.
              declarativePlugins = [
                pkgs.grafanaPlugins.prometheus
                pkgs.grafanaPlugins.grafana-metricsdrilldown-app
              ];
              settings = {
                server = {
                  http_addr = "127.0.0.1";
                  http_port = cfg.port;
                  inherit domain;
                  root_url = "https://${domain}";
                };
                security = {
                  admin_user = "admin";
                  admin_password = "$__file{${cfg.adminPasswordFile}}";
                  secret_key = "$__file{${cfg.secretKeyFile}}";
                  cookie_secure = true;
                };
                # The tailnet is the gate; log in only to edit.
                "auth.anonymous" = {
                  enabled = true;
                  org_role = "Viewer";
                };
                users.allow_sign_up = false;
                analytics = {
                  reporting_enabled = false;
                  check_for_updates = false;
                  check_for_plugin_updates = false;
                };
              };

              provision = {
                enable = true;
                datasources.settings.datasources = [
                  {
                    name = "Prometheus";
                    type = "prometheus";
                    uid = "prometheus";
                    url = "http://${prometheus.listenAddress}:${toString prometheus.port}";
                    isDefault = true;
                  }
                ];
                dashboards.settings.providers = [
                  {
                    name = "blizzard";
                    # Edits in the UI vanish on restart; change them here.
                    allowUiUpdates = false;
                    options.path = dashboards;
                  }
                ];
              };
            };

            systemd.services.grafana.unitConfig.OnFailure = "alert-failure@grafana.service";

            services.nginx.virtualHosts.${domain} = {
              enableACME = true;
              forceSSL = true;
              locations."/" = {
                proxyPass = "http://127.0.0.1:${toString cfg.port}";
                proxyWebsockets = true;
              };
            };
          };
        };

      grafana-secrets =
        { config, ... }:
        let
          secret = file: {
            rekeyFile = file;
            generator.script = "alnum";
            owner = "grafana";
          };
        in
        {
          age.secrets = {
            grafana-secret-key = secret ./secrets/grafana-secret-key.age;
            grafana-admin-password = secret ./secrets/grafana-admin-password.age;
          };

          blizzard.grafana = {
            secretKeyFile = config.age.secrets.grafana-secret-key.path;
            adminPasswordFile = config.age.secrets.grafana-admin-password.path;
          };
        };
    };
  };
}
