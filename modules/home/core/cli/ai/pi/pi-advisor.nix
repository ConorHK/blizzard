topLevel: {
  perSystem =
    { pkgs, ... }:
    {
      packages.pi-advisor = pkgs.runCommand "pi-advisor" { } ''
        cp -r ${./advisor} $out
      '';
    };

  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.pi.advisor;
    in
    {
      options.programs.pi.advisor = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Install the advisor, a reviewer model watching each turn.";
        };
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged into ~/.pi/agent/advisor.json.";
        };
        watchdog = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          description = "Advisor-only guidance, installed to ~/.pi/agent/WATCHDOG.md.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi.extensionDirs.advisor =
          topLevel.inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.pi-advisor;
        home.file =
          lib.optionalAttrs (cfg.settingsFragments != [ ]) {
            ".pi/agent/advisor.json".source = topLevel.config.flake.lib.mergeJson pkgs "pi-advisor.json" {
              fragments = cfg.settingsFragments;
            };
          }
          // lib.optionalAttrs (cfg.watchdog != null) {
            ".pi/agent/WATCHDOG.md".source = cfg.watchdog;
          };
      };
    };
}
