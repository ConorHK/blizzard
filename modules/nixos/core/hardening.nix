{
  flake.modules.nixos.hardening =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib)
        mkDefault
        mkIf
        mkOption
        types
        ;

      sandbox = opts: {
        serviceConfig = lib.mapAttrs (_: mkDefault) {
          AmbientCapabilities = "";
          CapabilityBoundingSet = "";
          LockPersonality = true;
          MemoryDenyWriteExecute = !opts.jit;
          NoNewPrivileges = true;
          PrivateDevices = true;
          PrivateMounts = true;
          PrivateTmp = true;
          ProcSubset = "pid";
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectProc = "invisible";
          ProtectSystem = "strict";
          RemoveIPC = true;
          RestrictAddressFamilies = [
            "AF_UNIX"
          ]
          ++ lib.optionals opts.network [
            "AF_INET"
            "AF_INET6"
          ]
          ++ opts.extraAddressFamilies;
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          SystemCallArchitectures = "native";
          SystemCallErrorNumber = "EPERM";
          SystemCallFilter = [
            "@system-service"
            "~@clock @cpu-emulation @debug @module @mount @obsolete @privileged @raw-io @reboot @swap"
          ];
        };
      };

      # The chroot holds only store paths, so name lookups need the host's files.
      confine = opts: {
        confinement = {
          enable = true;
          fullUnit = true;
        };
        environment = mkIf opts.network {
          SSL_CERT_FILE = mkDefault "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        };
        serviceConfig.BindReadOnlyPaths = mkIf opts.network [
          "-/etc/hosts"
          "-/etc/nsswitch.conf"
          "-/etc/resolv.conf"
          "-/run/nscd"
        ];
      };
    in
    {
      options.blizzard.hardening = mkOption {
        default = { };
        description = "Services to run in the shared systemd sandbox.";
        type = types.attrsOf (
          types.submodule {
            options = {
              jit = lib.mkEnableOption "writable executable memory, for JIT runtimes";
              confine = lib.mkEnableOption "a root holding only the unit's closure";
              network = mkOption {
                type = types.bool;
                default = true;
                description = "Allow IP sockets and, when confined, name lookups.";
              };
              extraAddressFamilies = mkOption {
                type = types.listOf types.str;
                default = [ ];
                example = [ "AF_NETLINK" ];
                description = "Socket families allowed beyond UNIX and IP.";
              };
            };
          }
        );
      };

      config = {
        blizzard.hardening = mkIf config.services.cloudflared.enable (
          lib.mapAttrs' (
            name: _:
            lib.nameValuePair "cloudflared-tunnel-${name}" {
              confine = true;
              # Go lists interfaces over netlink.
              extraAddressFamilies = [ "AF_NETLINK" ];
            }
          ) config.services.cloudflared.tunnels
        );

        systemd.services = lib.mkMerge [
          (lib.mapAttrs (
            _: opts:
            lib.mkMerge [
              (sandbox opts)
              (mkIf opts.confine (confine opts))
            ]
          ) config.blizzard.hardening)

          # The mode also covers the chroot, whose root the service must traverse.
          (mkIf config.services.cloudflared.enable (
            lib.mapAttrs' (
              name: _:
              lib.nameValuePair "cloudflared-tunnel-${name}" {
                serviceConfig.RuntimeDirectoryMode = lib.mkForce "0500";
              }
            ) config.services.cloudflared.tunnels
          ))
        ];
      };
    };
}
