_: {
  flake.modules.nixos.lockdown =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.blizzard.lockdown;
      alerts = config.blizzard.alerts;
      host = config.networking.hostName;
      tailscale = config.services.tailscale.enable;
      tailscaleSsh = lib.boolToString (config.blizzard.tailscaleSsh or false);

      lockdown = pkgs.writeShellApplication {
        name = "lockdown";
        runtimeInputs = [
          alerts.send
          pkgs.coreutils
          pkgs.jq
          pkgs.systemd
        ]
        ++ lib.optional tailscale config.services.tailscale.package;
        text = ''
          case ''${1:-status} in
            on)
              mkdir -p "$(dirname ${cfg.flag})"
              touch ${cfg.flag}
              # Spends tty1's one autologin so a bare getty cannot hand it out.
              touch /run/agetty.autologged

              systemctl stop sshd.service || true
              ${lib.optionalString tailscale "tailscale set --ssh=false || true"}

              # Sent first, since ending sessions may end the caller too.
              ALERT_ACTION=unlock alert-send "Locked down" \
                "Sessions ended, SSH off until unlock." 5 rotating_light

              # Ending the whole user also kills tmux and other processes that outlive a session.
              loginctl list-sessions --json=short \
                | jq -r '.[] | select(.class == "user") | "\(.uid) \(.session)"' \
                | while read -r uid session; do
                    if [ "$uid" = 0 ]; then
                      loginctl terminate-session "$session" < /dev/null || true
                    else
                      loginctl terminate-user "$uid" < /dev/null || true
                    fi
                  done
              ;;
            off)
              rm -f ${cfg.flag}
              ${lib.optionalString tailscale "tailscale set --ssh=${tailscaleSsh} || true"}
              ${lib.optionalString config.services.openssh.enable "systemctl start sshd.service"}
              ALERT_ACTION=lockdown alert-send "Lockdown lifted" "SSH is back on." 3 unlock
              ;;
            status)
              if [ -e ${cfg.flag} ]; then echo "locked down"; else echo "open"; fi
              ;;
            *)
              echo "usage: lockdown on|off|status" >&2
              exit 2
              ;;
          esac
        '';
      };

      listener = pkgs.writeShellApplication {
        name = "lockdown-listen";
        runtimeInputs = [
          lockdown
          pkgs.coreutils
          pkgs.curl
          pkgs.jq
        ];
        text = ''
          NTFY_TOPIC=""
          # shellcheck source=/dev/null
          . ${alerts.topicFile}

          since=/var/lib/lockdown-listen/since
          url="${alerts.endpoint}/$NTFY_TOPIC-lockdown/json"
          if [ -s "$since" ]; then url="$url?since=$(cat "$since")"; fi

          # Read from stdin so the topic stays out of the process list.
          curl -sSN --fail --connect-timeout 10 -K - <<< "url = \"$url\"" \
            | jq --unbuffered -r 'select(.event == "message") | [.id, .message] | @tsv' \
            | while IFS=$'\t' read -r id message; do
                printf '%s' "$id" > "$since"
                case $message in
                  "lockdown ${host}") lockdown on < /dev/null ;;
                  "unlock ${host}") lockdown off < /dev/null ;;
                  *) ;;
                esac
              done
        '';
      };
    in
    {
      options.blizzard.lockdown.flag = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/lockdown/active";
        readOnly = true;
        description = "Present while the host is locked down; it survives reboots.";
      };

      config = {
        environment.systemPackages = [ lockdown ];

        systemd.services = {
          lockdown-listen = {
            description = "Act on lockdown buttons in ntfy alerts";
            wantedBy = [ "multi-user.target" ];
            after = [
              "network-online.target"
              "agenix-install-secrets.service"
            ];
            wants = [ "network-online.target" ];
            serviceConfig = {
              ExecStart = lib.getExe listener;
              Restart = "always";
              RestartSec = 10;
              StateDirectory = "lockdown-listen";
            };
          };

          lockdown-boot = {
            description = "Keep a locked down host locked after boot";
            wantedBy = [ "multi-user.target" ];
            before = [
              "getty@tty1.service"
              "greetd.service"
            ];
            unitConfig.ConditionPathExists = cfg.flag;
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.coreutils}/bin/touch /run/agetty.autologged";
            };
          };

          sshd = lib.mkIf config.services.openssh.enable {
            unitConfig.ConditionPathExists = "!${cfg.flag}";
          };

          tailscaled-set = lib.mkIf tailscale {
            postStart = ''
              if [ -e ${cfg.flag} ]; then
                ${lib.getExe config.services.tailscale.package} set --ssh=false
              fi
            '';
          };
        };
      };
    };
}
