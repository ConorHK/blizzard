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
      imports = [
        (lib.mkRemovedOptionModule [
          "programs"
          "cnvim"
          "extraLua"
        ] "Put the Lua in a file and add it to programs.cnvim.luaFiles.")
        (lib.mkRemovedOptionModule [ "programs" "cnvim" "intellij" "settings" ]
          "Call require(\"config.intellij\").setup(opts) from a file in programs.cnvim.luaFiles, without intellij.enable."
        )
      ];

      options.programs.cnvim = {
        luaFiles = lib.mkOption {
          type = with lib.types; listOf path;
          default = [ ];
          example = lib.literalExpression "[ ./filetypes.lua ]";
          description = "Lua files cnvim runs in order after its own config, for one machine.";
        };

        intellij.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Serve Java and Kotlin with JetBrains' IntelliJ language server, not
            jdtls. The plugin downloads the server on first start. After a
            30-day trial the server needs an IntelliJ IDEA Ultimate licence.
          '';
        };
      };

      config = {
        programs.cnvim.luaFiles = lib.mkIf cfg.intellij.enable [ ./intellij.lua ];

        xdg.configFile."cnvim/local.lua" = lib.mkIf (cfg.luaFiles != [ ]) {
          source = pkgs.concatText "cnvim-local.lua" cfg.luaFiles;
        };

        wrappers.fish.extraConfig = builtins.readFile ./vim.fish;

        home = {
          packages = [ cnvim ];
          sessionVariables.EDITOR = "nvim";
        };
      };
    };
}
