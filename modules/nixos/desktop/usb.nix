{
  flake.modules.nixos.desktop =
    { pkgs, ... }:
    let
      settings = (pkgs.formats.yaml { }).generate "udiskie.yml" {
        program_options = {
          automount = true;
          notify = true;
          tray = false;
        };
      };
    in
    {
      services.udisks2.enable = true;

      systemd.user.services.udiskie = {
        description = "udiskie mount daemon";
        after = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        # Mount helpers and the notifier come from the session's PATH.
        enableDefaultPath = false;
        serviceConfig.ExecStart = "${pkgs.udiskie}/bin/udiskie --config ${settings}";
      };
    };
}
