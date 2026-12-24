# Design notes

Each note covers one flow that spans many files. For layout and commands,
see [AGENTS.md](../AGENTS.md).

| Note | Covers |
|---|---|
| [hosts.md](hosts.md) | How import-tree, `mkHost` and host directories build a system |
| [deploy.md](deploy.md) | CI, the `deployed` branch, staggered auto-upgrades |
| [container-smoke.md](container-smoke.md) | Testing Renovate image bumps on cloned data |
| [claude-ci.md](claude-ci.md) | Claude reviewing, merging and fixing bot PRs |
| [hardening.md](hardening.md) | The shared systemd sandbox, confinement, tunnels |
| [secrets.md](secrets.md) | agenix-rekey, the YubiKey, adding secrets and hosts |
| [tailnet.md](tailnet.md) | The Tailscale policy in Nix, `acl-sync`, derived grants |
| [monitoring.md](monitoring.md) | `monitoringChecks`, the coverage rule, maintenance windows |
| [lockdown.md](lockdown.md) | Locking a host down from the ntfy login alert |
| [metrics.md](metrics.md) | Prometheus, exporters, resource alerts through ntfy |
| [wrappers.md](wrappers.md) | Programs wrapped with their config, installing them, leaving Home Manager |
| [ai.md](ai.md) | One setup for pi and Claude Code: `programs.ai`, `programs.claude`, how a feature reaches both |
| [pi-extensions.md](pi-extensions.md) | npm pinning, `mkPiExtension`, the load check |
| [herdr-agents.md](herdr-agents.md) | Herdr features shared by Claude Code and pi through `herdr-*` commands |
| [game-streaming.md](game-streaming.md) | Waking abhartach and streaming Steam from it with `big-picture` |
| [ogham.md](ogham.md) | The notes repo: sync, task curation, wins, search |
| [revolut-import.md](revolut-import.md) | Phone CSV exports into Actual over WireGuard |
