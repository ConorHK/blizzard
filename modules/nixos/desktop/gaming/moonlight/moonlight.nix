{
  flake.modules.nixos.moonlight =
    { lib, pkgs, ... }:
    let
      remotePlay = pkgs.writeShellApplication {
        name = "remote-play";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.libnotify
          pkgs.moonlight-qt
          pkgs.netcat
          pkgs.openssh
        ];
        text = builtins.readFile ./remote-play.sh;
      };

      remotePlayDesktop = pkgs.makeDesktopItem {
        name = "remote-play";
        desktopName = "RemotePlay";
        genericName = "Game Streaming";
        comment = "Wake abhartach and stream Steam Big Picture via Moonlight";
        exec = lib.getExe remotePlay;
        icon = "moonlight";
        categories = [
          "Game"
          "Network"
        ];
        keywords = [
          "remoteplay"
          "remote play"
          "steam"
          "big picture"
          "moonlight"
          "stream"
          "abhartach"
          "gaming"
        ];
      };
    in
    {
      environment.systemPackages = [
        pkgs.moonlight-qt
        remotePlay
        remotePlayDesktop
      ];
    };
}
