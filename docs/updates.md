# Updates & rollback

This is image-mode — no `dnf upgrade` on the client.

```bash
bootc status                         # tracked image + staged deployment
sudo bootc upgrade                   # fetch :44, stage for next boot
sudo bootc upgrade --apply           # fetch + apply now (reboots)
sudo bootc upgrade --check           # metadata only: is there anything newer?
sudo bootc rollback                  # previous deployment
flatpak update                       # Bitwarden, Firefox, LocalSend, Steam, etc.
```

Flatpak remotes/apps update in place; the OS itself only moves via `bootc`. `bootc-fetch-apply-updates.timer` is enabled, so a new GHCR image is normally staged by itself and applied at shutdown.

## The bar's update indicator

The icon (`omarchy.system-update`) is a shell widget over `omarchy-update-available`, which has two sources:

- **Flatpak apps** — `flatpak remote-ls --system --updates`, run as the user.
- **The bootc OS image** — read from `/var/lib/omarchy/image-update.json`, written by `omarchy-image-update-check.timer` (root, boot + every 6 h). `bootc upgrade --check` needs root and the registry, so it cannot run from the widget itself.

The state file carries two independent facts:

- `available` — the registry has an image the running system is not on.
- `staged` — a deployment is already queued; a reboot (or shutdown) applies it.

When both are true the icon says **"OS image staged: reboot to apply"**, because there is nothing left to fetch. If the registry check fails (offline, auth), the previous `available` answer is kept and the error recorded in the same file, so a transient failure does not silently hide a real update. The widget re-checks as soon as NetworkManager reports full connectivity, so a check that ran before Wi-Fi came up does not hide until the six-hour timer.

Clicking the icon (or **Update > Check and apply updates** in the menu) runs `omarchy-update`: Flatpak updates now, then `sudo bootc upgrade` stages the image if one is available, and the indicator refreshes to whatever is actually left. **Update > Reboot to apply image update** appears only while a staged deployment is waiting.

Inspect by hand:

```bash
cat /var/lib/omarchy/image-update.json
systemctl status omarchy-image-update-check.timer
sudo systemctl start omarchy-image-update-check.service   # force a re-check
```
