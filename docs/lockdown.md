# Lockdown

Every login alert carries a **Lock down** button. Tapping it locks that
host down. The lockdown alert that follows carries an **Unlock** button.

## Flow

```
login-alerts -> alert-send (ALERT_ACTION=lockdown) -> ntfy alert with button
button -> POST "lockdown <host>" to the <alert topic>-lockdown topic
lockdown-listen on each host streams that topic -> lockdown on
```

The control topic is the alert topic with `-lockdown` appended, so it
needs no secret of its own. Each host subscribes over an outbound
connection, so the phone does not need the tailnet.

## What lockdown does

[`lockdown.nix`](../modules/nixos/core/alerts/lockdown.nix):

- Writes `/var/lib/lockdown/active`, which survives reboots.
- Stops sshd. sshd has `ConditionPathExists=!` on the flag, so a deploy
  or a reboot cannot start it again.
- Turns Tailscale SSH off, and `tailscaled-set` keeps it off at boot.
- Ends every user with a login session, and every process they own.
- Turns off autologin: greetd's initial session exits to the password
  greeter, and tty1's one-time autologin is used up.

## Commands

Run as root on the host:

```bash
lockdown status
lockdown on
lockdown off
```

`lockdown off` restores sshd and the host's Tailscale SSH setting, then
sends an alert with a **Lock down** button.

## Other alerts

Any `alert-send` caller can add a button with `ALERT_ACTION=lockdown` or
`ALERT_ACTION=unlock`. The button always names the local host, even when
`ALERT_HOST` changes the title.
