{
  flake.modules.nixos.matrix-gateway =
    {
      config,
      inputs,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      package = inputs.self.packages.${system}.matrix-gateway;
      pi = inputs.pi.packages.${system}.default;
      stateDir = "/var/lib/matrix-gateway";
      homeserver = "http://127.0.0.1:8008";
      domain = config.services.matrix-synapse.settings.server_name;
      assistant = "@assistant:${domain}";
      bridgeBots = map (name: "@${name}:${domain}") [
        config.services.mautrix-whatsapp.settings.appservice.bot.username
        config.services.mautrix-discord.settings.appservice.bot.username
        config.services.mautrix-meta.instances.facebook.settings.appservice.bot.username
        config.services.mautrix-meta.instances.instagram.settings.appservice.bot.username
      ];

      models = (pkgs.formats.json { }).generate "models.json" {
        providers.local = {
          baseUrl = "http://127.0.0.1:${toString config.services.llama-cpp.settings.port}/v1";
          api = "openai-completions";
          apiKey = "none";
          compat = {
            supportsDeveloperRole = false;
            supportsStore = false;
          };
          models = [
            {
              id = config.services.llama-cpp.settings.alias;
              contextWindow = config.services.llama-cpp.settings.ctx-size;
              maxTokens = 2048;
            }
          ];
        };
      };

      mkAgent =
        name: prompt: extensions:
        pkgs.writeShellApplication {
          name = "matrix-gateway-${name}";
          runtimeInputs = [ pi ];
          runtimeEnv = {
            AGENT_DIR = "${stateDir}/pi-${name}";
            AGENT_MODELS = models;
            AGENT_MODEL = config.services.llama-cpp.settings.alias;
            AGENT_PROMPT = "${prompt}";
            AGENT_EXTENSIONS = lib.concatMapStringsSep " " (e: "${e}") extensions;
          };
          text = builtins.readFile ./agent.sh;
        };
      assistantAgent = mkAgent "assistant" ./assistant-prompt.md [
        ./chat-tools.ts
        ./rule-tools.ts
      ];
      workerAgent = mkAgent "worker" ./worker-prompt.md [ ./chat-tools.ts ];

      portalInvite = pkgs.writeShellApplication {
        name = "matrix-portal-invite";
        runtimeInputs = [
          pkgs.curl
          pkgs.jq
        ];
        text = builtins.readFile ./portal-invite.sh;
      };
    in
    {
      age.secrets = {
        matrix-gateway-env.rekeyFile = ./secrets/matrix-gateway-env.age;
        matrix-portal-invite-env.rekeyFile = ./secrets/matrix-portal-invite-env.age;
      };

      blizzard.hardening = {
        # pi runs on Node, whose JIT needs writable executable memory.
        matrix-gateway.jit = true;
        matrix-portal-invite = { };
      };

      systemd = {
        services.matrix-gateway = {
          description = "Matrix gateway for the local assistant";
          after = [
            "matrix-synapse.service"
            "llama-cpp.service"
            "network-online.target"
          ];
          wants = [
            "llama-cpp.service"
            "network-online.target"
          ];
          requires = [ "matrix-synapse.service" ];
          wantedBy = [ "multi-user.target" ];

          environment = {
            MATRIX_HOMESERVER = homeserver;
            MATRIX_USER = "assistant";
            MATRIX_ADMIN = "@conor:${domain}";
            MATRIX_DATABASE = "${stateDir}/crypto.db";
            MATRIX_GATEWAY_SOCKET = "/run/matrix-gateway/api.sock";
            MATRIX_AGENT_COMMAND = lib.getExe assistantAgent;
            MATRIX_WORKER_COMMAND = lib.getExe workerAgent;
            MATRIX_RULES_SOCKET = "/run/matrix-gateway/rules.sock";
            MATRIX_RULES_FILE = "${stateDir}/rules.json";
            MATRIX_LLM_URL = "http://127.0.0.1:${toString config.services.llama-cpp.settings.port}/v1";
            MATRIX_LLM_MODEL = config.services.llama-cpp.settings.alias;
            HOME = stateDir;
            PI_SKIP_VERSION_CHECK = "1";
            PI_TELEMETRY = "0";
          };

          serviceConfig = {
            DynamicUser = true;
            PrivateUsers = true;
            ExecStart = lib.getExe package;
            EnvironmentFile = config.age.secrets.matrix-gateway-env.path;
            Restart = "on-failure";
            RestartSec = 30;
            StateDirectory = "matrix-gateway";
            StateDirectoryMode = "0700";
            RuntimeDirectory = "matrix-gateway";
            RuntimeDirectoryMode = "0700";
          };
        };

        services.matrix-portal-invite = {
          description = "Invite the assistant to new bridge portals";
          after = [ "matrix-synapse.service" ];
          requires = [ "matrix-synapse.service" ];

          environment = {
            MATRIX_HOMESERVER = homeserver;
            ASSISTANT = assistant;
            BRIDGE_BOTS = builtins.toJSON bridgeBots;
          };

          serviceConfig = {
            DynamicUser = true;
            PrivateUsers = true;
            Type = "oneshot";
            ExecStart = lib.getExe portalInvite;
            EnvironmentFile = config.age.secrets.matrix-portal-invite-env.path;
          };
        };

        timers.matrix-portal-invite = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "5min";
            OnUnitActiveSec = "10min";
          };
        };
      };
    };
}
