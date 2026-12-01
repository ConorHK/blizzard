{
  flake.modules.nixos.keyring =
    { pkgs, ... }:
    {
      # gui
      programs.seahorse.enable = true;

      # GNOME keyring
      services.gnome.gnome-keyring.enable = true;
      # ssh.startAgent provides the agent.
      services.gnome.gcr-ssh-agent.enable = false;
      security.pam.services.login.enableGnomeKeyring = true;

      # allows auto-unlocking of the gnome keyring at login
      systemd.user.services.gnome-keyring = {
        description = "GNOME Keyring";
        partOf = [ "graphical-session-pre.target" ];
        wantedBy = [ "graphical-session-pre.target" ];
        enableDefaultPath = false;
        serviceConfig = {
          ExecStart = "${pkgs.gnome-keyring}/bin/gnome-keyring-daemon --start --foreground";
          Restart = "on-abort";
        };
      };
    };
}
