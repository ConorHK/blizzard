_: {
  flake.modules.nixos.arr-backup =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config.blizzard.storage) data;
      dumpDir = "${data}/arr-dumps";

      dump = pkgs.writeShellApplication {
        name = "arr-db-dump";
        runtimeInputs = [
          pkgs.sqlite
          pkgs.coreutils
        ];
        runtimeEnv = {
          ARR_DATA = data;
          ARR_DUMP_DIR = dumpDir;
        };
        text = builtins.readFile ./db-dump.sh;
      };
    in
    {
      systemd.tmpfiles.rules = [ "d ${dumpDir} 0750 containers containers -" ];

      home-manager.users.containers.systemd.user = {
        services.arr-db-dump = {
          Unit.Description = "Dump arr app databases";
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe dump;
          };
        };
        timers.arr-db-dump = {
          Unit.Description = "Daily arr database dump";
          # Ahead of the 03:00 restic run.
          Timer = {
            OnCalendar = "02:45";
            Persistent = true;
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };

      blizzard.backup.jobs.service-data = {
        dumpPaths = [ dumpDir ];
        paths = [
          "${data}/qbittorrent/config"
          "${data}/qbittorrent/data/BT_backup"
        ];
      };
    };
}
