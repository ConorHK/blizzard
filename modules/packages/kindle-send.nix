{
  perSystem =
    { pkgs, ... }:
    {
      packages.kindle-send = pkgs.writeShellApplication {
        name = "kindle-send";
        runtimeInputs = with pkgs; [
          calibre
          coreutils
        ];
        text = builtins.readFile ./kindle-send/kindle-send.sh;
        meta.description = "Convert ebooks to AZW3 and copy them to a Kindle";
      };
    };
}
