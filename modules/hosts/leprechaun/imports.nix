{ config, ... }:
{
  nixosHosts.leprechaun = { };

  flake = {
    monitoringChecks.leprechaun-host = {
      name = "leprechaun";
      url = "tcp://leprechaun:443";
      interval = "1m";
      conditions = [ "[CONNECTED] == true" ];
    };

    tailnetAddresses.leprechaun = "100.91.205.65";

    modules.nixos."nixosConfigurations/leprechaun".imports = with config.flake.modules.nixos; [
      actual-budget
      arr
      arr-backup
      aqua-booking
      aqua-booking-secret
      audiobookshelf
      backup
      backup-b2
      backup-offsite
      backup-phone
      backup-secrets
      bitbang
      calibre
      changedetection
      clip
      clip-server
      clumbo-dnd
      dawarich
      duckdns
      freshrss
      gatus-watch
      glance
      grafana
      grafana-secrets
      github-runner
      hister
      immich
      immich-public-proxy
      immich-stack
      jellyfin
      llama-server
      matrix
      matrix-gateway
      mealie
      nextdns
      navidrome
      ncps
      nginx
      nord-exit
      nvidia
      ollama
      paperless
      photon
      pi
      pinchflat
      podgetv-offline
      podgetv-picks
      podgetv-web
      podman
      podman-egress-watchdog
      prometheus
      qbittorrent
      quadlet
      readmeabook
      revolut-import
      satisfactory
      seerr
      server-users
      failed-units
      smartd
      syncthing-server
      systemd-boot
      tunarr
      voice
      wireguard-gateway
    ];
  };
}
