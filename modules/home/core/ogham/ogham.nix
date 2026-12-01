{
  homeModules.ogham =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.programs.ogham;
      vault = "${config.homeEnv.homeDirectory}/ogham";

      cli = pkgs.writeShellApplication {
        name = "ogham";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.findutils
          pkgs.flock
          config.wrappers.git.wrapper
          pkgs.gnugrep
          # Activation PATH has no ssh.
          pkgs.openssh
        ];
        text = builtins.readFile ./ogham.sh;
      };
    in
    {
      options.programs.ogham = {
        enable = lib.mkEnableOption "the ogham notes repo in ~/ogham";

        remote = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "ssh://git.example.com/notes";
          description = "Git hub the repo clones from and syncs with.";
        };

        package = lib.mkOption {
          type = lib.types.package;
          default = cli;
          readOnly = true;
          description = "The ogham CLI.";
        };

        vault = lib.mkOption {
          type = lib.types.str;
          default = vault;
          readOnly = true;
          description = "Where the notes repo lives.";
        };
      };

      config = lib.mkIf cfg.enable {
        homeEnv = {
          packages = [ cli ];
          setup.ogham = {
            after = [ "writeBoundary" ];
            text = "${lib.getExe cli} init ${vault} ${lib.escapeShellArg (toString cfg.remote)}";
          };
        };
      };
    };

  flake.modules.homeManager.ogham =
    { config, lib, ... }:
    let
      cfg = config.programs.ogham;
    in
    {
      systemd.user = lib.mkIf cfg.enable {
        services.ogham-sync = {
          Unit.Description = "Commit and sync the ogham repo";
          Service = {
            Type = "oneshot";
            ExecStart = "${lib.getExe cfg.package} sync ${cfg.vault}";
          };
        };
        timers.ogham-sync = {
          Unit.Description = "Sync the ogham repo every 5 minutes";
          Timer = {
            OnCalendar = "*:0/5";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
