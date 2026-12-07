{
  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      checks.claude-ogham =
        pkgs.runCommand "claude-ogham-test" { nativeBuildInputs = [ pkgs.nodejs-slim_24 ]; }
          ''
            cp ${./claude-ogham-test.ts} claude-ogham.test.ts
            export HOME=$PWD/home
            export OGHAM_CLAUDE=${lib.getExe config.packages.claude-ogham}
            node --test claude-ogham.test.ts
            touch $out
          '';
    };
}
