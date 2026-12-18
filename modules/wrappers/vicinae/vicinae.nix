{ inputs, ... }:
{
  flake.wrappers.vicinae =
    { pkgs, wlib, ... }:
    let
      hyprLaunch = pkgs.writeShellScriptBin "hypr-launch" ''
        # Relaunch via Hyprland so the exec dispatcher mints a fresh initial-workspace token.
        if [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && [ -z "$_HYPR_LAUNCH_DISPATCHED" ]; then
          cmd=$(printf '%q ' "$0" "$@")
          exec hyprctl dispatch "hl.dsp.exec_cmd([==[_HYPR_LAUNCH_DISPATCHED=1 exec $cmd]==])"
        fi

        exec uwsm app -- "$@"
      '';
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
      env.VICINAE_OVERRIDES = pkgs.writeText "vicinae-overrides.json" (

        builtins.toJSON {
          providers = {
            applications.preferences.launchPrefix = "${hyprLaunch}/bin/hypr-launch";
            "@samlinville/tailscale".preferences.tailscalePath = "/run/current-system/sw/bin/tailscale";
            "@gebeto/translate".preferences.lang2 = "es";
          };
          pop_to_root_on_close = true;
          close_on_focus_loss = true;
          escape_key_behavior = "navigate_back";
          theme.dark.name = "blizzard";
          font = {
            # Distance-field rendering cannot draw bitmap fonts.
            rendering = "native";
            # Creeper is a 15px bitmap: 11.25pt at 96 dpi.
            normal = {
              family = "creeper";
              size = 11.25;
            };
          };
          launcher_window = {
            opacity = 1;
            rounding = 0;
            layer_shell = {
              keyboard_interactivity = "exclusive";
              # Vicinae defaults to the 'top' layer, which Hyprland renders
              # *below* fullscreen windows - so fullscreen games hide the
              # launcher. 'overlay' renders above fullscreen.
              layer = "overlay";
            };
          };
        }
      );
    };

  perSystem =
    { pkgs, ... }:
    {
      wrappers.packages.vicinae = !pkgs.stdenv.hostPlatform.isLinux;
    };
}
