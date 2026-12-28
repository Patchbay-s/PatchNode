# PatchNode — verification checklist

This checklist is safe to publish: use demo data or a deliberately isolated
test environment. Do not add real server names, addresses, credentials,
diagnostic exports, or screenshots from a live installation to the repository.

## Repository checks

- [x] `git diff --check`
- [x] `scripts/check-pbxproj.sh`
- [x] `scripts/check-environment.sh`
- [x] `scripts/check-shipped-hosts.sh`
- [x] Run `swift test` in every package on the maintainer's Mac (1.3: 1,202 tests passed).
- [x] Build the app with Xcode on the maintainer's Mac (1.3: no errors or warnings):

  ```sh
  xcodebuild -project PatchNode.xcodeproj -scheme PatchNode \
    -destination 'generic/platform=iOS' build
  ```

The app and Apple-platform tests were not built in the static audit environment.

## On-device checks after an update

- [ ] Install the update over the existing app; do not delete the previous
      installation first.
- [ ] Confirm saved services, their settings, and saved credentials are still
      present and usable. Verify this before removing the previous app version.
- [ ] Confirm widgets, shortcuts, and configuration preferences still work.
- [ ] Confirm the app and widget display name is PatchNode.
- [ ] Check the English, French, Spanish, German, and Italian display names and
      key screens.
- [ ] Exercise demo mode and the main screens for each supported service.
- [ ] Confirm export files and diagnostic sharing contain no credentials or
      real installation details.
- [ ] Check the privacy and support links after GitHub Pages is published.
- [ ] 1.3: Settings › Help and support › Contact support opens Mail addressed to
      patchbay-s@proton.me, in each of the five languages.
- [ ] 1.3: the new app icon shows on the Home Screen, in Settings and in widgets.

## 1.4 — media and quick actions

- [ ] Add each of the eight services from Settings; a wrong key or password is
      refused with a clear message, and qBittorrent does not ban the device.
- [ ] A torrent sent by Radarr or Sonarr appears once, with its film or series.
- [ ] Pause and resume a torrent on qBittorrent 5 (and 4 if available).
- [ ] Delete a test download; remove a season pack from Sonarr: every episode
      leaves the queue.
- [ ] "Look for another release" blocklists the release and starts a search.
- [ ] Search a title with an accent, an apostrophe and "&"; request a film, a
      series, an album and a track.
- [ ] An indexer that never answers shows in "What's stuck".
- [ ] Open a search result before the search ends, then go back: what was found
      is still there.
- [ ] Start a Plex scan while leaving Wi-Fi: Diagnostics shows one request.
- [ ] The calendar shows the right days, and episodes at the local time.
- [ ] Add the "Upcoming releases" widget in its three sizes.
- [ ] Quick actions: restart a test LXC and a test container, scan a Plex
      library; the star keeps a target on top, and on a row it never asks to act.
- [ ] Shortcuts: "Scan a Plex library" asks for a confirmation.
- [ ] VMs, LXC and containers still start, stop and restart from their own
      screens.
- [ ] Demo mode: the Media screen, the search and a request work offline.

## Screenshot review

- [ ] Capture only in demo mode or with fabricated data.
- [ ] Before committing any capture, inspect and blur or replace every address,
      domain, host name, user name, token, and serial number.
- [ ] Review the full image at readable zoom; do not rely only on a thumbnail.
