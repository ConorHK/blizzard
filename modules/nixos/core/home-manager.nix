topLevel: {
  flake.modules.nixos.home-manager =
    {
      config,
      inputs,
      lib,
      ...
    }:
    let
      inherit (config.networking) hostName;
    in
    {
      imports = [
        inputs.home-manager.nixosModules.home-manager
      ];

      home-manager = {
        backupFileExtension = "bak";

        useGlobalPkgs = true;
        useUserPackages = true;

        users.goose.imports = [
          topLevel.config.flake.modules.homeManager.core
          (topLevel.config.flake.modules.homeManager."homeConfigurations/${hostName}" or { })
        ];

        extraSpecialArgs.inputs = inputs;
      };

      # No shell config in $HOME sources Home Manager's session variables, so logins read them here.
      environment.extraInit = lib.mkAfter ''
        if [ -e "/etc/profiles/per-user/$USER/etc/profile.d/hm-session-vars.sh" ]; then
          . "/etc/profiles/per-user/$USER/etc/profile.d/hm-session-vars.sh"
        fi
      '';
    };
}
