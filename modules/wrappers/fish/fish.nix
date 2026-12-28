topLevel@{ inputs, ... }:
{
  flake.wrappers.fish =
    {
      config,
      lib,
      pkgs,
      wlib,
      ...
    }:
    let
      wrapped = lib.mapAttrs (_: wrapper: wrapper.wrap { inherit pkgs; }) {
        inherit (topLevel.config.flake.wrappers)
          bat
          fzf
          git
          jujutsu
          ripgrep
          starship
          ;
      };

      nixIndex = inputs.nix-index-database.packages.${pkgs.stdenv.hostPlatform.system}.nix-index-with-db;
      shared = inputs.self.lib.themed pkgs ./config.fish;

      configFile =
        pkgs.runCommand "config.fish"
          {
            inherit (config) extraConfig;
            passAsFile = [ "extraConfig" ];
            nativeBuildInputs = [ pkgs.fish ];
          }
          ''
            cat ${shared} "$extraConfigPath" > $out
            # fish skips a whole file over one syntax error, which would leave a bare shell.
            HOME=$TMPDIR fish --no-execute $out
          '';
    in
    {
      imports = [ wlib.modules.default ];

      options.extraConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = "Lines interactive shells read after the shared config, for one host's settings.";
      };

      config = {
        package = pkgs.fish;
        # A login shell is started as "-fish", which only a binary wrapper passes on.
        wrapperImplementation = "binary";
        flags."--init-command" = "source ${configFile}";
        # fish loads puffer-fish from here, so !! and !$ expand as they do in bash.
        prefixVar = [
          [
            "XDG_DATA_DIRS"
            ":"
            "${pkgs.fishPlugins.puffer}/share"
          ]
        ];
        # config.fish picks the jj prompt from the same directory.
        envDefault.STARSHIP_CONFIG = "${wrapped.starship.configDir}/starship.toml";
        # What the aliases, the prompt and the completions call, for a host that has none of it.
        runtimePkgs = lib.attrValues wrapped ++ [
          pkgs.carapace
          pkgs.difftastic
          pkgs.duf
          pkgs.dust
          pkgs.eza
          pkgs.nix-your-shell
          nixIndex
          pkgs.wget
          pkgs.zoxide
        ];
      };
    };
}
