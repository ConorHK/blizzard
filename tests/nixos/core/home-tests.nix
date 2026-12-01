{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      inherit (config.flake.lib) mkHomeSync;
      file = pkgs.writeText "file";
      skill = pkgs.runCommand "skill" { } ''
        mkdir -p $out/docs
        echo skill > $out/SKILL.md
        echo more > $out/docs/more.md
      '';
      first = mkHomeSync pkgs {
        name = "test";
        files = {
          ".config/app/settings" = file "one";
          ".config/taken" = file "wanted";
          "dropped/link" = file "dropped";
          "kept by hand" = file "linked";
        };
        trees.".claude/skills/demo" = skill;
      };
      second = mkHomeSync pkgs {
        name = "test";
        files.".config/app/settings" = file "two";
      };
    in
    {
      checks.home-sync = pkgs.runCommand "home-sync" { } ''
        export HOME=$TMPDIR/home
        mkdir -p $HOME/.config $HOME/.claude/skills
        echo mine > $HOME/.config/taken
        # An earlier backup, as Home Manager left them under the same name.
        echo older > $HOME/.config/taken.bak
        # Home Manager linked the whole folder, which the tree must replace.
        ln -s ${skill} $HOME/.claude/skills/demo

        ${first}
        [ "$(cat $HOME/.config/app/settings)" = one ]
        [ "$(cat $HOME/.config/taken)" = wanted ]
        [ "$(cat $HOME/.config/taken.bak)" = older ]
        [ "$(cat $HOME/.config/taken.bak.1)" = mine ]
        [ -L $HOME/dropped/link ]
        [ ! -L $HOME/.claude/skills/demo ]
        [ -L $HOME/.claude/skills/demo/SKILL.md ]
        [ "$(cat $HOME/.claude/skills/demo/docs/more.md)" = more ]

        # A file the user put in a link's place is theirs to keep.
        rm "$HOME/kept by hand"
        echo own > "$HOME/kept by hand"

        ${second}
        [ "$(cat $HOME/.config/app/settings)" = two ]
        [ ! -e $HOME/dropped/link ]
        [ ! -e $HOME/.claude/skills/demo/SKILL.md ]
        [ "$(cat "$HOME/kept by hand")" = own ]
        # Backups are no links, so they stay too.
        [ "$(cat $HOME/.config/taken.bak)" = older ]
        [ "$(cat $HOME/.config/taken.bak.1)" = mine ]

        ${second}
        [ "$(cat $HOME/.config/app/settings)" = two ]
        touch $out
      '';
    };
}
