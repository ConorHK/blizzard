topLevel@{ inputs, ... }:
{
  # Rootless containers: the containers user runs them as user units podman generates from quadlet files.
  flake.modules.nixos.quadlet =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (lib) mkOption types;
      user = "containers";
      cfg = config.blizzard.quadlet;

      quadletUtils = import "${inputs.quadlet-nix}/utils.nix" {
        inherit pkgs lib;
        inherit (import (pkgs.path + "/nixos/lib/utils.nix") { inherit lib config pkgs; }) systemdUtils;
        podmanPackage = config.virtualisation.podman.package;
        inherit (cfg) autoEscape;
      };
      quadletOptions = import "${inputs.quadlet-nix}/options.nix" {
        supportRootless = false;
        inherit lib quadletUtils;
      };

      units = map (
        object:
        let
          wantedBy =
            if builtins.isString object._autoStart then
              object._autoStart
            else if object._autoStart then
              "default.target"
            else
              null;
          text =
            object._configText
            + lib.optionalString (wantedBy != null) ''

              [Install]
              WantedBy=${wantedBy}
            '';
        in
        {
          file = object.ref;
          service = "${object._serviceName}.service";
          source = pkgs.writeText object.ref text;
          hash = builtins.hashString "sha256" text;
        }
      ) (quadletOptions.getAllObjects cfg);

      link = topLevel.config.flake.lib.mkHomeSync pkgs {
        name = "quadlet";
        files = lib.listToAttrs (
          map (unit: lib.nameValuePair ".config/containers/systemd/${unit.file}" unit.source) units
        );
      };
      wanted = pkgs.writeText "quadlet-units" (
        lib.concatMapStrings (unit: "${unit.service} ${unit.hash}\n") units
      );

      # NixOS restarts the user units it defines, and podman generates these ones.
      switch = pkgs.writeShellScript "quadlet-switch" ''
        set -euo pipefail
        PATH=${
          lib.makeBinPath [
            pkgs.coreutils
            pkgs.findutils
            config.systemd.package
          ]
        }
        state=''${XDG_STATE_HOME:-$HOME/.local/state}/blizzard
        mkdir -p "$state"

        # Home Manager's last generation left units that would run beside these.
        if [ ! -e "$state/home-manager-removed" ]; then
          if [ -d "$HOME/.config" ]; then
            find "$HOME/.config" -xdev -type l -lname '/nix/store/*-home-manager-files/*' -delete
            rm -rf "$HOME/.config/quadlet-nix"
          fi
          touch "$state/home-manager-removed"
        fi

        declare -A before=() after=()
        while read -r unit hash; do after[$unit]=$hash; done < ${wanted}

        removed=() changed=()
        if [ -f "$state/quadlet-units" ]; then
          while read -r unit hash; do before[$unit]=$hash; done < "$state/quadlet-units"
          for unit in "''${!before[@]}"; do
            if [ -z "''${after[$unit]+set}" ]; then
              removed+=("$unit")
            elif [ "''${before[$unit]}" != "''${after[$unit]}" ]; then
              changed+=("$unit")
            fi
          done
        else
          # With no record of what runs, every running unit takes its definition anew.
          changed=("''${!after[@]}")
        fi

        if [ "''${#removed[@]}" -gt 0 ]; then
          systemctl --user stop "''${removed[@]}" || true
        fi
        ${link}
        systemctl --user daemon-reload
        # Only what runs is restarted, so a unit that is off by choice stays off. This waits:
        # a start queued behind it would cancel the stop of a container whose network restarts.
        status=0
        if [ "''${#changed[@]}" -gt 0 ]; then
          systemctl --user try-restart "''${changed[@]}" || status=$?
        fi
        cp ${wanted} "$state/quadlet-units.new"
        mv "$state/quadlet-units.new" "$state/quadlet-units"

        # A restarted network stops its containers, and new units start here too.
        systemctl --user start --no-block default.target
        exit "$status"
      '';

      job = types.submodule {
        options = {
          description = mkOption { type = types.str; };
          command = mkOption {
            type = types.str;
            description = "What the job runs.";
          };
          calendar = mkOption {
            type = types.str;
            description = "When it runs, as a systemd calendar expression.";
          };
        };
      };
      # User units are offered to every user, so each is tied to this one.
      own = unit: unit // { unitConfig.ConditionUser = user; };
    in
    {
      options.blizzard = {
        quadlet = quadletOptions.mkTopLevelOptions { };
        containerJobs = mkOption {
          type = types.attrsOf job;
          default = { };
          description = "Timed jobs the containers user runs.";
        };
      };

      config = {
        assertions = quadletOptions.mkAssertions [ ] cfg;
        warnings = quadletOptions.mkWarnings [ ] cfg;

        services.userborn.enable = false;
        users.users = {
          ${user} = {
            isNormalUser = true;
            group = user;
            home = "/home/${user}";
            createHome = true;
            autoSubUidGidRange = true;
            linger = true;
            packages = [ pkgs.podman-tui ];
          };
          driver.extraGroups = [ user ];
        };
        users.groups.${user} = { };

        environment.shellAliases = {
          podman-tui = "sudo -u containers XDG_RUNTIME_DIR=/run/user/$(id -u containers) /etc/profiles/per-user/containers/bin/podman-tui";
          asc = "sudo -u containers XDG_RUNTIME_DIR=/run/user/$(id -u containers)";
        };

        system.userActivationScripts.quadlet.text = ''
          if [ "$(id -un)" = ${user} ]; then
            ${switch}
          fi
        '';

        systemd.user = {
          sockets.podman = {
            description = "Podman API Socket";
            listenStreams = [ "%t/podman/podman.sock" ];
            wantedBy = [ "sockets.target" ];
          };

          services = lib.mapAttrs (
            _: job:
            own {
              inherit (job) description;
              # The jobs call podman from the user's PATH.
              enableDefaultPath = false;
              serviceConfig = {
                Type = "oneshot";
                ExecStart = job.command;
              };
            }
          ) config.blizzard.containerJobs;

          timers = lib.mapAttrs (
            _: job:
            own {
              inherit (job) description;
              timerConfig = {
                OnCalendar = job.calendar;
                Persistent = true;
              };
              wantedBy = [ "timers.target" ];
            }
          ) config.blizzard.containerJobs;
        };

        # Renovate bumps leave old images unreaped.
        blizzard.containerJobs.podman-image-prune = {
          description = "Prune unused podman images";
          command = "${pkgs.podman}/bin/podman image prune --all --force --filter until=168h";
          calendar = "daily";
        };
      };
    };
}
