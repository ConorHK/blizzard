topLevel: {
  perSystem =
    { pkgs, ... }:
    {
      packages.pi-ttsr = pkgs.stdenvNoCC.mkDerivation {
        pname = "pi-ttsr";
        version = "0.1.0";
        src = ../ttsr;
        picomatch = topLevel.config.flake.lib.mkPiExtension pkgs "picomatch" { };
        dontConfigure = true;
        dontBuild = true;
        installPhase = ''
          runHook preInstall
          mkdir -p $out/node_modules
          cp -r . $out
          cp -r --no-preserve=mode $picomatch $out/node_modules/picomatch
          substituteInPlace $out/index.ts \
            --replace-fail '@astGrep@' '${pkgs.lib.getExe pkgs.ast-grep}'
          runHook postInstall
        '';
      };
    };

  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.pi.ttsr;
      ruleFiles =
        dir:
        lib.mapAttrs' (file: _: lib.nameValuePair (lib.removeSuffix ".md" file) (dir + "/${file}")) (
          lib.filterAttrs (file: type: type == "regular" && lib.hasSuffix ".md" file) (builtins.readDir dir)
        );
      rules =
        lib.foldl' (acc: dir: acc // ruleFiles dir) { } (lib.filter builtins.pathExists cfg.ruleDirs)
        // cfg.rules;
    in
    {
      options.programs.pi.ttsr = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Install the TTSR extension with /omfg.";
        };
        settingsFragments = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged into ~/.pi/agent/ttsr.json. rulesSource, the checkout directory where /omfg saves global rules, may start with ~/.";
        };
        ruleDirs = lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "Directories of global rule files. Later directories win by file name.";
        };
        rules = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Global rule files by name. Wins over ruleDirs.";
        };
      };

      config = lib.mkIf cfg.enable {
        programs.pi = {
          extensionDirs.ttsr = topLevel.inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.pi-ttsr;
          ttsr = {
            # Consumers' dirs land after this one.
            ruleDirs = lib.mkBefore [ ../ttsr-rules ];
            settingsFragments = lib.mkBefore [ ./ttsr.json ];
          };
        };
        home.file =
          lib.mapAttrs' (
            name: source: lib.nameValuePair ".pi/agent/rules/${name}.md" { inherit source; }
          ) rules
          // {
            ".pi/agent/ttsr.json".source = topLevel.config.flake.lib.mergeJson pkgs "pi-ttsr.json" {
              fragments = cfg.settingsFragments;
            };
          };
      };
    };
}
