{
  flake.modules.nixos.cachix =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cache = "conorhk";

      # The daemon waits on this hook, so only queue.
      postBuildHook = pkgs.writeShellApplication {
        name = "cachix-post-build-hook";
        runtimeInputs = [ pkgs.systemd ];
        text = builtins.readFile ./post-build-hook.sh;
      };
    in
    {
      age.secrets.cachix.rekeyFile = ./secrets/cachix.age;
      environment.systemPackages = [
        pkgs.cachix
      ];

      # Push system closures from local builds.
      nix.settings.post-build-hook = lib.getExe postBuildHook;

      systemd.services."cachix-push@" = {
        description = "Push %I closure to Cachix";
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];
        path = [
          config.nix.package
          pkgs.cachix
        ];
        environment.CACHIX_CACHE = cache;
        serviceConfig = {
          Type = "oneshot";
          DynamicUser = true;
          LoadCredential = "cachix-token:${config.age.secrets.cachix.path}";
          Nice = 10;
          IOSchedulingClass = "idle";
        };
        script = builtins.readFile ./push.sh;
        scriptArgs = "%I";
      };
    };
}
