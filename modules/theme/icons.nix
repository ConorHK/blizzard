{
  flake.modules.homeManager.desktop =
    { pkgs, ... }:
    {
      home.pointerCursor = {
        enable = true;
        name = "Quintom_Ink";
        package = pkgs.quintom-cursor-theme;
        size = 20;
        gtk.enable = true;
      };

      gtk.iconTheme = {
        name = "Tela";
        package = pkgs.tela-icon-theme;
      };
    };
}
