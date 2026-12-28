# Pi extensions

Pi extensions come from two places.

- npm packages, pinned in one lockfile and built by Nix without running
  npm.
- Local extensions in the repo (`advisor/`, `ogham/`, `ttsr/`, and
  single `.ts` files), built as flake packages or used as plain paths.

## npm packages

```
npm/package.json + npm/package-lock.json
        | mkPiExtension pkgs "<name>" { }
        v
store path in npm layout -> programs.pi.packages.<name> -> ~/.pi/agent/packages/<name>
                         -> "packages/<name>" in a settings.json fragment
```

### The pin

[`modules/home/core/cli/ai/pi/npm/package.json`](../modules/home/core/cli/ai/pi/npm/package.json)
lists every npm extension. `package-lock.json` beside it holds the full
dependency tree, with tarball URLs and integrity hashes. Its
[`.npmrc`](../modules/home/core/cli/ai/pi/npm/.npmrc) pins the public
registry and sets `legacy-peer-deps`, because pi supplies its own peers at
runtime.

### The builder

`flake.lib.mkPiExtension` in
[`npm.nix`](../modules/home/core/cli/ai/pi/npm.nix) reads the lockfile at
eval time and:

1. Walks the dependency closure from `node_modules/<name>`, resolving each
   dependency the way npm does, from the nearest `node_modules` upward.
2. Drops `@earendil-works/*` packages, which pi provides, plus anything in
   `prune`.
3. Drops optional dependencies for other platforms (os, cpu, libc).
4. Fetches each tarball with `fetchurl` using the lockfile's integrity hash,
   then unpacks it into the npm layout under `$out`.

No npm runs at build time. The lockfile's integrity values serve as the
hashes, so there are no extra hashes to maintain.

It fails eval in two cases.

- When `package.json` and the lockfile disagree, with "pi-extensions lock
  is stale".
- When two packages land at one path. Re-nest one by hand.

Extra arguments pass through to `mkDerivation`. A `postInstall` can patch
upstream source.
[`pi-tool-display.nix`](../modules/home/core/cli/ai/pi/pi-tool-display.nix)
turns off the bash spinner. In regular TUI mode, pi reprints the whole
transcript when a line above the screen changes, and the spinner changed
one five times a second. `--replace-fail` fails the build when an update
moves the patched line.

### Add one

1. Add it to `npm/package.json` with a pinned version.
2. In `modules/home/core/cli/ai/pi/npm/`, run
   `npm install --package-lock-only --ignore-scripts`.
3. Create `pi-<name>/pi-<name>.nix` from a copy of
   [`pi-ask-user/`](../modules/home/core/cli/ai/pi/pi-ask-user/).
   Build with `mkPiExtension pkgs "<name>" { }`, add an enable option, set
   it as `programs.pi.packages.pi-<name>`, and add a `settings.json` beside it
   holding `{"packages": ["packages/pi-<name>"]}` to
   `programs.pi.settingsFragments`. pi reads a relative package path from
   `~/.pi/agent`.
4. Build `.#checks.x86_64-linux.pi-extensions-<home>`.

### Updates

Renovate bumps `package.json` and the lockfile in one grouped "pi
extensions" PR, with pinned versions ([`renovate.json`](../renovate.json)).
CI runs the load checks on the PR.

## Local extensions

These live as source in
[`modules/home/core/cli/ai/pi/`](../modules/home/core/cli/ai/pi/). Two
shapes exist.

- Directories become a flake package (`packages.pi-advisor`,
  `packages.pi-ttsr`), registered through `programs.pi.extensionDirs`. See
  [`pi-advisor.nix`](../modules/home/core/cli/ai/pi/pi-advisor.nix).
- Single files go straight in, as in
  `programs.pi.extensions.bash-highlight = ./bash-highlight.ts;`
  ([`pi-bash-highlight.nix`](../modules/home/core/cli/ai/pi/pi-bash-highlight.nix)).

`ai-hooks` runs the hooks pi shares with Claude Code, and `show-ui` is a
thin adapter over `herdr-show`; see [ai.md](ai.md) and
[herdr-agents.md](herdr-agents.md).

A local extension that needs an npm dependency can still use the builder.
[`pi-ttsr.nix`](../modules/home/core/cli/ai/pi/pi-ttsr/pi-ttsr.nix) builds
`picomatch` with `mkPiExtension`.

## The load check

[`tests/home/core/cli/ai/pi/pi-tests.nix`](../tests/home/core/cli/ai/pi/pi-tests.nix)
generates `pi-extensions-<home>` for each home. It rebuilds that home's pi
agent directory, then starts pi headless and offline with every configured
package. An extension that fails to load fails the check. That catches
upstream breakage in a Renovate PR before it reaches a desktop.

The check also fails when pi does not list a skill from
`programs.ai.skills`, because pi skips a malformed `SKILL.md` without an
error. Skills are not tied to one harness:
[`skills.nix`](../modules/home/core/cli/ai/skills.nix) installs each one to
`~/.pi/agent/skills`, which pi reads, and to `~/.claude/skills`.
