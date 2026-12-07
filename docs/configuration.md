# Configuration

## Build

`build_files/build.sh` runs inside the container build (`Containerfile` copies `system_files/` + `build_files/`).

- Enables COPRs: `agaspar/omedora-4`, `whelanh/omarchy`, `randalthor17/caelestia-fedora`; RPM Fusion free/nonfree; Tailscale repo (key imported non-interactively).
- Installs `build_files/packages-common.txt`, Warp repo, `mise`, `tzupdate`.
- Enables services: `sddm`, `NetworkManager`, `bluetooth`, `cups`, `thermald`, `tuned` + `tuned-ppd`, `firewalld`, `podman.socket`, `tailscaled`, `chronyd`, `fprintd`, `ModemManager`, `upower`, `fwupd-refresh.timer`, `omarchy-firstboot-flatpak`, per-user `omarchy-firstrun-github`.
- Tweaks: `xdg-terminal-exec` → `warp.desktop`; derives SDDM `omarchy` theme from maldives + Lumon wallpaper (02); patches QML for BT visibility + calendar size + network Send button + clock clicks + lock fingerprint check.

## First boot

- **Flatpak:** `omarchy-firstboot-flatpak.service` adds Flathub, installs Bitwarden/LocalSend/Firefox/Steam, applies LocalSend home override; retries until success, then touches a done-file.
- **Per-user:** `omarchy-firstrun-github.service` (global user unit) opens a floating terminal once to set `git user.name`/`email` + `gh auth` + offers `fprintd-enroll` (see [Fingerprint](fingerprint.md)).

## Auto timezone

`omarchy-tzupdate.service` + `.timer` (boot + 12h, persistent) plus NetworkManager dispatcher `99-omarchy-tzupdate` on full connectivity — `tzupdate` keeps `/etc/localtime` in sync when you travel.

## Bar & shell

Skels for Hyprland (`~/.config/hypr/`), Omarchy shell (`~/.config/omarchy/shell.json` — media + mic widgets, Lumon default, 150s screensaver / 300s lock), and Caelestia shell.json (background off, lock on, bar excluded on all outputs).

## Known image patches

All live in `build.sh` steps 7b–7g so they apply on top of real vendored QML rather than frozen-in-git copies.

## Ported desktop features (2026-12)

Bash-only ports from upstream omarchy; no Lua config-layer changes were needed.

- **Weather location:** `omarchy-weather-location --set "Chicago" 41.88,-87.63 --country US`, or `--clear` to fall back to IP geolocation. Stored in `~/.local/state/omarchy/settings/weather.json`, which the weather panel already reads. `omarchy-weather-status` / `-icon` feed the bar.
- **Transcode:** `omarchy-transcode` (menu: Trigger > Transcode, picker from `~/Pictures` + `~/Videos`) or `omarchy-transcode file.mov mp4 1080p`. Output lands beside the input as `<name>-<resolution>.<format>` and the file URI is copied to the clipboard. Needs `ffmpeg` (videos) and ImageMagick (pictures).
- **Screen recording with webcam:** menu Trigger > Capture > Screenrecord, or `omarchy-capture-screenrecording-with-webcam`. Enumerates cameras with `v4l-utils`, skipping metadata and media-controller nodes.
- **Taildrop:** `omarchy-tailscale-send <machine> <file...>` from a terminal. `omarchy-tailscale-receive.service` runs for the logged-in user and saves incoming files to `~/Downloads`; clipboard transfers go to `~/Downloads/Taildrop Clipboard/`.
- **Crash/OOM notifications:** `omarchy-crash-watch.service` follows the journal and toasts on `systemd-coredump` and `systemd-oomd`/cgroup OOM events. `omarchy-crash-mute hyprland` silences one program; menu Trigger > Toggle > Crash Capture stops all of them.

Both user units are enabled with `systemctl --global enable` at build time and pin `PATH=/usr/share/omarchy-fedora/bin:…` so the `omarchy-*` helpers resolve even if uwsm has not exported the session environment yet.
