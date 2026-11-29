# Service hardening

`blizzard.hardening.<unit>` runs a systemd service in one shared sandbox. The
module sits in `modules/nixos/core/hardening.nix`, so every host has it.

```nix
blizzard.hardening.my-service = {
  jit = true;      # Node, bun and other JIT runtimes need W+X memory
  confine = true;  # chroot holding only the unit's closure
  network = false; # UNIX sockets only
};
```

## What the sandbox sets

Each option is a `mkDefault`, so a unit can override one by setting it in its
own `serviceConfig`.

- No capabilities, no new privileges, no setuid files, no namespaces.
- `ProtectSystem=strict`, with `/home`, `/dev`, kernel tunables, kernel logs,
  the clock and the hostname all protected.
- `/proc` shows only the service's own processes (`ProcSubset=pid`,
  `ProtectProc=invisible`).
- A syscall allowlist of `@system-service` minus the privileged groups, with
  `EPERM` for blocked calls, and native architecture only.
- Sockets limited to `AF_UNIX`, plus `AF_INET` and `AF_INET6` unless
  `network = false`. `extraAddressFamilies` adds more.
- `MemoryDenyWriteExecute`, unless `jit = true`.

## Confinement

`confine = true` turns on the nixpkgs `confinement` module with `fullUnit`, so
the root holds the store paths named anywhere in the unit and nothing else.
The service cannot see other programs or `/etc`.

When `network` is on, the sandbox also binds `/etc/hosts`, `/etc/nsswitch.conf`,
`/etc/resolv.conf` and the nscd socket, and points `SSL_CERT_FILE` at `cacert`.

Paths a confined unit writes outside its `StateDirectory` must be listed in
`BindPaths`, not `ReadWritePaths`. Under a chroot, `ReadWritePaths` refers to
paths inside the root.

## Cloudflare tunnels

Every `services.cloudflared.tunnels` entry is hardened and confined. Its unit
also gets `AF_NETLINK`, for Go's interface listing. Its `RuntimeDirectoryMode`
is raised to `0500`, because the mode also applies to the chroot root.

## Checking a unit

```bash
systemd-analyze security <unit>.service
```

The `hardening` VM test runs the clumbo-dnd app, a no-network job and a
cloudflared tunnel in the sandbox, and fails if any scores above 1.5.
