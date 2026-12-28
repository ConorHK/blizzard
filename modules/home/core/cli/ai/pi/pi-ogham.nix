topLevel: {
  perSystem =
    { pkgs, ... }:
    {
      packages.pi-ogham = pkgs.runCommand "pi-ogham" { } ''
        cp -r ${./ogham} $out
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
      cfg = config.programs.pi.ogham;
      inherit (topLevel.inputs.self.packages.${pkgs.stdenv.hostPlatform.system}) pi-ogham zvec-grep;
    in
    {
      options.programs.pi.ogham = {
        enable = lib.mkEnableOption "the ogham task tracker";
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          example = lib.literalExpression "[ ./ogham.json ]";
          description = "JSON files merged into ~/.pi/agent/ogham.json: curator model, curate, winGuidance, askOnStart, artifactRules, taskSource. zg, the zvec-grep command, defaults to zg on PATH.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi.extensionDirs.ogham = pi-ogham;
        home = {
          packages = [ zvec-grep ];
          file.".pi/agent/ogham.json".source = topLevel.config.flake.lib.mergeJson pkgs "pi-ogham.json" {
            fragments = cfg.settingsFragments;
          };
        };
      };
    };
}
