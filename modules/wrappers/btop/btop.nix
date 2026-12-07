{ inputs, ... }:
{
  flake.wrappers.btop =
    {
      lib,
      pkgs,
      wlib,
      ...
    }:
    {
      imports = [ wlib.modules.default ];
      package = lib.mkDefault pkgs.btop;
      flags = {
        "--config" = ./btop.conf;
        "--themes-dir" = inputs.self.lib.themed pkgs ./themes;
      };
    };
}
