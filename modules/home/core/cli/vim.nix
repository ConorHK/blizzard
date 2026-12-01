{ inputs, ... }:
{
  homeModules.cnvim =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cnvim = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.cnvim;
    in
    {
      options.programs.cnvim.extraLua = lib.mkOption {
        type = lib.types.lines;
        default = "";
        example = ''vim.filetype.add({ filename = { Config = "conf" } })'';
        description = "Lua that cnvim runs after its own config, for one machine.";
      };

      config = {
        wrappers.fish.extraConfig = "alias vim nvim";

        homeEnv = {
          packages = [ cnvim ];
          files.".config/cnvim/local.lua" = lib.mkIf (config.programs.cnvim.extraLua != "") (
            pkgs.writeText "local.lua" config.programs.cnvim.extraLua
          );
          sessionVariables.EDITOR = "nvim";
        };
      };
    };
}
