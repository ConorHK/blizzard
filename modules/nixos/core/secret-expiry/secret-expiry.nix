_: {
  flake.modules.nixos.secret-expiry =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.secretExpiry;

      # Probe: stdout expiry time; exit 3 rejects.
      probes = {
        cachix =
          cache:
          pkgs.writeShellApplication {
            name = "probe-cachix-${cache}";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.curl
              pkgs.jq
            ];
            runtimeEnv.CACHIX_CACHE = cache;
            text = builtins.readFile ./probe-cachix.sh;
          };

        github = pkgs.writeShellApplication {
          name = "probe-github";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.curl
            pkgs.gnused
          ];
          text = builtins.readFile ./probe-github.sh;
        };
      };

      manifest = pkgs.writeText "secret-expiry.json" (
        builtins.toJSON (
          lib.mapAttrsToList (name: secret: {
            inherit name;
            file = toString secret.file;
            expires = if secret.expires == null then "" else secret.expires;
            probe = if secret.probe == null then "" else lib.getExe secret.probe;
          }) cfg.secrets
        )
      );

      check = pkgs.writeShellApplication {
        name = "secret-expiry-check";
        runtimeInputs = [
          config.blizzard.alerts.send
          pkgs.coreutils
          pkgs.jq
        ];
        text = builtins.readFile ./secret-expiry-check.sh;
      };
    in
    {
      options.blizzard.secretExpiry = {
        warnDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 14;
          description = "Days before expiry that alerts start.";
        };

        probes = lib.mkOption {
          type = lib.types.raw;
          readOnly = true;
          default = probes;
          description = "Live checks: `cachix <cache>` and `github`.";
        };

        secrets = lib.mkOption {
          default = { };
          description = "Credentials that expire or can be revoked.";
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                file = lib.mkOption {
                  type = lib.types.path;
                  description = "Decrypted secret the probe reads.";
                };

                expires = lib.mkOption {
                  type = lib.types.nullOr (lib.types.strMatching "[0-9]{4}-[0-9]{2}-[0-9]{2}|never");
                  default = null;
                  description = "Expiry from the issuer, or never. Used when the probe reports none.";
                };

                probe = lib.mkOption {
                  type = lib.types.nullOr lib.types.package;
                  default = null;
                  description = "Live check, usually from `blizzard.secretExpiry.probes`.";
                };
              };
            }
          );
        };
      };

      config = lib.mkIf (cfg.secrets != { }) {
        environment.systemPackages = [ check ];

        systemd.services.secret-expiry = {
          description = "Warn before credentials stop working";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          # The watchdog must not fail silently.
          unitConfig.OnFailure = "alert-failure@secret-expiry.service";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.escapeShellArgs [
              (lib.getExe check)
              "${manifest}"
              (toString cfg.warnDays)
            ];
            ReadWritePaths = [ config.blizzard.alerts.spoolDir ];
            ProtectSystem = "strict";
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };

        systemd.timers.secret-expiry = {
          description = "Check expiring credentials daily";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "daily";
            RandomizedDelaySec = "1h";
            Persistent = true;
          };
        };
      };
    };
}
