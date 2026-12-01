# The user environment

A user module sets up one person's tools: packages, config files in the
home directory, scripts that run at each switch, and session variables.
NixOS hosts here carry that out themselves. Home Manager is not an input of
this flake; other flakes that build homes with it reuse the same modules.

```
modules/home/**            homeModules.<name> = { homeEnv.* ... }
        |
        +--> flake.modules.generic.<name>      NixOS hosts import these
        +--> flake.modules.homeManager.<name>  flakes that build homes
```

## What a module asks for

A module never names `home.*` or `environment.*`. It sets `homeEnv`,
declared in [`env.nix`](../modules/home/core/env.nix):

| Option | Meaning |
|---|---|
| `homeEnv.packages` | Packages on the user's PATH |
| `homeEnv.files` | Symlinks in the home directory, by path below it |
| `homeEnv.trees` | Directories whose files are linked one by one |
| `homeEnv.setup.<name>` | A script that runs after the files are linked |
| `homeEnv.sessionVariables` | Variables for login shells and fish |
| `homeEnv.homeDirectory` | The home directory, read only |

[`fastfetch.nix`](../modules/home/core/cli/fastfetch.nix) is the smallest
module, and [`pi.nix`](../modules/home/core/cli/ai/pi/pi.nix) uses every
option.

A setup script is plain bash that runs as the user, with `$HOME` set and
coreutils on PATH. `after` orders it behind another script. A file a program
rewrites, such as pi's `settings.json`, is installed by a setup script and
not linked.

## One definition, two classes

`homeModules.<name>` takes the module. [`env.nix`](../modules/home/core/env.nix)
publishes each definition twice, as `flake.modules.generic.<name>` and as
`flake.modules.homeManager.<name>`. It adds no import level on the way: the
module system orders merged lists by import depth, so a wrapper would move
this flake's list entries in front of another flake's.

What only one class can express is defined on that class beside it. zsh
init and launchd agents sit on `flake.modules.homeManager.<name>`, systemd
user units on `flake.modules.nixos.<name>`. [`sidebar.nix`](../modules/home/desktop/herdr/sidebar.nix)
does both for the herdr resume timer.

Import a generic module once per host. Twice declares its options twice.

## On a NixOS host

`flake.modules.nixos.home` in [`home.nix`](../modules/nixos/core/home.nix)
imports `generic.core` and carries out `homeEnv` for `homeEnv.user`
(`goose`):

- Packages go in the user's profile, so a wrapped program sits ahead of the
  system's plain copy on PATH.
- A user activation script links the files, then runs the setup scripts. It
  runs at login and at each switch.
- Login shells source the session variables from `environment.extraInit`,
  and every fish reads them from `/etc/fish/conf.d`.

`flake.lib.mkHomeSync` builds the linker. It records the links it made in
`~/.local/state/blizzard`, removes the ones that left the set, and moves a
file made by hand aside as `<name>.bak`.

The desktops import `home` through `desktop`. sluagh imports it directly.
A host picks further modules from `config.flake.modules.generic` in its
`imports.nix`.

Desktop-only setup is plain NixOS config under
[`modules/nixos/desktop/`](../modules/nixos/desktop/) and
[`modules/theme/`](../modules/theme/): the Hyprland session pieces, the
GTK, Qt and cursor theme, the XDG directories, Syncthing.

## In another flake

A flake that builds homes imports `inputs.blizzard.flakeModules.homeConfigurations`
and takes modules from `inputs.blizzard.modules.homeManager`. The builder
in [`standalone-homes.nix`](../modules/flake/standalone-homes.nix) uses that
flake's own `home-manager` input. `homeManager.core` brings a backend that
maps `homeEnv` onto `home.packages`, `home.file`, `home.activation` and
`home.sessionVariables`, with the same activation entry names.

## Testing a module

A generic module evaluates with nothing but the `homeEnv` options, so a
test needs no host. [`ogham-tests.nix`](../tests/home/core/ogham/ogham-tests.nix)
calls `lib.evalModules` on `generic.home-env` and the module.
[`home-tests.nix`](../tests/nixos/core/home-tests.nix) runs the linker
against a scratch home.
