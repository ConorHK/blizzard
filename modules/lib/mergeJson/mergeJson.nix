_: {
  # Merges JSON fragment files into one with merge.jq, then runs an optional jq filter file on the result.
  flake.lib.mergeJson =
    pkgs: name:
    {
      fragments,
      filter ? null,
    }:
    pkgs.runCommandLocal name { nativeBuildInputs = [ pkgs.jq ]; } ''
      jq -n -f ${./merge.jq} ${pkgs.lib.escapeShellArgs fragments} </dev/null ${
        pkgs.lib.optionalString (filter != null) "| jq -f ${filter}"
      } >$out
    '';
}
