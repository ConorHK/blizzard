# AGENTS.md

Guidance for coding agents working in this repository.

## Overview

Blizzard is a NixOS and Home Manager flake for six hosts:

| Host | Role |
|------|------|
| abhartach | Workstation |
| bananach | Monitor VPS (gatus), tailnet only |
| dullahan | Laptop |
| leprechaun | Home server: containers, nginx, backups, CI runner |
| puca | Home Assistant |
| sluagh | Spare server, no role yet |

It uses flake-parts with import-tree. Every `.nix` file under `modules/` and `tests/` is imported automatically. There is no import list.

## Commands

```bash
nix fmt                     # nixfmt and yamlfmt via treefmt
nix flake check             # hooks, unit checks and NixOS VM tests
nix build .#nixosConfigurations.<host>.config.system.build.toplevel
nix develop                 # provides the scripts below
rebuild <host>              # nixos-rebuild switch, built and activated on the host
rebuild-home <home>         # home-manager switch for a standalone home
check-hosts                 # eval every host without building
```

On dullahan, skip `nix flake check`, which is too heavy. Build the touched host instead, then run targeted checks (`nix build .#checks.x86_64-linux.{pre-commit,tests-mirror,treefmt,lib}`).

Pre-commit hooks: treefmt, deadnix, statix, shellcheck, ruff, yamllint, ripsecrets, flake-checker.

## Layout

- `modules/flake/`: flake-level options and outputs (`nixosHosts`, `homeConfigurations`, `monitoringChecks`, unfree and insecure allowlists, dev shell, checks, ISO).
- `modules/hosts/<host>/`: `imports.nix` registers the host and picks modules; `configuration.nix`, `hardware.nix`, `facter.json`, `disko.nix`, optional `home.nix`.
- `modules/nixos/core/`: imported by every host through `flake.modules.nixos.core`.
- `modules/nixos/desktop/`, `modules/nixos/server/`: opt-in modules, selected per host.
- `modules/home/`: Home Manager modules; `core` is the baseline, `desktop` the GUI set.
- `modules/lib/`: helpers exposed as `flake.lib` (`mkUser`, `mkDisko`, ssh keys, syncthing devices).
- `modules/packages/`: per-system packages, consumed as `inputs.self.packages.<system>.<name>`.
- `modules/theme/`: the colour scheme, fonts, GTK, Qt, cursor and terminal palette. `flake.lib.themed` and `flake.lib.renderScheme` fill colour placeholders (`{{base0X-hex}}`) and font placeholders (`{{font-monospace}}`, `{{font-size-terminal}}` and the others in `docs/wrappers.md`) in config files.
- `modules/wrappers/<name>/`: programs wrapped with their config, which sits beside the `.nix` file in its native format. Built as `packages.<system>.<name>`; hosts install them through `flake.wrappers.<name>.install`.
- `tests/`: checks and VM tests, mirroring `modules/`. Shared fixtures sit in `test-support.nix` files (`flake.testSupport`).

`nixosHosts.<host>` has one option, `system`. `mkHost` in `modules/flake/nixos.nix` combines `core` with `flake.modules.nixos."nixosConfigurations/<host>"`.

## Design notes

`docs/` explains flows that span files: hosts, deploys, container smoke tests, secrets, monitoring, wrappers, pi extensions. Update the matching note when you change one.

## Secrets

agenix-rekey with a YubiKey master identity (`.secrets/age-yubikey-identity.pub`). Source secrets sit next to their module as `secrets/*.age`; rekeyed copies live in `.secrets/<host>` and `.secrets/homes/<home>`. `git add` a new `.age` before `agenix rekey`, or Nix cannot see it.

## Deploys

puca, leprechaun, bananach and sluagh auto-upgrade daily from the `deployed` branch, staggered an hour apart (`modules/nixos/core/update.nix`). CI fast-forwards `deployed` after every host builds on `main`. Desktops deploy by hand.

## Conventions

- Write Nix that passes statix. Run `nix build .#checks.x86_64-linux.pre-commit` before committing. Common miss: repeated keys (W20), so group `xdg.configFile.a` and `xdg.configFile.b` into one `xdg.configFile = { ... };`.
- `pipe-operators` is enabled; statix cannot parse it, so affected files sit in its ignore list in `modules/flake/checks.nix`.
- npm-sourced pi extensions are pinned in `modules/home/core/cli/ai/pi/npm/package.json`; Renovate bumps them and the lockfile. To add one, add it there, run `npm install --package-lock-only --ignore-scripts` in that directory (its `.npmrc` pins the public registry and skips peers), then build it with `flake.lib.mkPiExtension pkgs "<name>" { }`. The `pi-extensions-<home>` checks load every extension in headless pi.
- Claude Code's settings are JSON fragments. A module that needs a hook or a permission puts it in a `.json` file beside itself and adds the path to `programs.claude.settingsFragments`; `flake.lib.mergeJson` merges them at build time (objects merge, lists join), and nothing else writes `~/.claude/settings.json`. `docs/ai.md` has the rules.
- What every agent harness should have goes in `programs.ai` (`rules`, `env`, `mcpServerFragments`, `hookFragments`, `skills`), not in one harness's options; per-harness differences are `.jq` transforms in the ai module, not copies; a feature that fits a session event is one entry in a `programs.ai.hookFragments` file, not a pi extension plus a Claude Code hook; `programs.pi.*` and `programs.claude.*` hold only what one harness needs.
- Agent skills are harness agnostic. Add one to `programs.ai.skills` (`modules/home/core/cli/ai/skills.nix`), which installs it for every harness, not to one harness's skill folder.
- Program config goes in a wrapper (`modules/wrappers/`), not in a new Home Manager `programs.*` block. `docs/wrappers.md` has the steps for moving an existing one.
- Nix only wires config into place. Keep every config file and script in its own file, in its native format, beside the module that installs it (`source = ./hyprland-rules.yaml`, `text = builtins.readFile ./run.sh;`). Do not write it as an inline string or render it from a Nix attrset. The file must still work if copied by hand to a machine without Nix, so call programs by name and put them on the service's `path` or the script's `runtimeInputs`, and pass values as environment variables, not `${...}`. Theme placeholders filled by `flake.lib.themed` or `flake.lib.renderScheme` are the only substitution. A file that many modules add to is built from their native fragment files, merged at build time (`flake.lib.mergeJson` for JSON). A NixOS service gets its native config file through the module's file option where it has one.
- Container images carry a `# renovate: datasource=docker depName=...` comment on the line above `image =`, or Renovate never updates them.
- Every public nginx vhost needs a `flake.monitoringChecks` entry or a `blizzard.monitoring.exempt` entry; the build fails otherwise.
- Tests for `modules/<path>/<name>` live in `tests/<path>/<name>-tests.nix`, with their helper files beside them. The `tests-mirror` check fails on a test with no matching module, and on helper files with no test beside them. Checks generated per host from host configs (`hyprland-<host>`) stay in `modules/flake/`. Package source keeps its language-native tests (aqua-booking's pytest suite).
- Never ssh to a host without the owner's approval.
