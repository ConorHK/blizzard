{
  flake.modules.nixos.desktop =
    { lib, pkgs, ... }:
    {
      environment.systemPackages = lib.attrValues {
        inherit (pkgs)
          ffmpeg
          ffmpegthumbnailer
          exiftool
          gthumb
          imagemagick
          imv
          jpeginfo
          signal-desktop
          vlc
          wl-color-picker
          ;
      };
    };
}
