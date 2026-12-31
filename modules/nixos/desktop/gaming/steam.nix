{ inputs, ... }:
let
  flake.modules.nixos.gaming.imports = [
    gamemode
    gamescope
    mangohud
    steam
    inputs.nix-gaming.nixosModules.platformOptimizations
  ];

  gamemode = {
    programs.gamemode = {
      enable = true;
      enableRenice = true;
    };
  };

  gamescope = {
    programs.gamescope = {
      enable = true;
      enableWsi = true;
      # Steam's bwrap sandbox sets NoNewPrivs, so the capSysNice wrapper fails with EPERM.
      capSysNice = false;
      args = [
        "--expose-wayland"
      ];
    };
  };

  mangohud =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        pkgs.mangohud
      ];
    };

  steam =
    { pkgs, ... }:
    {
      hardware.graphics.enable = true;
      hardware.graphics.enable32Bit = true;
      # Proton uses /dev/ntsync for Windows sync primitives when present.
      boot.kernelModules = [ "ntsync" ];
      programs.steam = {
        enable = true;
        remotePlay.openFirewall = true;
        localNetworkGameTransfers.openFirewall = true;
        gamescopeSession.enable = true;
        platformOptimizations.enable = true;
        extraCompatPackages = [ pkgs.proton-ge-bin ];
        package = pkgs.steam.override {
          extraProfile = builtins.readFile ./steam-profile.sh;
        };
      };
    };
in
{
  nixpkgs.allowedUnfreePackages = [
    "steam"
    "steam-original"
    "steam-unwrapped"
    "steam-run"
  ];
  inherit flake;
}
