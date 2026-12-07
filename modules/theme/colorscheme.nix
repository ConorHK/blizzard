{ lib, ... }:
let
  base16Scheme = {
    base00 = "#1c1c1c";
    base01 = "#262626";
    base02 = "#626262";
    base03 = "#878787";
    base04 = "#dfdfaf";
    base05 = "#dfdfaf";
    base06 = "#dfdfaf";
    base07 = "#dfdfaf";
    base08 = "#af5f5f";
    base09 = "#af875f";
    base0A = "#af875f";
    base0B = "#87875f";
    base0C = "#87afaf";
    base0D = "#878787";
    base0E = "#af8787";
    base0F = "#87afaf";
  };

  placeholders = map (name: "{{${name}-hex}}") (lib.attrNames base16Scheme);
  hexes = map (lib.removePrefix "#") (lib.attrValues base16Scheme);

  # Fills `{{base0X-hex}}` placeholders, which stand for the colour without its `#`.
  renderScheme = lib.replaceStrings placeholders hexes;

  # Copies a file or directory to the store with every placeholder filled.
  themed =
    pkgs: path:
    pkgs.runCommandLocal (baseNameOf path) { } ''
      cp -r ${path} $out
      chmod -R u+w $out
      find $out -type f -exec sed -i ${
        lib.concatMapStringsSep " " (pair: "-e 's/${pair.fst}/${pair.snd}/g'") (
          lib.zipLists placeholders hexes
        )
      } {} +
    '';
in
{
  flake.lib = { inherit base16Scheme renderScheme themed; };
}
