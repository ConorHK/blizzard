# Game streaming

`big-picture` on dullahan streams Steam Big Picture from abhartach.

```
dullahan: big-picture
  -> sluagh: wake-abhartach      only when abhartach does not answer ssh
  -> abhartach: stream-mode on   wait for the desktop, screen on, unlock, start Sunshine
  -> moonlight stream            quits the app at the end, which restores the monitors
  -> abhartach: stream-mode off  lock the desktop
```

- sluagh sends the Wake-on-LAN packet because it does not cross Tailscale.
- `stream-mode on` unlocks the real desktop, so anyone at the desk can use it
  during the stream.
- Extra arguments go to Moonlight, such as `big-picture --bitrate 10000`.
- A new client pairs once through Sunshine's web page on port 47990.
- Away from home, the tailnet policy must let the client reach Sunshine's ports.
