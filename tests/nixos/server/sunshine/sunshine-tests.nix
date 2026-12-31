{ lib, config, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      sunshineHosts = lib.filterAttrs (
        _: nixos:
        nixos.config.nixpkgs.hostPlatform.system == system
        && (nixos.config.services.sunshine.enable or false)
      ) config.flake.nixosConfigurations;
    in
    {
      checks = lib.mapAttrs' (
        host: nixos:
        let
          cfg = nixos.config.blizzard.sunshine;
          sunshineCfg = nixos.config.services.sunshine;
          hyprland = "${nixos.config.programs.hyprland.package}/bin/Hyprland";
          globalPrep = pkgs.writeText "sunshine-global-prep.json" sunshineCfg.settings.global_prep_cmd;
          appsJson = (pkgs.formats.json { }).generate "sunshine-apps.json" sunshineCfg.applications;
        in
        lib.nameValuePair "sunshine-${host}" (
          pkgs.runCommand "sunshine-${host}"
            {
              nativeBuildInputs = [
                pkgs.jq
                pkgs.v4l-utils
              ];
            }
            ''
              ${lib.optionalString (cfg.virtualOutput != null) ''
                edid=${cfg.edidPackage}/lib/firmware/edid/sunshine.bin
                edid_out=$(edid-decode --check "$edid")
                printf '%s\n' "$edid_out" | grep -q '3840x2160.*60\.000000 Hz'
                printf '%s\n' "$edid_out" | grep -q '3840x2160.*120\.000000 Hz'
                printf '%s\n' "$edid_out" | grep -q 'SMPTE ST2084'
              ''}

              jq -e 'length == 1 and (.[0].do | contains("stream-mode start")) and (.[0].undo | contains("stream-mode stop --remote"))' \
                ${globalPrep} >/dev/null

              jq -e 'any(.apps[]; .name == "Steam Big Picture" and (.cmd | contains("sunshine-big-picture")) and ."auto-detach" == false and ."wait-all" == false and ((.detached // []) | length == 0))' \
                ${appsJson} >/dev/null

              ${lib.optionalString (nixos.config.programs.gamescope.enable or false) ''
                grep -q "${nixos.config.programs.gamescope.package}/bin" ${cfg.bigPicturePackage}/bin/sunshine-big-picture
              ''}

              # Verify every Hyprland Lua config/dispatch expression emitted by stream-mode and sunshine-big-picture.
              lua_cfg=$(mktemp --suffix=.lua)
              cat > "$lua_cfg" <<'LUA'
              hl.monitor({ output = "HDMI-A-2", disabled = false, mode = "preferred", position = "auto", scale = "1" })
              hl.monitor({ output = "HDMI-A-2", disabled = false, mode = "3840x2160@60", position = "auto", scale = "1", bitdepth = 10, cm = "hdr" })
              hl.monitor({ output = "DP-1", disabled = true })
              hl.workspace_rule({ workspace = "name:stream", monitor = "HDMI-A-2", default = true })
              hl.config({ misc = { vrr = 0 }, input = { follow_mouse = 1 }, cursor = { inactive_timeout = 3 }, general = { gaps_in = 0, gaps_out = 0, border_size = 0 }, animations = { enabled = false } })
              hl.window_rule({ match = { class = "^([Gg]cr-prompter|org\\.gnome\\.Gcr\\.Prompter)$" }, workspace = "1 silent", no_initial_focus = true })
              hl.window_rule({ match = { class = "^(gamescope)$" }, workspace = "name:stream", fullscreen = true })
              hl.window_rule({ match = { class = "^(steam)$", initial_title = "^(Steam Big Picture Mode)$" }, workspace = "name:stream", fullscreen = true })
              hl.window_rule({ match = { workspace = "name:stream", class = "negative:^(gamescope)$", initial_title = "negative:^(Steam Big Picture Mode)$" }, float = true, center = true })
              assert(type(hl.dsp.dpms) == "function")
              assert(type(hl.dsp.focus) == "function")
              assert(type(hl.dsp.exec_cmd) == "function")
              assert(type(hl.dsp.window.move) == "function")
              assert(type(hl.dsp.window.pin) == "function")
              assert(load([[return hl.dispatch(hl.dsp.dpms({ action = "enable" }))]]))
              assert(load([[return hl.dispatch(hl.dsp.dpms({ action = "disable" }))]]))
              assert(load([[return hl.dispatch(hl.dsp.focus({ workspace = "name:stream" }))]]))
              assert(load([[return hl.dispatch(hl.dsp.focus({ workspace = 1 }))]]))
              assert(load([[return hl.dispatch(hl.dsp.exec_cmd("loginctl lock-session"))]]))
              assert(load([[return hl.dispatch(hl.dsp.window.move({ workspace = "name:stream", window = "0x1234" }))]]))
              assert(load([[return hl.dispatch(hl.dsp.window.move({ workspace = "1", window = "0x1234", silent = true }))]]))
              assert(load([[return hl.dispatch(hl.dsp.window.pin({ window = "0x1234" }))]]))
              LUA
              XDG_RUNTIME_DIR=$(mktemp -d) HOME=$(mktemp -d) ${hyprland} --verify-config -c "$lua_cfg"

              touch $out
            ''
        )
      ) sunshineHosts;
    };
}
