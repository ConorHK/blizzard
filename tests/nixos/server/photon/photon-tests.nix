{ lib, config, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      leprechaun = config.flake.nixosConfigurations.leprechaun.config;
      photonRefresh = leprechaun.home-manager.users.containers.systemd.user.services.photon-refresh;
      photonTimer = leprechaun.home-manager.users.containers.systemd.user.timers.photon-refresh;
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      checks.photon =
        pkgs.runCommand "photon-check"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
            ];
          }
          ''
            ${lib.optionalString (!(photonRefresh ? Service)) ''
              echo "leprechaun missing photon-refresh user service" >&2; exit 1
            ''}
            ${lib.optionalString (photonTimer.Timer.OnCalendar != "*-01,07-01 08:00:00") ''
              echo "photon-refresh timer should run after the upgrade window" >&2; exit 1
            ''}

            tmp=$(mktemp -d)
            bin="$tmp/bin"
            mkdir -p "$bin"

            cat > "$bin/podman" <<'MOCK'
            #!${pkgs.bash}/bin/bash
            set -euo pipefail
            echo "podman $*" >> "$MOCK_LOG"
            case "$1" in
              unshare)
                shift
                exec "$@"
                ;;
              run)
                # Extract host path from -v <host>:/photon/data
                while [ "$#" -gt 0 ]; do
                  if [ "$1" = "-v" ]; then
                    host_dir="''${2%%:*}"
                    echo "new-index" > "$host_dir/index.marker"
                    break
                  fi
                  shift
                done
                if [ "''${MOCK_STAGING_EXIT:-0}" = "1" ]; then
                  echo "exited" > "$MOCK_STATE/container_status"
                else
                  echo "running" > "$MOCK_STATE/container_status"
                fi
                echo "staging-container-id"
                ;;
              inspect)
                cat "$MOCK_STATE/container_status" 2>/dev/null || echo "missing"
                ;;
              stop)
                echo "exited" > "$MOCK_STATE/container_status"
                ;;
              rm)
                rm -f "$MOCK_STATE/container_status"
                ;;
              logs)
                echo "mock staging logs"
                ;;
            esac
            MOCK

            cat > "$bin/systemctl" <<'MOCK'
            #!${pkgs.bash}/bin/bash
            set -euo pipefail
            echo "systemctl $*" >> "$MOCK_LOG"
            MOCK

            cat > "$bin/curl" <<'MOCK'
            #!${pkgs.bash}/bin/bash
            set -euo pipefail
            url="''${!#}"
            echo "curl $url" >> "$MOCK_LOG"
            if [ "$url" = "$PHOTON_STAGING_PROBE" ]; then
              [ "''${MOCK_STAGING_READY:-1}" = "1" ]
            else
              [ "''${MOCK_LIVE_READY:-1}" = "1" ]
            fi
            MOCK

            chmod +x "$bin/podman" "$bin/systemctl" "$bin/curl"

            run_refresh() {
              PATH="$bin:$PATH" \
                PHOTON_DATA="$1" \
                PHOTON_IMAGE="docker.io/rtuszik/photon-docker:2.5.0" \
                PHOTON_PROBE="http://127.0.0.1:2322/reverse" \
                PHOTON_STAGING_PORT="2323" \
                PHOTON_STAGING_PROBE="http://127.0.0.1:2323/reverse" \
                PHOTON_BUILD_TIMEOUT=2 \
                PHOTON_POLL_INTERVAL=0 \
                PHOTON_START_TIMEOUT=1 \
                PHOTON_START_POLL_INTERVAL=0 \
                bash ${../../../../modules/nixos/server/photon/refresh.sh}
            }

            # Case 1: Happy path builds in staging while live stays up, swaps, and cleans via podman unshare.
            case1="$tmp/case1"
            mkdir -p "$case1/photon" "$case1/state"
            echo "old-index" > "$case1/photon/index.marker"
            MOCK_LOG="$case1/log" MOCK_STATE="$case1/state" MOCK_STAGING_READY=1 MOCK_LIVE_READY=1 \
              run_refresh "$case1/photon"
            [ "$(cat "$case1/photon/index.marker")" = "new-index" ]
            [ ! -e "$case1/photon.rebuild" ]
            [ ! -e "$case1/photon.previous" ]
            grep -qx "podman stop -t 60 photon-refresh" "$case1/log"
            grep -qx "podman unshare rm -rf -- $case1/photon.previous" "$case1/log"
            # Staging container stops before live photon is touched.
            stop_staging=$(grep -n "^podman stop -t 60 photon-refresh$" "$case1/log" | head -n1 | cut -d: -f1)
            stop_live=$(grep -n "^systemctl --user stop photon.service$" "$case1/log" | head -n1 | cut -d: -f1)
            [ "$stop_staging" -lt "$stop_live" ]

            # Case 2: Early staging container exit fails fast without touching live photon.
            case2="$tmp/case2"
            mkdir -p "$case2/photon" "$case2/state"
            echo "old-index" > "$case2/photon/index.marker"
            if MOCK_LOG="$case2/log" MOCK_STATE="$case2/state" MOCK_STAGING_READY=0 MOCK_STAGING_EXIT=1 \
              run_refresh "$case2/photon" 2>"$case2/err"; then
              echo "expected failure when staging container exits early" >&2
              exit 1
            fi
            [ "$(cat "$case2/photon/index.marker")" = "old-index" ]
            [ ! -e "$case2/photon.rebuild" ]
            ! grep -q "systemctl" "$case2/log"
            grep -q "staging container stopped" "$case2/err"

            # Case 3: Failed live startup rolls back to the previous index via podman unshare.
            case3="$tmp/case3"
            mkdir -p "$case3/photon" "$case3/state"
            echo "old-index" > "$case3/photon/index.marker"
            if MOCK_LOG="$case3/log" MOCK_STATE="$case3/state" MOCK_STAGING_READY=1 MOCK_LIVE_READY=0 \
              run_refresh "$case3/photon" 2>"$case3/err"; then
              echo "expected failure when live probe fails" >&2
              exit 1
            fi
            [ "$(cat "$case3/photon/index.marker")" = "old-index" ]
            [ ! -e "$case3/photon.previous" ]
            grep -qx "podman unshare rm -rf -- $case3/photon" "$case3/log"
            grep -q "rolling back" "$case3/err"

            touch "$out"
          '';
    };
}
