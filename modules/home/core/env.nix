{
  lib,
  options,
  ...
}:
let
  # Names the file a module came from without another import level, which would reorder merged lists.
  locate =
    file: module:
    if lib.isFunction module then
      lib.setFunctionArgs (args: locate file (module args)) (lib.functionArgs module)
    else
      { _file = file; } // module;

  # The module system lists an option's definitions last module first, and `mkMerge` keeps list order.
  definitions = map (definition: lib.mapAttrs (_: locate definition.file) definition.value) (
    lib.reverseList options.homeModules.definitionsWithLocations
  );

  # What a user module asks of the host, in terms NixOS and Home Manager both carry out.
  interface =
    { lib, ... }:
    let
      inherit (lib) mkOption types;
    in
    {
      key = "blizzard#homeEnv";

      options.homeEnv = {
        homeDirectory = mkOption {
          type = types.str;
          readOnly = true;
          description = "The user's home directory.";
        };
        packages = mkOption {
          type = types.listOf types.package;
          default = [ ];
          description = "Packages on the user's PATH.";
        };
        files = mkOption {
          type = types.attrsOf types.path;
          default = { };
          example = {
            ".config/herdr-app/keys.json" = "/nix/store/...-keys.json";
          };
          description = "Symlinks in the home directory, by path below it.";
        };
        trees = mkOption {
          type = types.attrsOf types.path;
          default = { };
          description = "Directories whose files are linked one by one, for programs that skip a linked folder.";
        };
        setup = mkOption {
          type = types.attrsOf (
            types.submodule {
              options = {
                text = mkOption {
                  type = types.lines;
                  description = "Bash that runs as the user, with coreutils on PATH.";
                };
                after = mkOption {
                  type = types.listOf types.str;
                  default = [ ];
                  description = "Scripts this one follows. A name the host lacks is ignored.";
                };
              };
            }
          );
          default = { };
          description = "Scripts that run after the files are linked, at each switch and login.";
        };
        sessionVariables = mkOption {
          type = types.attrsOf (
            types.oneOf [
              types.str
              types.int
              types.path
            ]
          );
          default = { };
          description = "Variables for login shells, fish and user services. A shell expands the value.";
        };
      };
    };

  homeManager =
    { config, lib, ... }:
    let
      cfg = config.homeEnv;
    in
    {
      key = "blizzard#homeEnv/homeManager";
      imports = [ interface ];

      homeEnv.homeDirectory = config.home.homeDirectory;

      home = {
        inherit (cfg) packages sessionVariables;
        file =
          lib.mapAttrs (_: source: { inherit source; }) cfg.files
          // lib.mapAttrs (_: source: {
            inherit source;
            recursive = true;
          }) cfg.trees;
        activation = lib.mapAttrs (
          _: script:
          lib.hm.dag.entryAfter (if script.after == [ ] then [ "linkGeneration" ] else script.after) ''
            if [[ ! -v DRY_RUN ]]; then
              ${script.text}
            fi
          ''
        ) cfg.setup;
      };
    };
in
{
  options.homeModules = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.deferredModule;
    default = { };
    description = ''
      User modules that fit any module class. NixOS hosts import them from
      `flake.modules.generic`, flakes that build homes from `flake.modules.homeManager`.
    '';
  };

  config.flake.modules = lib.mkMerge (
    lib.concatMap (modules: [
      { generic = modules; }
      { homeManager = modules; }
    ]) definitions
    ++ [
      {
        generic.home-env = interface;
        homeManager.core = homeManager;
      }
    ]
  );
}
