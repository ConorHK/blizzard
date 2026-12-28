{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      inherit (config.flake.lib) mergeJson;
      merged = mergeJson pkgs "merged.json" {
        fragments = [
          ./base.json
          ./extra.json
        ];
      };
      filtered = mergeJson pkgs "keys.json" {
        fragments = [ ./base.json ];
        filter = ./keys.jq;
      };
      empty = mergeJson pkgs "empty.json" { fragments = [ ]; };
    in
    {
      checks.merge-json = pkgs.runCommand "merge-json-test" { nativeBuildInputs = [ pkgs.jq ]; } ''
        # Objects merge, lists join, a later scalar wins and a null removes the key.
        jq -e '. == {"model": "sonnet", "env": {"A": "1", "B": "2"}, "allow": ["Read", "Bash(x:*)"]}' ${merged}
        jq -e '. == ["allow", "effort", "env", "model"]' ${filtered}
        jq -e '. == {}' ${empty}
        touch $out
      '';
    };
}
