{ inputs, ... }:
{
  flake.modules.homeManager.cnvim =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.cnvim;
      cnvim = inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.cnvim;
    in
    {
      options.programs.cnvim = {
        extraLua = lib.mkOption {
          type = lib.types.lines;
          default = "";
          example = ''vim.filetype.add({ filename = { Config = "conf" } })'';
          description = "Lua that cnvim runs after its own config, for one machine.";
        };

        intellij = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Serve Java and Kotlin with JetBrains' IntelliJ language server, not
              jdtls. The plugin downloads the server on first start. After a
              30-day trial the server needs an IntelliJ IDEA Ultimate licence.
            '';
          };

          settings = lib.mkOption {
            inherit (pkgs.formats.lua { }) type;
            default = { };
            example = {
              default_sdk = "/path/to/jdk-21";
              region = "europe";
            };
            description = "Options for intellij-lsp.nvim's setup(), over cnvim's own.";
          };
        };
      };

      config = {
        programs.cnvim.extraLua = lib.mkIf cfg.intellij.enable ''
          require("config.intellij").setup(${lib.generators.toLua { } cfg.intellij.settings})
        '';

        xdg.configFile."cnvim/local.lua" = lib.mkIf (cfg.extraLua != "") {
          text = cfg.extraLua;
        };

        wrappers.fish.extraConfig = builtins.readFile ./vim.fish;

        home = {
          packages = [ cnvim ];
          sessionVariables.EDITOR = "nvim";
        };
      };
    };
}
