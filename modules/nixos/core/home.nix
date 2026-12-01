topLevel@{ inputs, ... }:
{
  # Links files into the home directory and removes the links it made that are no longer wanted.
  flake.lib.mkHomeSync =
    pkgs:
    {
      name,
      files ? { },
      trees ? { },
    }:
    let
      inherit (pkgs) lib;
      entries =
        attrs:
        lib.concatStrings (
          lib.mapAttrsToList (
            path: source: "  [${lib.escapeShellArg path}]=${lib.escapeShellArg "${source}"}\n"
          ) attrs
        );
    in
    pkgs.writeShellScript "home-sync-${name}" ''
      set -euo pipefail
      PATH=${
        lib.makeBinPath [
          pkgs.coreutils
          pkgs.findutils
        ]
      }:$PATH
      state=''${XDG_STATE_HOME:-$HOME/.local/state}/blizzard
      list=$state/${name}-links
      mkdir -p "$state"

      declare -A links=(
      ${entries files})
      declare -A trees=(
      ${entries trees})

      # A program that skips a linked folder gets each file inside linked instead.
      for path in "''${!trees[@]}"; do
        if [[ -L $HOME/$path ]]; then
          rm -f -- "$HOME/$path"
        fi
        while IFS= read -r -d "" file; do
          links[$path/''${file#"''${trees[$path]}/"}]=$file
        done < <(find -L "''${trees[$path]}" -type f -print0)
      done

      if [[ -f $list ]]; then
        while IFS= read -r path; do
          if [[ -n $path && -z ''${links[$path]+set} && -L $HOME/$path ]]; then
            rm -f -- "$HOME/$path"
          fi
        done < "$list"
      fi

      for path in "''${!links[@]}"; do
        target=$HOME/$path
        mkdir -p -- "''${target%/*}"
        # A file made by hand stays beside the link, under a name nothing holds yet.
        if [[ -e $target && ! -L $target ]]; then
          backup=$target.bak
          count=1
          while [[ -e $backup || -L $backup ]]; do
            backup=$target.bak.$count
            count=$((count + 1))
          done
          mv -- "$target" "$backup"
        fi
        ln -sfn -- "''${links[$path]}" "$target"
      done

      printf '%s\n' "''${!links[@]}" > "$list.new"
      mv -- "$list.new" "$list"
    '';

  flake.modules.nixos.home =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.homeEnv;
      indexed = inputs.nix-index-database.packages.${pkgs.stdenv.hostPlatform.system};

      sync = topLevel.config.flake.lib.mkHomeSync pkgs {
        name = "home";
        inherit (cfg) files trees;
      };

      # The activation unit runs for every regular user, and these files belong to one.
      forUser = name: text: ''
        if [ "$(id -un)" = ${lib.escapeShellArg cfg.user} ]; then
          ${pkgs.writeShellScript name ''
            set -euo pipefail
            PATH=${lib.makeBinPath [ pkgs.coreutils ]}:$PATH
            ${text}
          ''}
        fi
      '';

      # Home Manager's last generation left links that shadow the files and units below.
      dropHomeManager = ''
        state=''${XDG_STATE_HOME:-$HOME/.local/state}
        if [ ! -e "$state/blizzard/home-manager-removed" ]; then
          links() {
            ${pkgs.findutils}/bin/find "$@" -type l -lname '/nix/store/*-home-manager-files/*' -delete
          }
          links "$HOME" -maxdepth 1
          for dir in .config .local/share .local/state .local/cache .cache .pi .claude .icons; do
            if [ -d "$HOME/$dir" ]; then
              links "$HOME/$dir" -xdev
            fi
          done
          rm -rf "$state/home-manager" "$state"/nix/profiles/home-manager*
          ${config.systemd.package}/bin/systemctl --user daemon-reload || true
          mkdir -p "$state/blizzard"
          touch "$state/blizzard/home-manager-removed"
        fi
      '';

      variables = pkgs.writeText "home-session-vars.sh" ''
        # Only source this once.
        if [ -n "$__HOME_SESS_VARS_SOURCED" ]; then return; fi
        export __HOME_SESS_VARS_SOURCED=1

        ${lib.concatStringsSep "\n" (
          lib.mapAttrsToList (name: value: ''export ${name}="${toString value}"'') cfg.sessionVariables
        )}
      '';
      # fish cannot read the sh file.
      fishVariables = pkgs.runCommandLocal "home-session-vars.fish" { } ''
        {
          echo "function setup_home_session_vars;"
          ${pkgs.buildPackages.babelfish}/bin/babelfish < ${variables}
          echo "end"
          echo "setup_home_session_vars"
        } > $out
      '';
    in
    {
      imports = with topLevel.config.flake.modules.generic; [
        home-env
        core
      ];

      options.homeEnv.user = lib.mkOption {
        type = lib.types.str;
        default = "goose";
        description = "The user who gets the packages, files and setup scripts.";
      };

      config = {
        homeEnv = {
          homeDirectory = config.users.users.${cfg.user}.home;
          packages = [
            indexed.comma-with-db
            indexed.nix-index-with-db
          ];
        };

        users.users.${cfg.user}.packages = cfg.packages;

        system.userActivationScripts = {
          homeFiles.text = forUser "home-files" ''
            ${dropHomeManager}
            ${sync}
          '';
        }
        // lib.mapAttrs (name: script: {
          text = forUser name script.text;
          deps = [ "homeFiles" ] ++ lib.filter (dep: cfg.setup ? ${dep}) script.after;
        }) cfg.setup;

        # Login shells read the variables here, and fish from conf.d, in scripts too.
        environment = {
          extraInit = lib.mkAfter ". ${variables}";
          etc."fish/conf.d/home-session-vars.fish".source = fishVariables;
        };
      };
    };
}
