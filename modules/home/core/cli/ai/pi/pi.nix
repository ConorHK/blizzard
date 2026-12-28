topLevel: {
  flake.modules.homeManager.pi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.pi;
      inherit (topLevel.config.flake.lib) mergeJson;
      agentDir = "${config.home.homeDirectory}/.pi/agent";
      piPackage =
        if cfg.env == { } then
          cfg.package
        else
          pkgs.symlinkJoin {
            name = "${cfg.package.name}-env";
            paths = [ cfg.package ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/pi ${
                lib.concatStringsSep " " (
                  lib.mapAttrsToList (name: value: "--set ${name} ${lib.escapeShellArg value}") cfg.env
                )
              }
            '';
          };
      jailScript = topLevel.config.flake.lib.mkPiJail pkgs {
        package = piPackage;
        inherit (cfg.jail)
          network
          hostLoopback
          newSession
          allow
          readOnly
          extraBwrapArgs
          ;
      };
      modelsFile = mergeJson pkgs "pi-models.json" { fragments = cfg.modelsFragments; };
      # attrValues sorts by name, so order is stable.
      rulesFile = pkgs.concatText "pi-agents.md" (lib.attrValues cfg.rules);
      fragments =
        description:
        lib.mkOption {
          type = lib.types.listOf lib.types.path;
          default = [ ];
          description = "JSON files merged in order into ${description}: objects merge, lists join, a later scalar wins and a null removes a key.";
        };
    in
    {
      options.programs.pi = {
        package = lib.mkOption {
          type = lib.types.package;
          default = topLevel.inputs.pi.packages.${pkgs.stdenv.hostPlatform.system}.default;
          description = "pi coding agent package.";
        };
        env = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          description = "Environment variables pi runs with, set by a wrapper around it.";
        };
        settingsFragments = fragments "~/.pi/agent/settings.json, where a relative package path starts from ~/.pi/agent";
        modelsFragments = fragments "~/.pi/agent/models.json (custom providers)";
        writableFiles = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Files copied, not linked, to ~/.pi/agent/<name> at each switch, for files pi or an extension rewrites.";
        };
        packages = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "pi packages linked to ~/.pi/agent/packages/<name>, for a settings fragment to load as packages/<name>.";
        };
        extensions = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Extra extensions installed to ~/.pi/agent/extensions/<name>.ts.";
        };
        extensionDirs = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Extra multi-file extensions installed to ~/.pi/agent/extensions/<name>/.";
        };
        rules = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Instruction files concatenated into ~/.pi/agent/AGENTS.md. The shared ones come from programs.ai.rules; set this for a file only pi should read.";
        };
        themes = lib.mkOption {
          type = lib.types.attrsOf lib.types.path;
          default = { };
          description = "Theme files installed to ~/.pi/agent/themes/<name>.json.";
        };
        jail = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Install pi-jail, a bubblewrap wrapper around pi.";
          };
          allow = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra paths bound writable inside the jail.";
          };
          readOnly = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra paths bound read-only inside the jail.";
          };
          network = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether the jail keeps network access.";
          };
          hostLoopback = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Let the jail reach services on host loopback.";
          };
          newSession = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Detach the terminal, blocking TIOCSTI keystroke injection.";
          };
          extraBwrapArgs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra raw bwrap arguments.";
          };
        };
      };

      config = {
        programs.pi = {
          settingsFragments = lib.mkBefore [ ./settings.json ];
          writableFiles."settings.json" = mergeJson pkgs "pi-settings.json" {
            fragments = cfg.settingsFragments;
          };
          themes.blizzard = topLevel.config.flake.lib.themed pkgs ./themes/blizzard.json;
          # A session cannot swap the packages the next one loads.
          jail.readOnly = lib.mkIf (cfg.packages != { }) [ "${agentDir}/packages" ];
        };
        home = {
          packages = [
            piPackage
            pkgs.nixd
          ]
          ++ lib.optional cfg.jail.enable jailScript;
          file =
            lib.mapAttrs' (
              name: src: lib.nameValuePair ".pi/agent/extensions/${name}.ts" { source = src; }
            ) cfg.extensions
            // lib.mapAttrs' (
              name: src: lib.nameValuePair ".pi/agent/extensions/${name}" { source = src; }
            ) cfg.extensionDirs
            // lib.mapAttrs' (
              name: src: lib.nameValuePair ".pi/agent/packages/${name}" { source = src; }
            ) cfg.packages
            // lib.mapAttrs' (
              name: src: lib.nameValuePair ".pi/agent/themes/${name}.json" { source = src; }
            ) cfg.themes
            // lib.optionalAttrs (cfg.modelsFragments != [ ]) {
              ".pi/agent/models.json".source = modelsFile;
            };
          activation.piSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] (
            lib.concatLines (
              lib.mapAttrsToList (name: src: "run install -Dm644 ${src} ${agentDir}/${name}") cfg.writableFiles
              ++ [
                (
                  if cfg.rules != { } then
                    "run install -Dm644 ${rulesFile} ${agentDir}/AGENTS.md"
                  else
                    # No stale AGENTS.md when rules empty.
                    "run rm -f ${agentDir}/AGENTS.md"
                )
              ]
            )
          );
        };
      };
    };
  flake.modules.nixos.pi =
    { config, ... }:
    {
      # pi is a prebuilt binary; it needs the nix-ld loader.
      programs.nix-ld.enable = true;

      # pi-jail's daemon socket: same store, no trust.
      systemd.sockets.pi-nix-daemon = {
        description = "Untrusted Nix daemon socket for pi-jail";
        wantedBy = [ "sockets.target" ];
        socketConfig = {
          ListenStream = "/run/pi-nix-daemon/socket";
          SocketMode = "0666";
        };
      };

      systemd.services.pi-nix-daemon = {
        description = "Proxy pi-jail to the Nix daemon as an untrusted user";
        requires = [ "pi-nix-daemon.socket" ];
        after = [ "pi-nix-daemon.socket" ];
        serviceConfig = {
          ExecStart = "${config.systemd.package}/lib/systemd/systemd-socket-proxyd /nix/var/nix/daemon-socket/socket";
          DynamicUser = true;
          PrivateNetwork = true;
          RestrictAddressFamilies = [ "AF_UNIX" ];
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          NoNewPrivileges = true;
        };
      };
    };
}
