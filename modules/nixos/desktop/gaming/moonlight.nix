{
  flake.modules.nixos.moonlight =
    { pkgs, ... }:
    {
      environment.systemPackages = [
        pkgs.moonlight-qt
        (pkgs.writeShellApplication {
          name = "big-picture";
          runtimeInputs = [
            pkgs.coreutils
            pkgs.moonlight-qt
            pkgs.openssh
          ];
          text = ''
            reachable() {
              ssh -o ConnectTimeout=5 abhartach true 2>/dev/null
            }

            if ! reachable; then
              echo "Waking abhartach..."
              ssh sluagh wake-abhartach
              until reachable; do
                if (( SECONDS >= 180 )); then
                  echo "abhartach did not wake up." >&2
                  exit 1
                fi
                sleep 2
              done
            fi

            trap 'ssh abhartach stream-mode off' EXIT
            ssh abhartach stream-mode on
            moonlight stream abhartach "Steam Big Picture" --quit-after "$@"
          '';
        })
      ];
    };
}
