{ config, lib, ... }:
let
  inherit (config.flake.lib) fonts;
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

  # Points at 96 dpi, rounded to whole pixels.
  px = points: toString (builtins.floor ((points * 4.0 / 3.0) + 0.5));

  # `{{base0X-hex}}` stands for the colour without its `#`.
  values =
    lib.mapAttrs' (
      name: hex: lib.nameValuePair "{{${name}-hex}}" (lib.removePrefix "#" hex)
    ) base16Scheme
    // {
      "{{font-monospace}}" = fonts.monospace;
      "{{font-sans-serif}}" = fonts.sansSerif;
      "{{font-serif}}" = fonts.serif;
      "{{font-emoji}}" = fonts.emoji;
      "{{font-size-applications}}" = toString fonts.sizes.applications;
      "{{font-size-terminal}}" = toString fonts.sizes.terminal;
      "{{font-size-applications-px}}" = px fonts.sizes.applications;
      "{{font-size-terminal-px}}" = px fonts.sizes.terminal;
    };
  placeholders = lib.attrNames values;
  fills = lib.attrValues values;

  # Fills the colour and font placeholders.
  renderScheme = lib.replaceStrings placeholders fills;

  # Copies a file or directory to the store with every placeholder filled.
  themed =
    pkgs: path:
    pkgs.runCommandLocal (baseNameOf path) { } ''
      cp -r ${path} $out
      chmod -R u+w $out
      find $out -type f -exec sed -i ${
        lib.concatMapStringsSep " " (pair: "-e 's/${pair.fst}/${pair.snd}/g'") (
          lib.zipLists placeholders fills
        )
      } {} +
    '';
in
{
  flake.lib = { inherit base16Scheme renderScheme themed; };
}
