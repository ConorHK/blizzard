{
  flake.modules.nixos.zai =
    { config, ... }:
    {
      age.secrets.zai-api-key = {
        rekeyFile = ./zai-api-key.age;
        owner = config.homeEnv.user;
      };

      # The jail hides /run; bind read-only.
      programs.pi.jail.readOnly = [ config.age.secrets.zai-api-key.path ];

      # The general endpoint bills the pay-as-you-go balance.
      programs.pi.models.providers.zai = {
        baseUrl = "https://api.z.ai/api/paas/v4";
        api = "openai-completions";
        apiKey = "!cat ${config.age.secrets.zai-api-key.path}";
        # GLM rejects the "developer" role and "store" field.
        compat = {
          supportsDeveloperRole = false;
          supportsStore = false;
        };
        models = [
          { id = "glm-5.3"; }
          { id = "glm-5.3-flash"; }
          { id = "glm-5.2"; }
        ];
      };
    };
}
