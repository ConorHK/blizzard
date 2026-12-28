{
  flake.modules.homeManager.zai =
    { config, ... }:
    {
      age.secrets.zai-api-key.rekeyFile = ./zai-api-key.age;

      programs.pi = {
        # The jail hides home; bind read-only.
        jail.readOnly = [ config.age.secrets.zai-api-key.path ];
        env.ZAI_API_KEY_FILE = config.age.secrets.zai-api-key.path;
        # The general endpoint bills the pay-as-you-go balance; GLM rejects the "developer" role and "store" field.
        modelsFragments = [ ./models.json ];
      };
    };
}
