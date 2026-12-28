{ lib, ... }:
{
  flake.modules.homeManager.ai =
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
        home.file = lib.concatMapAttrs (
          name: source:
          let
            # Claude Code skips a skill folder that is a symlink, so link the files inside.
            skill = {
              inherit source;
              recursive = true;
            };
          in
          {
            # Not ~/.agents/skills: every Agent Skills tool reads that, so a skill could not be held back from one.
            ".pi/agent/skills/${name}" = skill;
            # Claude Code reads only its own folder, not the shared one.
            ".claude/skills/${name}" = skill;
          }
        ) cfg.skills;

        programs.pi.jail.readOnly = lib.mkIf (cfg.skills != { }) [
          "${config.home.homeDirectory}/.pi/agent/skills"
        ];
      };
    };
}
