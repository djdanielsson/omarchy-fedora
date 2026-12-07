#!/usr/bin/env bash
# Omarchy-Fedora bootc build script — runs inside container build
set -ouex pipefail

ARCH="$(uname -m)" # x86_64 or aarch64

# 1. Repos: dnf5 plugin names (this image uses dnf5, not dnf4)
dnf install -y 'dnf5-command(copr)' dnf5-plugins

# Hyprland + Omarchy ports (fedora-44 x86_64 chroots):
# - agaspar/omedora-4: hyprland, hyprpicker, hyprsunset, xdg-desktop-portal-hyprland,
#   hyprland-guiutils, uwsm, lazygit, starship, tensaku, herdr, omedora-nerd-fonts, ...
# - whelanh/omarchy: aether, cliamp, omacalc, omacut, omawrite, hyprland-preview-share-picker
# - randalthor17/caelestia-fedora: caelestia-shell + caelestia-cli built against
#   plain quickshell (gmanka/caelestia was dropped: it hard-requires quickshell-git,
#   which conflicts with stock AND omedora-4 quickshell).
# NOTE: single Hyprland source only. denorath/navigator-hyprland was dropped because its
# hyprutils 0.10 conflicts with omedora-4's hyprutils 0.13/0.14. Lock/idle use stock
# swaylock+swayidle instead of hyprlock+hypridle (see packages-common.txt).
# quickshell intentionally NOT from COPR — it is in stock Fedora 44.
for copr in agaspar/omedora-4 whelanh/omarchy; do
  dnf copr enable -y "$copr" || echo "WARNING: COPR $copr enable failed"
done

# Caelestia lock uses the fedora-44 chroot (matches the base release). If/when
# the base moves to a newer Fedora and upstream publishes a matching build,
# delete this explicit repo and add randalthor17/caelestia-fedora back to the
# loop above.
rpm --import https://download.copr.fedorainfracloud.org/results/randalthor17/caelestia-fedora/pubkey.gpg || \
  echo "WARNING: caelestia key import failed"
cat > /etc/yum.repos.d/_copr_randalthor17-caelestia-fedora.repo <<'EOF'
[copr:copr.fedorainfracloud.org:randalthor17:caelestia-fedora]
name=Copr repo for caelestia-fedora owned by randalthor17 (fedora-44 chroot)
baseurl=https://download.copr.fedorainfracloud.org/results/randalthor17/caelestia-fedora/fedora-44-x86_64/
type=rpm-md
skip_if_unavailable=True
gpgcheck=1
gpgkey=https://download.copr.fedorainfracloud.org/results/randalthor17/caelestia-fedora/pubkey.gpg
repo_gpgcheck=0
enabled=1
enabled_metadata=1
EOF

# RPM Fusion free+nonfree needed for: vlc, obs-studio extras, intel-media-driver extras, codecs
dnf install -y \
  https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-44.noarch.rpm \
  https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-44.noarch.rpm || echo "WARNING: rpmfusion install failed"

# Tailscale repo (per 2026-09-10: tailscale wanted, Intel-only image)
# 2026-09-12 fix: import repo GPG key non-interactively, otherwise every dnf
# run prompts "Is this ok [y/N]" + "repomd.xml GPG signature verification
# error: Signing key not found" (seen live on T14s).
rpm --import https://pkgs.tailscale.com/stable/fedora/repo.gpg || echo "WARNING: tailscale key import failed"
if [[ ! -f /etc/yum.repos.d/tailscale.repo ]]; then
  dnf config-manager addrepo --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo || \
    curl -fsSL https://pkgs.tailscale.com/stable/fedora/tailscale.repo -o /etc/yum.repos.d/tailscale.repo || \
    echo "WARNING: tailscale repo setup failed"
fi

dnf update -y

# 2. Main package set (see packages-common.txt for rationale / Arch->Fedora mapping)
# shellcheck disable=SC2046
dnf install -y $(grep -v '^#' /ctx/packages-common.txt | grep -v '^$' | tr '\n' ' ')

# 3. Warp terminal via official yum repo (per docs.warp.dev — the
# https://app.warp.dev/get_warp download URL returns an HTML interstitial to curl,
# so Rosa-style direct .rpm download does NOT work; repo install also gives updates)
rpm --import https://releases.warp.dev/linux/keys/warp.asc || echo "WARNING: warp key import failed"
cat > /etc/yum.repos.d/warpdotdev.repo <<'EOF'
[warpdotdev]
name=warpdotdev
baseurl=https://releases.warp.dev/linux/rpm/stable
enabled=1
gpgcheck=1
gpgkey=https://releases.warp.dev/linux/keys/warp.asc
EOF
dnf install -y warp-terminal || echo "WARNING: warp-terminal install failed"

# 4. mise (devops package manager for node/opencode/codex AI CLIs)
# Fedora has no mise-bin rpm — use upstream install to /usr/local/bin
curl -fsSL https://mise.run | MISE_INSTALL_PATH=/usr/local/bin/mise sh

# 4b. tzupdate (not packaged for Fedora — PyPI, same tool Omarchy ships)
pip install --prefix=/usr/local tzupdate || echo "WARNING: tzupdate pip install failed"

# 5. Systemd defaults (image-mode: enable, don't start)
systemctl enable sddm.service || true
systemctl enable NetworkManager.service || true
systemctl enable bluetooth.service || true
systemctl enable cups.service || true
systemctl enable thermald.service || true
systemctl enable tuned.service || true
systemctl enable tuned-ppd.service || true
systemctl enable firewalld.service || true
# LocalSend (LAN share, Flathub at first boot): allow its port through the
# default public zone in the image so discovery works out of the box.
# NOTE: must use firewall-offline-cmd here, not firewall-cmd --permanent:
# there is no running firewalld/D-Bus during container builds, so
# firewall-cmd always fails (previously hidden by 2>/dev/null || true and
# the image shipped without the rule). The declarative override in
# system_files/etc/firewalld/zones/public.xml is the source of truth;
# this is idempotent belt-and-suspenders for the build.
firewall-offline-cmd --zone=public --add-port=53317/tcp || true
firewall-offline-cmd --zone=public --add-port=53317/udp || true
systemctl enable podman.socket || true
systemctl enable tailscaled.service || true
systemctl enable chronyd.service || true
systemctl enable sshd.service || true
systemctl enable fprintd.service || true
systemctl enable ModemManager.service || true
systemctl enable upower.service || true
systemctl enable fwupd-refresh.timer || true
# First-boot flatpak provisioning (/var is local state — see service file)
systemctl enable omarchy-firstboot-flatpak.service || true
# First-run per-user GitHub setup prompt (runs once on first login)
systemctl --global enable omarchy-firstrun-github.service || true
# First-run per-user default theme seed (lumon wallpaper + palette, once per
# user, no-op when a theme already exists — otherwise fresh installs boot
# with theme "Unknown" and no background).
systemctl --global enable omarchy-firstrun-theme.service || true
# Auto timezone from location (tzupdate via timer + NM dispatcher)
systemctl enable omarchy-tzupdate.timer || true
# sudoers for passwordless desktop helpers (DNS switch from UI)
chmod 0440 /etc/sudoers.d/omarchy-dns 2>/dev/null || true
# Caelestia shell (lock screen) autostart if the COPR ships a user unit
systemctl --global enable caelestia-shell.service 2>/dev/null || true
# Crash/OOM notifications and Taildrop receiving for the logged-in user
systemctl --global enable omarchy-crash-watch.service || true
systemctl --global enable omarchy-tailscale-receive.service || true
# bootc auto-update check (image-mode updates come from GHCR container, not dnf)
# Weekly GHCR rebuild + `bootc upgrade` on client pulls it. Enable timer for staged check.
systemctl enable bootc-fetch-apply-updates.timer || true
# Record whether the registry has a newer OS image for the bar's update icon.
# Separate from the auto-updater above: that stages silently, this only reports.
systemctl enable omarchy-image-update-check.timer || true

# Fingerprint auth via Fedora-native authselect (sudo through system-auth).
# No enrolled fingers at build time; pam_fprintd ignores and password applies
# until the user runs fprintd-enroll. Idempotent.
authselect enable-feature with-fingerprint || echo "WARNING: authselect fingerprint failed"

# 5b. Flatpak + Flathub (per 2026-09-10: yes to flatpak) + Bitwarden
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
flatpak install -y --system flathub com.bitwarden.desktop || echo "WARNING: bitwarden flatpak install failed"
# Tailscale sysusers/tmpfiles handled by rpm; no `tailscale up` at build time

# 6. Remove anything pulled in by base we explicitly don't want
# fedora-bootc:44 is minimal already — nothing to remove here.
# We deliberately do NOT install: docker*, chromium, webapps, clang/llvm/ruby/lua toolchains.
# No second terminal per owner choice — Warp only (foot omitted on purpose).

# 7. xdg-terminal-exec default -> warp (overrides Omarchy foot default)
mkdir -p /etc/xdg/xdg-terminal-exec
printf 'warp.desktop\n' > /etc/xdg/xdg-terminal-exec/terminal.list || true

# 7a. Compile dconf defaults (dark mode in etc/dconf/db/local.d/).
dconf update 2>/dev/null || true

# 7b. SDDM "omarchy" theme = stock maldives + Lumon wallpaper (2026-09-12).
# Vendoring the whole theme in git is wasteful; derive it at build time.
if [[ -d /usr/share/sddm/themes/maldives ]]; then
  rm -rf /usr/share/sddm/themes/omarchy
  cp -r /usr/share/sddm/themes/maldives /usr/share/sddm/themes/omarchy
  sed -i 's|^background=.*|background=/usr/share/omarchy-fedora/themes/lumon/backgrounds/02-opinions-equally.webp|' /usr/share/sddm/themes/omarchy/theme.conf
  sed -i 's/^Name=.*/Name=Omarchy/; s/^Theme-Id=.*/Theme-Id=omarchy/' /usr/share/sddm/themes/omarchy/metadata.desktop
fi

# 7c. Bluetooth bar button must survive rfkill-off (2026-09-12).
# rfkill block unpowers the Intel USB BT device (usb 1-10 disconnect), so
# BlueZ reports no adapter and `visible: adapter !== null` hides the button
# exactly when the user needs it to toggle back on. Keep it always visible
# with the off icon instead.
BT_PANEL=/usr/share/omarchy-fedora/shell/plugins/panels/bluetooth/Panel.qml
if [[ -f $BT_PANEL ]]; then
  sed -i 's|if (!adapter) return ""|if (!adapter) return "󰂲"|' "$BT_PANEL"
  python3 - "$BT_PANEL" <<'EOF' || echo "WARNING: bluetooth Panel.qml visible patch failed"
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = "visible: adapter !== null"
assert old in s, "visible gate not found"
s = s.replace(old, "// Fedora fix (see 7c above): keep button to re-enable.\n  visible: true", 1)
old_fn = """  function toggleBluetooth() {
    if (!adapter) return
    Quickshell.execDetached(["omarchy-bluetooth-power", adapter.enabled ? "off" : "on"])
  }"""
new_fn = """  function toggleBluetooth() {
    // Fedora fix: no adapter (rfkill-off) means direction is "on".
    Quickshell.execDetached(["omarchy-bluetooth-power", adapter && adapter.enabled ? "off" : "on"])
  }"""
assert old_fn in s, "toggle fn not found"
s = s.replace(old_fn, new_fn, 1)
old_sw = """          ToggleSwitch {
            id: powerSwitch
            visible: !!root.adapter"""
new_sw = """          ToggleSwitch {
            id: powerSwitch
            // Fedora fix: keep the switch with no adapter, else no way back on.
            visible: true"""
assert old_sw in s, "power switch not found"
s = s.replace(old_sw, new_sw, 1)
open(p, "w", encoding="utf-8").write(s)
EOF
fi

# 7d. Calendar popup ~30% smaller (2026-09-12): at 560 wide it eats half a
# 1080p screen. Scale cells + hero + popup together so nothing clips.
CAL_PANEL=/usr/share/omarchy-fedora/shell/plugins/panels/clock/Panel.qml
if [[ -f $CAL_PANEL ]]; then
  python3 - "$CAL_PANEL" <<'EOF' || echo "WARNING: clock Panel.qml scale patch failed"
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
subs = [
  ("readonly property int cellWidth: Style.space(52)", "readonly property int cellWidth: Style.space(36)"),
  ("readonly property int cellHeight: Style.space(34)", "readonly property int cellHeight: Style.space(24)"),
  ("readonly property int weekColumnWidth: Style.space(32)", "readonly property int weekColumnWidth: Style.space(22)"),
  ("readonly property int gutterWidth: Style.space(14)", "readonly property int gutterWidth: Style.space(10)"),
  ("contentWidth: panel.fittedContentWidth(Style.space(560))", "contentWidth: panel.fittedContentWidth(Style.space(392))"),
  ("font.pixelSize: 48", "font.pixelSize: 34"),
  ("font.pixelSize: 52", "font.pixelSize: 36"),
]
for old, new in subs:
    assert s.count(old) == 1, f"pattern not unique/found: {old}"
    s = s.replace(old, new, 1)
open(p, "w", encoding="utf-8").write(s)
EOF
fi

# 7e. Send-files button beside the Wi-Fi QR action (2026-09-12). Inserting
# into the header index math would renumber keyboard nav, so the button is
# mouse-only; keyboard users use Setup > Network > Send Files (menu jsonc).
NET_PANEL=/usr/share/omarchy-fedora/shell/plugins/panels/network/Panel.qml
if [[ -f $NET_PANEL ]]; then
  python3 - "$NET_PANEL" <<'EOF' || echo "WARNING: network Panel.qml send-button patch failed"
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = """          Button {
            id: speedAction"""
new = """          Button {
            id: sendAction
            // Fedora addition: nearby sharing next to the QR code.
            // Mouse-only on purpose — keyboard users reach it through
            // Setup > Network > Send Files, so the header index math stays untouched.
            iconText: "󰥦"
            tooltipText: "Send files (LocalSend)"
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
            iconSize: Style.font.subtitle * 1.5
            horizontalPadding: Style.space(5)
            verticalPadding: Style.space(2)
            Layout.alignment: Qt.AlignVCenter
            onClicked: { if (root.bar) root.bar.run("flatpak run org.localsend.localsend_app") }
          }

          Button {
            id: speedAction"""
assert old in s, "speedAction anchor not found"
s = s.replace(old, new, 1)
open(p, "w", encoding="utf-8").write(s)
EOF
fi

# 7f. Lock fingerprint false-positive (2026-09-12): the enrolled check greps
# for "finger", which also matches "no fingers enrolled" — phantom icon plus
# PAM error spam with nothing enrolled. Match the negative instead.
LOCK_SVC=/usr/share/omarchy-fedora/shell/plugins/lock/Service.qml
if [[ -f $LOCK_SVC ]]; then
  python3 - "$LOCK_SVC" <<'EOF' || echo "WARNING: lock Service.qml fingerprint patch failed"
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old = 'fprintd-list \\"$USER\\" 2>/dev/null | grep -qi finger; then echo yes; else echo no; fi'
new = 'out=$(fprintd-list \"$USER\" 2>/dev/null || true); if echo \"$out\" | grep -qiE \"found [1-9]\" && ! echo \"$out\" | grep -qi \"no fingers enrolled\"; then echo yes; else echo no; fi'
assert s.count(old) == 1, "fingerprint check not found"
s = s.replace(old, new, 1)
open(p, "w", encoding="utf-8").write(s)
EOF
fi

# 8. Cleanup
dnf clean all
rm -rf /var/cache/* /tmp/*
