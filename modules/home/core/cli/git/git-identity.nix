{
  flake.modules.nixos.git-identity =
    { config, ... }:
    let
      inherit (config.age) secrets;
      owner = config.homeEnv.user;
    in
    {
      age.secrets = {
        git-name = {
          rekeyFile = ./git-name.age;
          inherit owner;
        };
        git-email = {
          rekeyFile = ./git-email.age;
          inherit owner;
        };
      };

      homeEnv.sessionVariables = {
        GIT_AUTHOR_NAME = "$(cat ${secrets.git-name.path})";
        GIT_AUTHOR_EMAIL = "$(cat ${secrets.git-email.path})";
        GIT_COMMITTER_NAME = "$(cat ${secrets.git-name.path})";
        GIT_COMMITTER_EMAIL = "$(cat ${secrets.git-email.path})";
      };
    };
}
