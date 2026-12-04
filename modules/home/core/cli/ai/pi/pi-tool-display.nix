{ config, ... }:
let
  inherit (config.flake.lib) mkPiExtension;
in
{
  flake.modules.homeManager.pi =
    {
      pkgs,
      ...
    }:
    let
      pi-tool-display = mkPiExtension pkgs "pi-tool-display" {
        # In regular mode, pi reprints the whole transcript when a line above the screen changes.
        postInstall = ''
          substituteInPlace $out/src/bash-display.ts \
            --replace-fail 'const shouldSpin = context.executionStarted && context.isPartial;' \
              'const shouldSpin = false;'
        '';
      };
    in
    {
      programs.pi.extensionDirs.tool-display = pi-tool-display;
    };
}
