{ inputs, lib, ... }:
let
  # Stylix is opt-in here: `autoEnable = false` means no target is themed
  # unless we list it below. This stops new/renamed upstream targets from
  # auto-activating and breaking eval (e.g. the kmscon target writing the
  # removed services.kmscon.{extraConfig,fonts}). Add a target when you want
  # theming for it. The lists below reproduce the targets that were active
  # under autoEnable, so theming is unchanged.
  enableTargets =
    names:
    lib.genAttrs names (_: {
      enable = true;
    });

  nixosTargets = enableTargets [
    "chromium"
    "console"
    "fish"
    "font-packages"
    "fontconfig"
    "glance"
    "gnome-text-editor"
    "grub"
    "gtk"
    "gtksourceview"
    "lightdm"
    "limine"
    "nixos-icons"
    "nixvim"
    "nvf"
    "plymouth"
    "qt"
    "regreet"
    "spicetify"
  ];

in
{
  flake.modules.nixos.desktop =
    { config, ... }:
    let
      inherit (config.lib.stylix) colors;
    in
    {
      imports = [ inputs.stylix.nixosModules.stylix ];
      stylix = {
        enable = true;
        autoEnable = false;
        # `autoEnable = false` also disables stylix's package overlays (e.g. the
        # themed nixos-icons logo), which are gated separately. Keep them on.
        overlays.enable = true;
        targets = nixosTargets;
      };

      # Stylix's fish target only feeds programs.fish, so the wrapped fish runs its script here.
      wrappers.fish.extraConfig = ''
        source ${colors { templateRepo = inputs.stylix.inputs.base16-fish; }}
        # The escape codes garble tmux and zellij.
        if test -z "$TMUX"; and test -z "$ZELLIJ"
            base16-${colors.slug}
        end
      '';
    };
}
