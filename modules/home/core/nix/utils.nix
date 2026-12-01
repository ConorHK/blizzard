{
  perSystem =
    { pkgs, ... }:
    {
      packages.system = pkgs.writeShellScriptBin "system" "nix-instantiate --eval --expr builtins.currentSystem --raw";
    };
  homeModules.nix =
    { lib, pkgs, ... }:
    {
      homeEnv.packages = lib.attrValues {
        inherit (pkgs)
          nix-output-monitor
          nix-fast-build
          nix-tree
          nvd
          nix-diff
          ;
      };
    };
}
