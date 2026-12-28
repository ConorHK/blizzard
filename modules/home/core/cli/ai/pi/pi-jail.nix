{
  flake.lib.mkPiJail =
    pkgs:
    {
      package,
      network ? true,
      hostLoopback ? false,
      newSession ? true,
      allow ? [ ],
      readOnly ? [ ],
      extraBwrapArgs ? [ ],
    }:
    let
      inherit (pkgs) lib;
      flag = on: if on then "1" else "";
    in
    pkgs.writeShellApplication {
      name = "pi-jail";
      runtimeInputs = [
        package
        pkgs.bubblewrap
        pkgs.coreutils
      ]
      ++ lib.optional network pkgs.passt;
      runtimeEnv = {
        PI_JAIL_NETWORK = flag network;
        PI_JAIL_HOST_LOOPBACK = flag hostLoopback;
        PI_JAIL_NEW_SESSION = flag newSession;
        PI_JAIL_ALLOW = lib.concatStringsSep "\n" allow;
        PI_JAIL_READ_ONLY = lib.concatStringsSep "\n" readOnly;
        PI_JAIL_BWRAP_ARGS = lib.concatStringsSep "\n" extraBwrapArgs;
      };
      text = builtins.readFile ./pi-jail.sh;
    };
}
