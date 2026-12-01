{ lib, ... }:
{
  homeModules.ai =
    { config, ... }:
    let
      cfg = config.programs.ai;
    in
    {
      options.programs.ai.skills = lib.mkOption {
        type = lib.types.attrsOf lib.types.path;
        default = { };
        description = "Skill folders installed for every agent harness.";
      };

      config = {
        # Claude Code skips a skill folder that is a symlink, so the files inside are linked.
        homeEnv.trees = lib.concatMapAttrs (name: source: {
          ".agents/skills/${name}" = source;
          # Claude Code reads only its own folder, not the shared one.
          ".claude/skills/${name}" = source;
        }) cfg.skills;

        programs.pi.jail.readOnly = lib.mkIf (cfg.skills != { }) [
          "${config.homeEnv.homeDirectory}/.agents/skills"
        ];
      };
    };
}
