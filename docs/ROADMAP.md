# PatchNode — roadmap

Last updated: 2026-12-28.

This public roadmap tracks product-level work only. Device and server names,
addresses, credentials, and environment-specific test notes do not belong here.

## Available

PatchNode provides a native dashboard for iPhone and iPad, and runs on Apple
silicon Macs as a Designed for iPad app. It supports Proxmox VE and Backup
Server, Docker through Portainer or a socket proxy, Tailscale, Grafana,
Prometheus, Alertmanager, Uptime Kuma, CrowdSec, Nginx Proxy Manager, AdGuard
Home, Home Assistant, and Glances.

Other available features include widgets, shortcuts, local notifications,
optional iCloud configuration sync, export and import, SSH and Proxmox
consoles, Docker Compose management, and demo mode.

## In preparation: 1.3

- [x] New app icon.
- [x] E-mail support (patchbay-s@proton.me) in the app, the website and the
      privacy policy.
- [ ] On-device checks (see [TESTS.md](TESTS.md)), then App Store submission.

## In preparation: 1.4

- [x] Media screen: downloads from Radarr, Sonarr, Lidarr and qBittorrent, with
      pause, resume, delete and "look for another release".
- [x] One search for films, series (Seerr) and music (Aurral), with requests.
- [x] "What's stuck": silent indexers, blocked imports, disks almost full.
- [x] Upcoming releases, on a screen and in a widget.
- [x] Quick actions: restart an LXC, a VM or a container, scan a Plex library
      (also a shortcut).
- [ ] On-device checks against real services (see [TESTS.md](TESTS.md)).
- [ ] Website, App Store description and screenshots, once checked on a device.
- [x] End-of-phase reviews (security, concurrency, performance): no critical
      or high finding; the medium ones fixed, except the network savings below.
- [ ] Media, network savings: read only unfinished torrents, keep the calendar,
      disks, health and indexers for 10 minutes, refresh only the service acted on.
- [ ] Local notifications for what is stuck.

## Next

- [ ] Continue accessibility review and improve VoiceOver coverage.
- [ ] Have Spanish, German, and Italian interface text reviewed by native
      speakers.
- [ ] Expand compatibility testing across supported service versions.
- [ ] Evaluate additional services proposed through the
      [new service issue template](../.github/ISSUE_TEMPLATE/new_service.yml).

No Apple Watch app is planned.

## How to follow progress

Use the repository's open issues and pull requests for current implementation
details. Release-specific tasks are listed in [RELEASE.md](RELEASE.md).
