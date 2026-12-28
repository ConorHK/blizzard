{ inputs, ... }:
{
  flake.wrappers.vicinae =
    { pkgs, wlib, ... }:
    let
      hyprLaunch = pkgs.writeShellScriptBin "hypr-launch" (builtins.readFile ./hypr-launch.sh);
      themes = pkgs.linkFarm "vicinae-themes" {
        "vicinae/themes/blizzard.toml" = inputs.self.lib.themed pkgs ./blizzard.toml;
      };
    in
    {
      imports = [ wlib.modules.default ];
      package = pkgs.vicinae;
      # qt6ct hands Qt Quick its own font, which beats Vicinae's font setting.
      unsetVar = [ "QT_QPA_PLATFORMTHEME" ];
      # Vicinae finds themes under each XDG data dir.
      prefixVar = [
        [
          "XDG_DATA_DIRS"
          ":"
          "${themes}"
        ]
      ];
      # Overrides leave settings.json to Vicinae, which writes its own changes there.
      # Native font rendering, since distance fields cannot draw the creeper bitmap (15px is 11.25pt at 96 dpi).
      # The overlay layer draws above fullscreen windows, which hide Vicinae's default top layer.
      env.VICINAE_OVERRIDES = ./overrides.json;
      # The applications provider launches through hypr-launch.
      runtimePkgs = [ hyprLaunch ];
    };

  perSystem =
    { pkgs, ... }:
    {
      wrappers.packages.vicinae = !pkgs.stdenv.hostPlatform.isLinux;
    };
}
