#!/usr/bin/env bash
# CI rebuild variant of build-v2.1o.sh for GitHub Actions (ubuntu-24.04).
# Differences: WORK under the checkout, upstream Mozilla repo instead of
# the local mozrepo-mirror, asset paths under assets/. Generated 2026-12-28
# to restore an ISO for the record-only v2.1o release; package versions
# and v21 sources are newer than the original build.
# 34OS v2.1o build (v2.2 candidate). Based on build-v2.1m.sh;
# changes (2026-12-18, GUI-only dead terminal icon):
# - v21/wm.c: Astro desktop icons and start-menu entries whose
#   program is not installed are hidden (checked at WM startup).
#   GUI-only installs purge sakura, so the terminal icon/menu and
#   the installer icon/menu (install34 runs inside sakura) no
#   longer show as dead launchers there; live/normal forms keep
#   them. Same rule covers browser/files/writer/calc if removed.
# - install34 (embedded + install34.sh): GUI-only form also
#   removes the sakura.desktop copies from ~/Desktop and skel.
# - 34os-genmenu: Fluxbox menu app lines (and CLIに戻る) are
#   emitted only when the program exists.
# Everything else is v2.1m unchanged. Original v2.1m header:
# 34OS v2.1m build (v2.2 candidate). Based on build-v2.1l.sh;
# changes (2026-12-17 QEMU finding, GUI-only form black desktop):
# - v21/greeter.c: start the X session by exec'ing ~/.xinitrc
#   directly instead of via "bash -l". The login shell still had
#   /dev/tty1 as controlling terminal, so profile.d/34os-fbterm.sh
#   exec'd fbterm before .xinitrc ran and Astro never started
#   (black X root window). The session also gets the standard
#   PATH (not the CLI front PATH), FBTERM_STARTED=1,
#   XDG_SESSION_TYPE=x11 and LANG=ja_JP.UTF-8 if unset.
# - profile.d/34os-fbterm.sh: never hand tty1 to fbterm when
#   DISPLAY is set (a GUI session already owns the screen).
# Everything else is v2.1l unchanged. Original v2.1l header:
# 34OS v2.1l build (v2.2 candidate). Based on build-v2.1k.sh;
# changes (2026-12-17 decisions):
# - Astro USB warning root-cause fix in v21/wm.c (reparent-derived
#   UnmapNotify no longer misread as withdrawal; ignore_unmap guard).
# - install34 whiptail TUI (arrow keys + Enter, Debian-installer
#   style): disk contents shown before choice, copy progress gauge,
#   log at /tmp/install34.log, triple confirmation unchanged.
# - Install forms: both / CLI only (GUI purged) / GUI only (terminal
#   + tty logins removed, boot splash -> 34os-greeter login screen
#   or opt-in autologin; system base CLI stays).
# - Astro desktop + start menu gain an installer icon/entry.
# - Plymouth theme background set to 34チャコール #343434 (the theme
#   itself already existed since v2.1f).
# 34OS v2.1k build (v2.2 candidate). Based on build-v2.1j.sh;
# changes: Astro (34os-wm) is now the standard desktop session and
# Fluxbox starts only with the ~/.34os-fluxbox flag (or gogui
# fluxbox), per 2026-12-17 decision. Everything from v2.1j is
# included, including notice-watch waiting up to 10s for the WM to publish
# _NET_SUPPORTED before showing the live-USB warning, so the
# gxmessage window no longer falls into the Astro WM startup gap
# and stays unmapped (v2.1i QEMU finding, 2026-12-15). Everything
# from v2.1i is included. Original v2.1i header follows.
# 34OS v2.1i build (v2.2 candidate). Based on build-v2.1h.sh;
# changes: BSOD hardening (2026-12-14 instruction). v21/bsod.c now
# watches the sysfs block entry and the device major:minor as well
# as the node name, locks itself in RAM with mlockall, exercises
# the copy path before arming, and only logs "armed" after the
# pixmap is rendered. The notice watcher now retries boot-device
# detection for up to 2 minutes instead of giving up after one
# look at session start. Everything from v2.1h is included:
# gxmessage for Japanese live notices + Astro panel/Print fix.
# Original v2.1g header follows.
# 34OS v2.1g build. Reconstructed 2026-11-30 in the new environment:
# build-v2.1e.sh (last script in git) + the v2.1f features recovered
# from the v2.1f ISO itself (Plymouth theme, login-time fbterm, help
# credit, front touch/whoami, Fluxbox Print key, Desktop apulse) +
# the five v2.1f real-hardware fixes (see v21g-fixes.md).
# Former gap, closed 2026-12-03: the Astro (34os-wm) panel-overlap
# fix and Astro Print key from v2.1f were recovered from the v2.1f
# binary (disassembly vs. a fresh v2.1d build) and restored into
# v21/wm.c. v2.1g's ISO predates this; it lands in the next build.
# 34OS v1 prototype build: CLI-only live ISO on Ubuntu 24.04 (noble) minbase
set -euo pipefail
cd "$(dirname "$0")/.."

SUITE=noble
MIRROR="${MIRROR:-http://archive.ubuntu.com/ubuntu/}"
WORK="$PWD/build-work"
mkdir -p "$WORK"
ROOTFS=$WORK/rootfs
ISODIR=$WORK/iso
OUT="${OUT:-34os-v2.1o.iso}"
LOG=build-v2.1o.log

exec > >(tee -a "$LOG") 2>&1
echo "=== 34OS v1 build started: $(date -Is) ==="

# 1) base system (minbase) — pass proxy env through sudo for debootstrap's wget
if [ ! -d "$ROOTFS/bin" ]; then
  sudo rm -rf "$ROOTFS"
  sudo env http_proxy="${http_proxy:-}" https_proxy="${https_proxy:-}" HTTP_PROXY="${http_proxy:-}" HTTPS_PROXY="${https_proxy:-}" \
    TAR_OPTIONS="--no-same-owner" \
    debootstrap --variant=minbase "$SUITE" "$ROOTFS" "$MIRROR"
fi

# helper to run commands inside the rootfs
in_chroot() { sudo chroot "$ROOTFS" /usr/bin/env -i PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive "$@"; }

# chroot needs /proc mounted and a writable /dev/null.
# (This sandbox forbids mknod and cross-session mounts, so do it here, every run:
#  /proc is mounted fresh, and debootstrap's regular-file /dev/null is made world-writable.)
sudo mountpoint -q "$ROOTFS/proc" || sudo mount -t proc proc "$ROOTFS/proc" || true
[ -f "$ROOTFS/dev/null" ] && sudo chmod 666 "$ROOTFS/dev/null" || true

# 2) sources + packages (kernel, live boot, editor, locale)
# chroot has no DNS config of its own; copy the host's resolv.conf and hosts in
# (hosts maps the egress proxy name to the gateway; without it apt resolves a dead fake IP)
sudo cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf" || true
sudo cp /etc/hosts "$ROOTFS/etc/hosts" || true
# apt inside chroot needs the proxy written to a config file (env is cleared in chroot)
if [ -n "${http_proxy:-}" ]; then
  printf 'Acquire::http::Proxy "%s";\nAcquire::https::Proxy "%s";\n' "$http_proxy" "$https_proxy" \
    | sudo tee "$ROOTFS/etc/apt/apt.conf.d/99build-proxy" >/dev/null
fi
# apt timeouts (AGENTS.md lesson: never leave apt-get unbounded)
printf 'Acquire::http::Timeout "30";\nAcquire::https::Timeout "30";\nAcquire::Retries "3";\nAcquire::http::Dl-Limit "0";\n' \
  | sudo tee "$ROOTFS/etc/apt/apt.conf.d/99build-timeouts" >/dev/null
echo "deb $MIRROR $SUITE main universe" | sudo tee "$ROOTFS/etc/apt/sources.list" >/dev/null
echo "deb $MIRROR $SUITE-updates main universe" | sudo tee -a "$ROOTFS/etc/apt/sources.list" >/dev/null
echo "34os" | sudo tee "$ROOTFS/etc/hostname" >/dev/null

# v1 branding: show 34OS, not Ubuntu (login banner + release info)
sudo tee "$ROOTFS/etc/issue" >/dev/null <<'EOS'
34OS v2.1o \n \l
EOS
sudo sed -i 's/^NAME=.*/NAME="34OS"/; s/^PRETTY_NAME=.*/PRETTY_NAME="34OS v2.1o"/' "$ROOTFS/etc/os-release"
if [ -f "$ROOTFS/etc/lsb-release" ]; then
  sudo sed -i 's/^DISTRIB_ID=.*/DISTRIB_ID=34OS/; s/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION="34OS v2.1o"/' "$ROOTFS/etc/lsb-release"
fi

# v2: ca-certificates first: the Mozilla repo is HTTPS-only and a fresh
# minbase chroot cannot verify TLS yet. Without this, apt silently skips
# the Mozilla repo and Ubuntu's snap-stub firefox gets installed instead
# (this killed the first v2 CI run at the langpack download).
in_chroot apt-get update
in_chroot apt-get install -y --no-install-recommends ca-certificates

# v2.1g (new environment): the sandbox egress proxy intercepts TLS
# with its own CA. The host trusts it, a fresh chroot does not, so
# apt fails certificate verification on the HTTPS-only Mozilla repo
# and only Ubuntu's snap stub remains (v2.1g run 2, 2026-11-30).
# Trust the proxy CA for the build only; the v1.2 cleanup below
# removes it again before the image is packed.
if [ -f /usr/local/share/ca-certificates/hatch-egress-ca.crt ]; then
  sudo cp /usr/local/share/ca-certificates/hatch-egress-ca.crt "$ROOTFS/usr/local/share/ca-certificates/build-egress-ca.crt"
  in_chroot update-ca-certificates >/dev/null 2>&1 || true
fi

# v2: Mozilla official APT repository (Firefox .deb, no snap)
sudo mkdir -p "$ROOTFS/etc/apt/keyrings"
curl -fsSL --connect-timeout 30 --max-time 300 https://packages.mozilla.org/apt/repo-signing-key.gpg | sudo tee "$ROOTFS/etc/apt/keyrings/packages.mozilla.org.asc" >/dev/null
# LOCAL-REPO VARIANT (2026-12-15): background-prep egress denies apt's
# https to packages.mozilla.org (proxy 403), curl is allowed. Firefox
# 162.0~build1 deb was pre-fetched with curl (sha256 verified against
# upstream Packages) into ./mozrepo-mirror as a flat file repo. After
# install, upstream list/pin are restored below and /mozrepo removed,
# so the shipped image is identical in config to the upstream build.
sudo rm -rf "$ROOTFS/mozrepo"
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" | sudo tee "$ROOTFS/etc/apt/sources.list.d/mozilla.list" >/dev/null
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' | sudo tee "$ROOTFS/etc/apt/preferences.d/mozilla" >/dev/null

# v2.1g: fail fast if the Mozilla repo did not come through. A
# transient proxy error makes apt silently skip the repo, and the
# build then only discovers it after the whole GUI pack installed
# Ubuntu's snap-stub firefox (first v2.1g run, 2026-11-30). Retry
# the update until the firefox candidate is a real Mozilla version
# (the Ubuntu stub's version string contains "snap"), else stop.
mozilla_ok=0
for try in 1 2 3; do
  in_chroot apt-get update || true
  cand=$(in_chroot apt-cache policy firefox | sed -n 's/.*Candidate: //p' | head -1)
  case "$cand" in
    ""|*snap*) echo "Mozilla repo not ready (try $try, candidate: ${cand:-none}), retrying..." >&2 ;;
    *) mozilla_ok=1; break ;;
  esac
  sleep 5
done
if [ "$mozilla_ok" != 1 ]; then
  echo "ERROR: Mozilla APT repo unavailable; refusing to build with the snap-stub firefox" >&2
  exit 1
fi

# linux-firmware + firmware-sof-signed must be explicit:
# linux-image-generic only Recommends linux-firmware, so
# --no-install-recommends silently shipped no firmware at all
# (no iwlwifi, no i915 GuC, no SOF audio DSP firmware; found
# 2026-12-18 when an 8th-gen Intel laptop had no sound).
# The firmware trim near the end keeps only the families a
# laptop needs.
in_chroot apt-get install -y --no-install-recommends \
  linux-image-generic linux-firmware firmware-sof-signed live-boot systemd-sysv \
  bash nano locales sudo \
  iproute2 iputils-ping less man-db fbterm kbd \
  grub-pc-bin grub-efi-amd64-bin grub-common grub2-common os-prober dosfstools squashfs-tools parted efibootmgr whiptail dialog

# v2.1e: Secure Boot chain pieces (Ubuntu's own arrangement): the
# Microsoft-signed shim and the Canonical-signed GRUB. The ISO boots
# through them (see the ISO step below) and install34 uses them for
# --uefi-secure-boot installs. shim-signed's postinst points
# /usr/lib/shim/shimx64.efi.signed at the Microsoft-signed binary.
in_chroot apt-get install -y --no-install-recommends shim-signed grub-efi-amd64-signed

# v2.1c recovery: framebuffer image viewer for the boot-time Recovery
# screen (rendered further below). It is only ever run inside the
# initramfs, from live-boot's medium-not-found failure path.
in_chroot apt-get install -y --no-install-recommends fbi

# v2: GUI pack (X + Fluxbox + apps + Japanese input + network + sound)
in_chroot apt-get install -y --no-install-recommends \
  xserver-xorg-core xserver-xorg-legacy xserver-xorg-input-libinput xserver-xorg-video-fbdev xserver-xorg-video-vesa \
  xinit x11-xserver-utils x11-apps procps \
  fluxbox sakura pcmanfm galculator \
  fcitx5 fcitx5-mozc \
  network-manager network-manager-gnome wpasupplicant rfkill dnsmasq policykit-1-gnome fonts-morisawa-bizud-gothic \
  alsa-utils apulse librsvg2-common volumeicon-alsa cbatticon \
  feh mpv scrot firefox x11-utils gxmessage plymouth

# v2: Firefox Japanese langpack. The Mozilla APT repo ships no l10n debs,
# so bundle the official langpack XPI matching the installed Firefox version.
FFVER=$(in_chroot dpkg-query -W -f='${Version}' firefox | sed -e 's/^[^:]*://' -e 's/~.*//' -e 's/-.*//')
case "$FFVER" in *snap*) echo "ERROR: Ubuntu snap-stub firefox installed; Mozilla repo/pin failed" >&2; exit 1;; esac
echo "Firefox version for langpack: $FFVER"
sudo mkdir -p "$ROOTFS/usr/lib/firefox/browser/extensions"
curl -fsSL --connect-timeout 30 --max-time 300 "https://releases.mozilla.org/pub/firefox/releases/${FFVER}/linux-x86_64/xpi/ja.xpi" | sudo tee "$ROOTFS/usr/lib/firefox/browser/extensions/langpack-ja@firefox.mozilla.org.xpi" >/dev/null
# LOCAL-REPO VARIANT: restore upstream Mozilla repo config for the
# shipped image and drop the build-time local mirror.
echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" | sudo tee "$ROOTFS/etc/apt/sources.list.d/mozilla.list" >/dev/null
printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' | sudo tee "$ROOTFS/etc/apt/preferences.d/mozilla" >/dev/null
sudo rm -rf "$ROOTFS/mozrepo"

# ============ v2.1b: Astro window manager (34os-wm) ============
# Astro is a single-file C program (v21/wm.c in the repo). It is
# compiled inside the chroot so the binary links against the image's
# own libraries, with Imlib2 enabled (HAVE_IMLIB2) so the WM renders
# the bundled wallpapers itself. Every build-only package is purged
# again right here, long before the squashfs is packed, so the
# toolchain does not bloat the image. The Imlib2 runtime library is
# installed explicitly first so it is marked manual and the purge's
# autoremove keeps it (34os-wm links against it; feh uses it too).
in_chroot dpkg-query -W -f='${Package}\n' | sort > /tmp/34os-pkg-before.txt || true
for p in libimlib2t64 libimlib2; do
  if in_chroot apt-cache show "$p" >/dev/null 2>&1; then
    in_chroot apt-get install -y --no-install-recommends "$p"
    break
  fi
done
in_chroot apt-get install -y --no-install-recommends \
  gcc pkg-config libx11-dev libxft-dev libfreetype-dev libimlib2-dev python3-pil libcrypt-dev libgtk-3-dev
sudo cp ./v21/wm.c "$ROOTFS/tmp/wm.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -DHAVE_IMLIB2 -o /usr/local/bin/34os-wm /tmp/wm.c $(pkg-config --cflags --libs x11 xft) -lImlib2'
sudo rm -f "$ROOTFS/tmp/wm.c"
# v2.1d: Astro's own desktop icons (project-drawn white line-art
# PNGs, generated by v21/make-icons.py). 34os-wm loads them from
# /usr/share/34os/icons at startup; a missing file falls back to a
# primitive glyph inside the WM, but the build treats it as an
# error so the shipped image always carries the real artwork.
# The PNG files are not tracked in the repo, so generate them
# in-chroot with make-icons.py (python3-pil is present for the
# recovery render below) and place them in the image.
sudo cp ./v21/make-icons.py "$ROOTFS/tmp/make-icons.py"
in_chroot bash -c 'python3 /tmp/make-icons.py && mkdir -p /usr/share/34os/icons && cp /tmp/icons/firefox.png /tmp/icons/files.png /tmp/icons/terminal.png /tmp/icons/writer.png /tmp/icons/calc.png /tmp/icons/installer.png /tmp/icons/settings.png /usr/share/34os/icons/'
sudo rm -f "$ROOTFS/tmp/make-icons.py"
sudo cp ./v21/greeter.c "$ROOTFS/tmp/greeter.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -o /usr/local/bin/34os-greeter /tmp/greeter.c $(pkg-config --cflags --libs x11 xft) -lcrypt'
sudo rm -f "$ROOTFS/tmp/greeter.c"
# GUI-only form login service (enabled by install34 only in that form;
# shipped disabled so live/normal installs keep tty login).
sudo tee "$ROOTFS/etc/systemd/system/34os-greeter.service" >/dev/null <<'EOFGREET'
[Unit]
Description=34OS GUI login screen (greeter)
After=systemd-user-sessions.service
Conflicts=getty@tty1.service
StartLimitIntervalSec=60
StartLimitBurst=5
OnFailure=34os-boot-failed.service

[Service]
ExecStart=/usr/bin/xinit /usr/local/bin/34os-greeter -- :0 vt1 -ac -nolisten tcp
Restart=always
RestartSec=2
StandardInput=tty
TTYPath=/dev/tty1

[Install]
WantedBy=multi-user.target
EOFGREET
# If the greeter keeps failing (start limit hit), show the
# BOOT-FAILED stop screen on a fresh X instead of looping.
sudo tee "$ROOTFS/etc/systemd/system/34os-boot-failed.service" >/dev/null <<'EOFBF'
[Unit]
Description=34OS boot failure stop screen
After=systemd-user-sessions.service
Conflicts=getty@tty1.service

[Service]
ExecStart=/usr/bin/xinit /usr/local/bin/34os-bsod --show BOOT-FAILED -- :0 vt1 -ac -nolisten tcp
StandardInput=tty
TTYPath=/dev/tty1
EOFBF
sudo cp ./v21/bsod.c "$ROOTFS/tmp/bsod.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -o /usr/local/bin/34os-bsod /tmp/bsod.c $(pkg-config --cflags --libs x11 xft)'
sudo rm -f "$ROOTFS/tmp/bsod.c"
sudo cp ./v21/settings.c "$ROOTFS/tmp/settings.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -o /usr/local/bin/34os-settings /tmp/settings.c $(pkg-config --cflags --libs x11 xft)'
sudo rm -f "$ROOTFS/tmp/settings.c"
# Self-made typewriter (GTK3 for fcitx5+mozc input) replaces AbiWord.
sudo cp ./v21/typewriter.c "$ROOTFS/tmp/typewriter.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -o /usr/local/bin/34os-typewriter /tmp/typewriter.c $(pkg-config --cflags --libs gtk+-3.0)'
sudo rm -f "$ROOTFS/tmp/typewriter.c"

# v2.1c recovery: render the boot-time Recovery screen now, while the
# build chroot is up, using the image's own BIZ UDGothic. The PNG is
# shown from the initramfs if the live medium is not found, a moment
# when no font stack is available yet. python3-pil is a build-only
# tool and is purged with the toolchain below.
sudo mkdir -p "$ROOTFS/usr/share/34os"
sudo tee "$ROOTFS/tmp/render-recovery.py" >/dev/null <<'EOFPY'
import glob
import sys

from PIL import Image, ImageDraw, ImageFont


def find_font(bold):
    names = ["BIZUDGothic-Bold.ttf", "BIZUDGothic-Regular.ttf"]
    if not bold:
        names.reverse()
    for name in names:
        hits = sorted(glob.glob("/usr/share/fonts/**/" + name, recursive=True))
        if hits:
            return hits[0]
    return None


bold = find_font(True)
regular = find_font(False)
if not bold or not regular:
    sys.exit("ERROR: BIZ UDGothic fonts not found in the image")

img = Image.new("RGB", (1920, 1080), (0, 0, 0))
d = ImageDraw.Draw(img)
x = 60
y = 64
d.text((x, y), "回復", font=ImageFont.truetype(bold, 90), fill=(255, 255, 255))
y += 150
d.text((x, y), "34OS が正しく読み込まれませんでした",
       font=ImageFont.truetype(bold, 40), fill=(255, 255, 255))
y += 64
body = ImageFont.truetype(regular, 27)
d.text((x, y), "要求されたデバイスが接続されていないため、起動に失敗しました",
       font=body, fill=(255, 255, 255))
y += 90
d.text((x, y), "STATUSコード： ROOT_USB_NOT_FOUND", font=body, fill=(255, 255, 255))
y += 48
d.text((x, y), "Live USBを正しく接続してください", font=body, fill=(255, 255, 255))
y += 90
d.text((x, y), "Live USBを挿しなおすか、正しく接続されているかを確かめて、やり直してください",
       font=body, fill=(255, 255, 255))
img.save("/usr/share/34os/recovery.png")
print("34OS: recovery.png rendered")
EOFPY
in_chroot python3 /tmp/render-recovery.py
sudo rm -f "$ROOTFS/tmp/render-recovery.py"
if [ ! -f "$ROOTFS/usr/share/34os/recovery.png" ]; then
  echo "ERROR: /usr/share/34os/recovery.png was not rendered" >&2
  exit 1
fi
in_chroot apt-get remove --purge -y \
  gcc pkg-config libx11-dev libxft-dev libfreetype-dev libimlib2-dev python3-pil libcrypt-dev libcrypt-dev
in_chroot apt-get autoremove --purge -y
in_chroot dpkg-query -W -f='${Package}\n' | sort > /tmp/34os-pkg-after.txt || true
echo "--- packages removed with the WM toolchain (before/after diff) ---"
comm -23 /tmp/34os-pkg-before.txt /tmp/34os-pkg-after.txt || true
echo "--- packages added vs before (runtime libs only) ---"
comm -13 /tmp/34os-pkg-before.txt /tmp/34os-pkg-after.txt || true
if in_chroot ldd /usr/local/bin/34os-wm | grep -q "not found"; then
  echo "ERROR: 34os-wm has unresolved libraries after the toolchain purge" >&2
  in_chroot ldd /usr/local/bin/34os-wm >&2 || true
  exit 1
fi
if in_chroot ldd /usr/local/bin/34os-bsod | grep -q "not found"; then
  echo "ERROR: 34os-bsod has unresolved libraries after the toolchain purge" >&2
  in_chroot ldd /usr/local/bin/34os-bsod >&2 || true
  exit 1
fi

# locale: Japanese only
echo "ja_JP.UTF-8 UTF-8" | sudo tee "$ROOTFS/etc/locale.gen" >/dev/null
in_chroot locale-gen ja_JP.UTF-8
echo "LANG=ja_JP.UTF-8" | sudo tee "$ROOTFS/etc/default/locale" >/dev/null

# live user: created at build time (this image has no live-config, so nothing
# would create the account at boot and the getty login could never succeed).
# Login: user / live. Sudo is passwordless.
in_chroot useradd -m -s /bin/bash user
in_chroot usermod -aG video,input,sudo,audio user
# NOTE: sudo group is required, not just the sudoers file: the polkit rule
# in 49-34os-network.rules checks subject.isInGroup("sudo").
echo "user:live" | in_chroot chpasswd
echo "user ALL=(ALL) NOPASSWD:ALL" | sudo tee "$ROOTFS/etc/sudoers.d/34os" >/dev/null
sudo chmod 440 "$ROOTFS/etc/sudoers.d/34os"

# --- v1: custom commands (GUI ones activate when the v2 GUI pack is present) ---
sudo tee "$ROOTFS/usr/local/bin/help" >/dev/null <<'EOS'
#!/bin/bash
cat <<'EOT'
34OS で使えるコマンド
  ls / cat / man / nano    見る・読む・編集する
  mkdir / rm / mv / cp     ファイル操作
  grep                     文字列を探す
  sudo / apt               管理・ソフトの追加
  browser                  ブラウザを開く
  img <ファイル>           画像を表示する
  play <ファイル>          動画を再生する
  gogui                    GUI を起動する（標準はAstro）
  gogui fluxbox            FluxboxでGUIを起動する
  gocli                    CLI に戻る
  install34                ディスクにインストールする
  help                     この一覧
EOT
# v2.1f: credit easter egg (decided 2026-11-25). v2.1g fix: the
# name check is only run, never printed as text (in v2.1f the raw
# shell fragment leaked into the output on real hardware).
echo
echo 'Created By Hakuho + N3 + Muse'
echo 'Special Thanks to:'
if [ "$USER" = "user" ]; then echo "you"; else echo "$USER"; fi
EOS

sudo tee "$ROOTFS/usr/local/bin/gogui" >/dev/null <<'EOS'
#!/bin/bash
# v2.1k: Astro is the standard desktop. "gogui fluxbox" selects the
# Fluxbox fallback session via the ~/.34os-fluxbox flag; plain
# "gogui" (or "gogui astro") clears the flag and starts Astro.
case "${1:-}" in
  fluxbox) touch "$HOME/.34os-fluxbox" ;;
  astro|"") rm -f "$HOME/.34os-fluxbox" ;;
  *) echo "使い方: gogui [astro|fluxbox]"; exit 1 ;;
esac
if [ -x /usr/bin/startx ] && { [ -x /usr/local/bin/34os-wm ] || [ -x /usr/bin/fluxbox ]; }; then
  # The CLI front PATH hides helper commands (tty, expr, xauth, ...) that
  # startx and the X session scripts call by bare name. The GUI session
  # runs with the standard PATH; the CLI keeps the curated one.
  export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
  exec /usr/bin/startx
fi
echo "GUIは、この環境にインストールされていません。34OS v2以降で使えるようになります。"
EOS

sudo tee "$ROOTFS/usr/local/bin/gocli" >/dev/null <<'EOS'
#!/bin/bash
if [ -n "${DISPLAY:-}" ]; then
  echo "CLI操作に切り替えました。"
  # Tell .xinitrc this WM exit is intentional, not a crash
  # (Fluxbox exits non-zero on SIGTERM, like a crash would).
  touch /tmp/34os-session-exit-intentional
  /usr/bin/pkill -x 34os-wm || /usr/bin/pkill -x fluxbox || true
else
  echo "いまはCLIです。"
fi
EOS

sudo tee "$ROOTFS/usr/local/bin/browser" >/dev/null <<'EOS'
#!/bin/bash
# From the CLI there is no display for Firefox to open on, so
# start the GUI session instead and let .xinitrc launch the
# browser once the desktop is up (marker file with arguments).
if [ -z "${DISPLAY:-}" ]; then
  if [ -x /usr/local/bin/gogui ] && [ -x /usr/local/bin/34os-wm ]; then
    echo "GUIを起動してブラウザを開きます。"
    printf '%s\n' "$@" > "$HOME/.34os-autostart-browser"
    exec /usr/local/bin/gogui
  fi
  echo "ブラウザはGUIで使えます。gogui でGUIに入ってから browser を実行してください。"
  exit 1
fi
for b in firefox chromium chromium-browser google-chrome; do
  if [ -x "/usr/bin/$b" ]; then
    if [ -x /usr/bin/apulse ]; then exec /usr/bin/apulse "/usr/bin/$b" "$@"; fi
    exec "/usr/bin/$b" "$@"
  fi
done
echo "ブラウザ（Firefox）は、この環境にインストールされていません。34OS v2以降で使えるようになります。"
EOS

sudo tee "$ROOTFS/usr/local/bin/img" >/dev/null <<'EOS'
#!/bin/bash
if [ -x /usr/bin/feh ]; then exec /usr/bin/feh "$@"; fi
echo "画像ビューアー（feh）は、この環境にインストールされていません。34OS v2以降で使えるようになります。"
EOS

sudo tee "$ROOTFS/usr/local/bin/play" >/dev/null <<'EOS'
#!/bin/bash
if [ -x /usr/bin/mpv ]; then exec /usr/bin/mpv "$@"; fi
echo "動画ビューアー（mpv）は、この環境にインストールされていません。34OS v2以降で使えるようになります。"
EOS

# v1.2: installer (install34) - installs the live system to disk
sudo tee "$ROOTFS/usr/local/bin/install34" >/dev/null <<'EOS34'
#!/bin/bash
# install34 - 34OS installer: installs the running live system to a disk.
# Modes: wipe (whole disk) / dual boot (install into free space).
# Forms: both (CLI+GUI) / cli only (GUI removed) / gui only (CLI
# experience removed; system base commands stay, see apply_form).
# UI: dialog (arrow keys + Enter), Debian-installer style.
# whiptail was tried first but newt/slang mangles Japanese wide
# characters on fbterm (QEMU screenshot 2026-12-17); dialog's
# ncursesw handles them. whiptail remains as a fallback.
# The install logic is unchanged from the plain-text version; only
# the input/output layer was swapped to whiptail (v2.1l).
set -u

LOG=/tmp/install34.log
: >>"$LOG" 2>/dev/null || LOG=/dev/null
log() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" >>"$LOG" 2>/dev/null || true; }
say() { printf '%s\n' "$*"; log "$*"; }

# 34チャコール/34ゴールドの骨格: 黒背景・白文字・黄ハイライト。
# whiptail (newt) は色名指定なので厳密な #343434/#D9A834 は出せない。
export NEWT_COLORS='
root=white,black
window=white,black
border=yellow,black
title=yellow,black
button=black,yellow
actbutton=black,yellow
compactbutton=white,black
checkbox=white,black
actcheckbox=black,yellow
entry=white,black
label=white,black
listbox=white,black
actlistbox=black,yellow
textbox=white,black
acttextbox=black,yellow
helpline=yellow,black
roottext=yellow,black
emptyscale=white,black
fullscale=black,yellow
disentry=gray,black
'
TITLE="34OS インストーラー"
export LANG=ja_JP.UTF-8 LC_ALL=ja_JP.UTF-8
# dialog colours: black background, white text, yellow highlight
# (34チャコール/34ゴールドの骨格; dialog uses colour names too).
DIALOGRC_FILE=/tmp/install34-dialogrc
cat > "$DIALOGRC_FILE" <<'EOFRC'
use_shadow = OFF
use_colors = ON
screen_color = (WHITE,BLACK,OFF)
dialog_color = (WHITE,BLACK,OFF)
title_color = (YELLOW,BLACK,ON)
border_color = (YELLOW,BLACK,OFF)
button_active_color = (BLACK,YELLOW,ON)
button_inactive_color = (WHITE,BLACK,OFF)
button_key_active_color = (BLACK,YELLOW,ON)
button_key_inactive_color = (YELLOW,BLACK,OFF)
button_label_active_color = (BLACK,YELLOW,ON)
button_label_inactive_color = (WHITE,BLACK,OFF)
inputbox_color = (WHITE,BLACK,OFF)
inputbox_border_color = (YELLOW,BLACK,OFF)
searchbox_color = (WHITE,BLACK,OFF)
searchbox_title_color = (YELLOW,BLACK,ON)
searchbox_border_color = (YELLOW,BLACK,OFF)
position_indicator_color = (YELLOW,BLACK,ON)
menubox_color = (WHITE,BLACK,OFF)
menubox_border_color = (YELLOW,BLACK,OFF)
item_color = (WHITE,BLACK,OFF)
item_selected_color = (BLACK,YELLOW,ON)
tag_color = (YELLOW,BLACK,OFF)
tag_selected_color = (BLACK,YELLOW,ON)
tag_key_color = (YELLOW,BLACK,OFF)
tag_key_selected_color = (BLACK,YELLOW,ON)
check_color = (WHITE,BLACK,OFF)
check_selected_color = (BLACK,YELLOW,ON)
uarrow_color = (YELLOW,BLACK,ON)
darrow_color = (YELLOW,BLACK,ON)
itemhelp_color = (WHITE,BLACK,OFF)
form_active_text_color = (BLACK,YELLOW,ON)
form_text_color = (WHITE,BLACK,OFF)
form_item_readonly_color = (YELLOW,BLACK,OFF)
gauge_color = (YELLOW,BLACK,ON)
EOFRC
export DIALOGRC="$DIALOGRC_FILE"
WT=""
command -v dialog >/dev/null 2>&1 && WT=dialog
[ -z "$WT" ] && command -v whiptail >/dev/null 2>&1 && WT=whiptail

# whiptail helpers. Result goes to stdout of the helper; the UI is
# drawn on stderr-swapped fd in the usual whiptail idiom.
# Cancel/ESC returns non-zero.
wt_msg() { # $1=text
  if [ -n "$WT" ]; then
    "$WT" --title "$TITLE" --msgbox "$1" 20 76
  else
    say "$1"; printf 'Enterで続行: '; read -r _ || true
  fi
}
wt_info() { # $1=text ; non-blocking progress note
  if [ -n "$WT" ]; then
    "$WT" --title "$TITLE" --infobox "$1" 8 76
  else
    say "$1"
  fi
}
wt_yesno() { # $1=text $2=yes-label $3=no-label ; rc 0=yes
  if [ "$WT" = dialog ]; then
    dialog --title "$TITLE" --yes-label "$2" --no-label "$3" \
      --yesno "$1" 20 76
  elif [ -n "$WT" ]; then
    whiptail --title "$TITLE" --yes-button "$2" --no-button "$3" \
      --yesno "$1" 20 76
  else
    say "$1"; printf '%s なら yes と入力: ' "$2"; read -r _a || return 1
    [ "$_a" = "yes" ]
  fi
}
wt_input() { # $1=prompt $2=initial ; prints value
  if [ -n "$WT" ]; then
    "$WT" --title "$TITLE" --inputbox "$1" 12 76 "$2" 3>&1 1>&2 2>&3
  else
    printf '%s [%s]: ' "$1" "$2" >&2; read -r _v || return 1
    [ -z "$_v" ] && _v="$2"; printf '%s' "$_v"
  fi
}
wt_password() { # $1=prompt ; prints value
  if [ -n "$WT" ]; then
    "$WT" --title "$TITLE" --passwordbox "$1" 12 76 3>&1 1>&2 2>&3
  else
    printf '%s: ' "$1" >&2; read -rs _v; printf '\n' >&2; printf '%s' "$_v"
  fi
}
# wt_menu "prompt" tag1 "label1" tag2 "label2" ... ; prints chosen tag
wt_menu() {
  _prompt="$1"; shift
  if [ -n "$WT" ]; then
    "$WT" --title "$TITLE" --menu "$_prompt" 22 76 10 "$@" 3>&1 1>&2 2>&3
  else
    say "$_prompt" >&2
    _i=1; _tags=""
    while [ $# -ge 2 ]; do
      printf '  %d) %s\n' "$_i" "$2" >&2; _tags="$_tags $1"; shift 2; _i=$((_i+1))
    done
    printf '番号: ' >&2; read -r _n || return 1
    case "$_n" in ''|*[!0-9]*) return 1 ;; esac
    # shellcheck disable=SC2086
    set -- $_tags
    [ "$_n" -ge 1 ] && [ "$_n" -le $# ] || return 1
    eval "printf '%s' \"\${$_n}\""
  fi
}

die() {
  log "エラー: $*"
  wt_msg "エラー: $*

ログ: $LOG
中途半端な状態で止まっている場合は、もう一度 install34 を実行し直せます（全消去モードは最初からやり直せます）。"
  exit 1
}
diecode() {
  log "エラー [$1]: $2"
  wt_msg "エラー [$1]: $2

ログ: $LOG
中途半端な状態で止まっている場合は、もう一度 install34 を実行し直せます（全消去モードは最初からやり直せます）。"
  exit 1
}
abort() { # user chose to stop; not an error
  log "中止: $*"
  wt_msg "$*"
  exit 1
}

# Japanese wide characters mangle in dialog/whiptail on fbterm
# (tty1), but render correctly in sakura. When started from a tty
# with no X session, relaunch inside X + sakura; the TUI itself is
# unchanged. INSTALL34_TTY=1 forces the plain tty UI.
if [ -z "${DISPLAY:-}" ] && [ -z "${INSTALL34_GUI:-}" ] && [ -z "${INSTALL34_TTY:-}" ] \
   && [ -x /usr/bin/startx ] && [ -x /usr/bin/sakura ]; then
  export INSTALL34_GUI=1
  exec /usr/bin/startx /usr/bin/sakura -e /usr/local/bin/install34 -- :1 vt8 -nolisten tcp
fi

[ "$(id -u)" -eq 0 ] || diecode NO_PERMISSION "この操作を実行するために必要な権限がありません。コマンド実行時、先頭に「sudo」を入力してから実行してください"

# --- find the live medium (source squashfs) ---
SQFS=""
for p in /run/live/medium/casper/filesystem.squashfs \
         /lib/live/mount/medium/casper/filesystem.squashfs \
         /cdrom/casper/filesystem.squashfs; do
  [ -f "$p" ] && SQFS="$p" && break
done
[ -n "$SQFS" ] || diecode NOT_FOUND_COPY_SOURCE "コピー元が見つかりません。ライブ環境で実行されているかを確かめて、やり直してください"
MEDIUM_MNT=$(dirname "$(dirname "$SQFS")")
MEDIUM_SRC=$(findmnt -no SOURCE "$MEDIUM_MNT" 2>/dev/null | head -1)
MEDIUM_DISK=$(lsblk -no PKNAME "$MEDIUM_SRC" 2>/dev/null | head -1)
[ -z "$MEDIUM_DISK" ] && [ -n "$MEDIUM_SRC" ] && MEDIUM_DISK=$(basename "$MEDIUM_SRC")
log "install34 start: SQFS=$SQFS MEDIUM_DISK=${MEDIUM_DISK:-?}"

part_path() { # $1=disk name (sda/nvme0n1), $2=partition number
  case "$1" in
    nvme*|mmcblk*) echo "/dev/$1p$2" ;;
    *) echo "/dev/$1$2" ;;
  esac
}

# One-line summary of a disk's current contents, shown BEFORE the
# disk is chosen so similar-sized disks can be told apart.
disk_summary() { # $1=disk name
  _parts=$(lsblk -lnpo NAME,FSTYPE "/dev/$1" 2>/dev/null | tail -n +2 | awk '$2!=""{n++} END{print n+0}')
  _os=$(printf '%s\n' "$OS_PROBER_OUT" | grep "^/dev/$1" | head -1 | cut -d: -f2)
  if [ -n "$_os" ]; then
    printf 'パーティション%s個 / 検出OS: %s' "$_parts" "$_os"
  elif [ "$_parts" -gt 0 ]; then
    printf 'パーティション%s個' "$_parts"
  else
    printf '空（パーティションなし）'
  fi
}

show_disk_state() { # prints text (for msgbox / log)
  printf -- '--- 現在の %s の中身 ---\n' "$DISK"
  lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK" 2>/dev/null || true
  FOUND=$(printf '%s\n' "$OS_PROBER_OUT" | grep "^$DISK" || true)
  [ -n "$FOUND" ] && { printf '検出された OS:\n%s\n' "$FOUND"; }
}

# --- choose target disk ---
wt_info "ディスクを確認しています。少し待ってください。"
OS_PROBER_OUT=""
command -v os-prober >/dev/null 2>&1 && OS_PROBER_OUT=$(timeout 15 os-prober 2>/dev/null || true)
mapfile -t ALL_DISKS < <(lsblk -dno NAME,TYPE | awk '$2=="disk"{print $1}')
MENU_ARGS=()
DISK_COUNT=0
for d in "${ALL_DISKS[@]}"; do
  [ "$d" = "$MEDIUM_DISK" ] && continue
  case "$d" in loop*|ram*|fd*) continue ;; esac
  DISK_COUNT=$((DISK_COUNT+1))
  _info=$(lsblk -dno SIZE,MODEL "/dev/$d" | sed 's/  */ /g; s/^ //; s/ $//')
  MENU_ARGS+=("$d" "/dev/$d  $_info  [$(disk_summary "$d")]")
done
[ "$DISK_COUNT" -gt 0 ] || diecode AVAILABLE_INSTALL_DISK_NOT_FOUND "インストールできるディスクがありません。"
DISK_NAME=$(wt_menu "インストール先のディスクを選んでください。
ライブメディア自身は一覧に出ません。上下キーで選び、Enterで決定します。" "${MENU_ARGS[@]}") \
  || abort "中止しました。"
[ -n "$DISK_NAME" ] || abort "中止しました。"
DISK="/dev/$DISK_NAME"
DISK_BYTES=$(lsblk -bdno SIZE "$DISK")
log "target disk: $DISK ($DISK_BYTES bytes)"

# --- choose mode ---
MODE=$(wt_menu "対象: $DISK （約 $((DISK_BYTES/1024/1024/1024))GB）

インストールのモードを選んでください。" \
  1 "全消去: ディスク内を全て消去してインストール（中身は全部消えます）" \
  2 "デュアルブート: 既存のパーティションに触らず空き領域に入れる") \
  || abort "中止しました。"
[ "$MODE" = "1" ] || [ "$MODE" = "2" ] || abort "中止しました。"

# --- choose form (CLI/GUI) ---
FORM=$(wt_menu "インストールする形態を選んでください。

通常: CLIとGUIの両方が使えます。
CLIのみ: GUI（X・Astro・Fluxbox・GUIアプリ）を削除し、文字だけの画面で使います。
GUIのみ: ターミナルとCLIログインを削除し、起動したらGUIのログイン画面が出ます（自動ログインは次で選べます）。" \
  both "通常（CLI＋GUI）" \
  cli  "CLIのみ（GUIを削除）" \
  gui  "GUIのみ（CLIを削除）") \
  || abort "中止しました。"
case "$FORM" in both|cli|gui) ;; *) abort "中止しました。" ;; esac
log "mode=$MODE form=$FORM"
DEFAULT_SCREEN=cli
if [ "$FORM" = "both" ]; then
  DEFAULT_SCREEN=$(wt_menu "ログイン後に最初に表示する画面を選んでください。

CLI: 文字だけの画面で始まります。gogui でGUIに入れます。
GUI: ログインしたら自動でデスクトップが開きます。
あとで設定アプリから変更できます。" \
    cli "CLI（文字の画面）" \
    gui "GUI（デスクトップ）") \
    || abort "中止しました。"
  log "default screen=$DEFAULT_SCREEN"
fi

UEFI=0; [ -d /sys/firmware/efi ] && UEFI=1
TGT=/mnt/34os-target
ESP_PART=""; ROOT_PART=""

# GUI-only login style: greeter (ID/PW) or autologin.
GUI_AUTOLOGIN=0
if [ "$FORM" = "gui" ]; then
  LOGIN_STYLE=$(wt_menu "GUIのみ形態のログイン方法を選んでください。

ログイン画面: 起動画面のあと、ユーザー名とパスワードを入力する画面が出ます。
自動ログイン: パスワードなしで、そのままデスクトップに入ります。" \
    greeter "ログイン画面（ユーザー名・パスワード入力）" \
    auto    "自動ログイン（パスワードなし）") \
    || abort "中止しました。"
  if [ "$LOGIN_STYLE" = "auto" ]; then
    wt_yesno "自動ログインを選びました。

電源を入れた人は誰でも、パスワードなしでデスクトップに入れます。
本当に自動ログインにしますか？" "自動ログインにする" "やめる" \
      || abort "中止しました。もう一度 install34 を実行してください。"
    GUI_AUTOLOGIN=1
  fi
  log "gui login style: $LOGIN_STYLE autologin=$GUI_AUTOLOGIN"
fi

if [ "$MODE" = "1" ]; then
  # ============ WIPE ============
  [ "$DISK_BYTES" -ge 8589934592 ] || die "ディスクが小さすぎます（8GB 以上が必要です）"
  STATE=$(show_disk_state)
  log "$STATE"
  wt_yesno "警告: $DISK の中身のすべてが削除されます。
この操作は元には戻せません。

$STATE

本当に消去してよろしいですか？" "消去する" "やめる" \
    || abort "中止しました。"
  A2=$(wt_input "本当に？
確認のため、対象のディスク名（$DISK_NAME）を入力してください" "") \
    || abort "中止しました。"
  [ "$A2" = "$DISK_NAME" ] || diecode MISMATCH_DISKNAME "ディスク名が一致しません。中止しました。"
  A3=$(wt_input "最終確認です。
本当に消す場合は DELETE と入力してください。
消したデータは元には戻りません。こうかいしませんね？" "") \
    || abort "中止しました。"
  [ "$A3" = "DELETE" ] || abort "中止しました。"

  log "wipe: partitioning $DISK uefi=$UEFI"
  if [ "$UEFI" -eq 1 ]; then
    parted -s "$DISK" mklabel gpt >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
    parted -s "$DISK" mkpart ESP fat32 1MiB 513MiB >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
    parted -s "$DISK" set 1 esp on || true
    parted -s "$DISK" mkpart root ext4 513MiB 100% >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
    ESP_PART=$(part_path "$DISK_NAME" 1); ROOT_PART=$(part_path "$DISK_NAME" 2)
  else
    parted -s "$DISK" mklabel msdos >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
    parted -s "$DISK" mkpart primary ext4 1MiB 100% >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
    parted -s "$DISK" set 1 boot on || true
    ROOT_PART=$(part_path "$DISK_NAME" 1)
  fi
  partprobe "$DISK" 2>/dev/null || true; udevadm settle || true
  [ -n "$ESP_PART" ] && { mkfs.vfat -F 32 "$ESP_PART" >>"$LOG" 2>&1 || diecode ESP_FORMAT_FAILED "ESP のフォーマットに失敗しました"; }
  mkfs.ext4 -F "$ROOT_PART" >>"$LOG" 2>&1 || diecode FORMAT_FAILED "フォーマットに失敗しました"
else
  # ============ DUAL BOOT ============
  STATE=$(show_disk_state)
  log "$STATE"
  FREE_LINE=$(parted -sm "$DISK" unit MiB print free 2>/dev/null | awk -F: '$5=="free;"{gsub(/MiB/,"",$2); gsub(/MiB/,"",$3); gsub(/MiB/,"",$4); print $4, $2, $3}' | sort -rn | head -1)
  [ -n "$FREE_LINE" ] || diecode NOT_FOUND_SPACE "空き領域が見つかりません。先に既存OS側で領域を空けてください"
  FREE_SIZE=$(printf '%s' "$FREE_LINE" | awk '{printf "%d", $1}')
  FREE_START=$(printf '%s' "$FREE_LINE" | awk '{printf "%d", $2}')
  FREE_END=$(printf '%s' "$FREE_LINE" | awk '{printf "%d", $3}')
  NEED=10240; [ "$UEFI" -eq 1 ] && NEED=10752
  [ "$FREE_SIZE" -ge "$NEED" ] || diecode NOT_ENOUGH_SPACE "空き領域が足りません（${FREE_SIZE}MiBしかありません。10GB以上空けてください）"
  wt_yesno "空き領域 ${FREE_SIZE}MiB（${FREE_START}MiB 〜 ${FREE_END}MiB）に 34OS を入れます。
既存のパーティションは変更しません。

$STATE

実行しますか？" "実行する" "やめる" \
    || abort "中止しました。"
  A2=$(wt_input "確認のため、対象のディスク名（$DISK_NAME）を入力してください" "") \
    || abort "中止しました。"
  [ "$A2" = "$DISK_NAME" ] || diecode MISMATCH_DISKNAME "ディスク名が一致しません。中止しました。"

  log "dual: free ${FREE_SIZE}MiB at ${FREE_START}-${FREE_END} uefi=$UEFI"
  BEFORE=$(lsblk -lnpo NAME "$DISK" | tail -n +2 | sort)
  ROOT_START=$FREE_START
  if [ "$UEFI" -eq 1 ]; then
    ESP_NUM=$(parted -s "$DISK" print 2>/dev/null | awk '/esp/{print $1; exit}')
    case "$ESP_NUM" in ''|*[!0-9]*) ESP_NUM="" ;; esac
    if [ -n "$ESP_NUM" ]; then
      ESP_PART=$(part_path "$DISK_NAME" "$ESP_NUM")
      log "dual: share existing ESP $ESP_PART"
    else
      parted -s "$DISK" unit MiB mkpart ESP fat32 "${FREE_START}MiB" "$((FREE_START+512))MiB" >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
      NEWEST=$(comm -13 <(printf '%s\n' "$BEFORE") <(lsblk -lnpo NAME "$DISK" | tail -n +2 | sort) | head -1)
      ESP_PART="$NEWEST"
      ESP_N=$(basename "$ESP_PART" | grep -o '[0-9]*$')
      parted -s "$DISK" set "$ESP_N" esp on || true
      partprobe "$DISK" 2>/dev/null || true; udevadm settle || true
      mkfs.vfat -F 32 "$ESP_PART" >>"$LOG" 2>&1 || diecode ESP_FORMAT_FAILED "ESP のフォーマットに失敗しました"
      BEFORE=$(lsblk -lnpo NAME "$DISK" | tail -n +2 | sort)
      ROOT_START=$((FREE_START+512))
    fi
  fi
  END_ARG="${FREE_END}MiB"
  DISK_MIB=$((DISK_BYTES/1024/1024))
  [ "$FREE_END" -ge $((DISK_MIB-1)) ] && END_ARG="100%"
  parted -s "$DISK" unit MiB mkpart primary ext4 "${ROOT_START}MiB" "$END_ARG" >>"$LOG" 2>&1 || diecode CREATE_PARTITION_FAILED "パーティション作成に失敗しました"
  partprobe "$DISK" 2>/dev/null || true; udevadm settle || true
  ROOT_PART=$(comm -13 <(printf '%s\n' "$BEFORE") <(lsblk -lnpo NAME "$DISK" | tail -n +2 | sort) | head -1)
  [ -n "$ROOT_PART" ] || diecode PARTITION_SPECIFY_FAILED "作成したパーティションを特定できませんでした"
  mkfs.ext4 -F "$ROOT_PART" >>"$LOG" 2>&1 || diecode FORMAT_FAILED "フォーマットに失敗しました"
fi
log "root part: $ROOT_PART esp: ${ESP_PART:-none}"

# --- account / hostname ---
while :; do
  NEWUSER=$(wt_input "インストール後のユーザー名を入力してください。
英小文字で始めてください。live用の user は使えません。" "") \
    || abort "中止しました。"
  case "$NEWUSER" in
    user|root) wt_msg "その名前は使えません。" ;;
    [a-z]*) case "$NEWUSER" in *[!a-z0-9_-]*) wt_msg "使えるのは英小文字・数字・- _ です。" ;; *) break ;; esac ;;
    *) wt_msg "英小文字で始めてください。" ;;
  esac
done
while :; do
  NEWPASS=$(wt_password "パスワードを入力してください。") || abort "中止しました。"
  [ -n "$NEWPASS" ] || { wt_msg "パスワードを入力してください。"; continue; }
  NEWPASS2=$(wt_password "パスワード（確認）を入力してください。") || abort "中止しました。"
  [ "$NEWPASS" = "$NEWPASS2" ] && break
  wt_msg "パスワードが一致しません。もう一度入力してください。"
done
NEWHOST=$(wt_input "ホスト名を入力してください。" "34os") || abort "中止しました。"
[ -z "$NEWHOST" ] && NEWHOST=34os
case "$NEWHOST" in *[!a-z0-9-]*) wt_msg "ホスト名に使用できない文字があります。自動でホスト名は 34os になります。"; NEWHOST=34os ;; esac
log "user=$NEWUSER host=$NEWHOST"

# --- copy the system ---
mkdir -p "$TGT"
mount "$ROOT_PART" "$TGT" || diecode MOUNT_FAILED "マウントに失敗しました"
cleanup_mounts() {
  umount "$TGT/boot/efi" 2>/dev/null || true
  umount "$TGT/sys" "$TGT/proc" "$TGT/dev/pts" "$TGT/dev" 2>/dev/null || true
  umount "$TGT" 2>/dev/null || true
}
trap cleanup_mounts EXIT
if [ -n "$ESP_PART" ]; then
  mkdir -p "$TGT/boot/efi"
  mount "$ESP_PART" "$TGT/boot/efi" || diecode ESP_MOUNT_FAILED "ESP のマウントに失敗しました"
fi

# Progress: unsquashfs -stat gives the file count; count extracted
# files against it and feed whiptail --gauge. The extraction itself
# runs in the background writing to the log.
TOTAL_FILES=$(unsquashfs -stat "$SQFS" 2>/dev/null | awk '/^Number of files/{print $4}')
case "$TOTAL_FILES" in ''|*[!0-9]*) TOTAL_FILES=0 ;; esac
log "copy: unsquashfs total files=$TOTAL_FILES"
unsquashfs -f -d "$TGT" "$SQFS" >>"$LOG" 2>&1 &
COPY_PID=$!
if [ -n "$WT" ] && [ "$TOTAL_FILES" -gt 0 ]; then
  {
    while kill -0 "$COPY_PID" 2>/dev/null; do
      DONE_FILES=$(find "$TGT" -type f 2>/dev/null | wc -l)
      PCT=$((DONE_FILES * 100 / TOTAL_FILES))
      [ "$PCT" -gt 99 ] && PCT=99
      printf '%s\n' "$PCT"
      sleep 15
    done
    printf '100\n'
  } | "$WT" --title "$TITLE" --gauge "システムをコピーしています（数分かかります）..." 10 76 0
else
  say "システムをコピーしています（数分かかります）..."
fi
wait "$COPY_PID" || diecode COPY_FAILED "コピーに失敗しました"
log "copy done"

rm -f "$TGT/etc/apt/apt.conf.d/99build-proxy"
printf '# managed by the system\nnameserver 8.8.8.8\n' > "$TGT/etc/resolv.conf"
rm -f "$TGT/etc/sudoers.d/34os"

KVER=$(uname -r)
CASPER_DIR=$(dirname "$SQFS")
[ -f "$CASPER_DIR/vmlinuz" ] || diecode NOT_FOUND_KERNEL_ON_LIVEMEDIA "ライブメディアに kernel が見つかりません"
cp "$CASPER_DIR/vmlinuz" "$TGT/boot/vmlinuz-$KVER" || diecode KERNEL_COPY_FAILED "kernel のコピーに失敗しました"
cp "$CASPER_DIR/initrd.img" "$TGT/boot/initrd.img-$KVER" || diecode INITRD_COPY_FAILED "initrd のコピーに失敗しました"

ROOT_UUID=$(blkid -s UUID -o value "$ROOT_PART")
{
  echo "UUID=$ROOT_UUID / ext4 defaults 0 1"
  if [ -n "$ESP_PART" ]; then
    ESP_UUID=$(blkid -s UUID -o value "$ESP_PART")
    echo "UUID=$ESP_UUID /boot/efi vfat umask=0077 0 1"
  fi
} > "$TGT/etc/fstab"
echo "$NEWHOST" > "$TGT/etc/hostname"
sed -i "s/^127\.0\.1\.1.*/127.0.1.1 $NEWHOST/" "$TGT/etc/hosts"

# --- configure inside the target ---
mount --bind /dev "$TGT/dev"; mount --bind /dev/pts "$TGT/dev/pts"
mount -t proc proc "$TGT/proc"; mount -t sysfs sys "$TGT/sys"
printf '#!/bin/sh\nexit 101\n' > "$TGT/usr/sbin/policy-rc.d"; chmod +x "$TGT/usr/sbin/policy-rc.d"

chroot "$TGT" apt-get purge -y live-boot live-boot-initramfs-tools live-tools >>"$LOG" 2>&1 || true
chroot "$TGT" userdel -r user >>"$LOG" 2>&1 || true
chroot "$TGT" useradd -m -s /bin/bash -G sudo,video,input "$NEWUSER" >>"$LOG" 2>&1 || diecode USER_CREATE_FAILED "ユーザー作成に失敗しました"
printf '%s:%s\n' "$NEWUSER" "$NEWPASS" | chroot "$TGT" chpasswd || diecode PASSWORD_SET_FAILED "パスワード設定に失敗しました"
printf '%s\n' "$DEFAULT_SCREEN" > "$TGT/home/$NEWUSER/.34os-default-screen"
chroot "$TGT" chown "$NEWUSER:$NEWUSER" "/home/$NEWUSER/.34os-default-screen" >>"$LOG" 2>&1 || true

# --- apply the chosen form (CLI only / GUI only) ---
# Everything below touches only the install target ($TGT), never the
# running live system.
apply_form_cli() {
  log "form cli: purging GUI packages"
  # X server, WMs, GUI apps, Japanese GUI input, GUI tray/network
  # applets. Kept on purpose: fbterm (Japanese console), NetworkManager
  # core + wpasupplicant (CLI networking), alsa-utils, plymouth (boot
  # splash also serves the CLI form; removing it risks the initramfs).
  chroot "$TGT" apt-get purge -y \
    xserver-xorg-core xserver-xorg-legacy xserver-xorg-input-libinput \
    xserver-xorg-video-fbdev xserver-xorg-video-vesa \
    xinit x11-xserver-utils x11-apps x11-utils \
    fluxbox sakura pcmanfm galculator \
    fcitx5 fcitx5-mozc \
    network-manager-gnome policykit-1-gnome \
    volumeicon-alsa cbatticon feh mpv scrot firefox gxmessage \
    apulse librsvg2-common fonts-morisawa-bizud-gothic \
    >>"$LOG" 2>&1 || log "form cli: purge returned non-zero (see log)"
  chroot "$TGT" apt-get autoremove --purge -y >>"$LOG" 2>&1 || true
  rm -f "$TGT/usr/local/bin/34os-wm" "$TGT/usr/local/bin/34os-bsod" \
        "$TGT/usr/local/bin/34os-settings" "$TGT/usr/local/bin/34os-typewriter" \
        "$TGT/usr/local/bin/gogui" "$TGT/usr/local/bin/browser" \
        "$TGT/usr/local/bin/img" "$TGT/usr/local/bin/play" \
        "$TGT/usr/local/bin/34os-notice-watch" "$TGT/usr/local/bin/34os-genmenu"
  rm -rf "$TGT/usr/share/34os/icons" "$TGT/usr/share/34os/wallpapers" \
         "$TGT/etc/skel/.fluxbox" "$TGT/home/$NEWUSER/.fluxbox" \
         "$TGT/etc/skel/Desktop" "$TGT/home/$NEWUSER/Desktop"
  rm -f "$TGT/etc/skel/.xinitrc" "$TGT/home/$NEWUSER/.xinitrc"
  log "form cli: done"
}

apply_form_gui() {
  log "form gui: removing CLI experience, autologin=$GUI_AUTOLOGIN"
  # Interpretation (safety first): the system base CLI (bash,
  # coreutils, apt, systemd tools) is NOT removed - the OS would
  # break. What is removed is the user-facing CLI experience:
  # the terminal app, the help/gocli commands, and every tty login.
  # Boot goes splash -> GUI login screen (34os-greeter) -> desktop.
  chroot "$TGT" apt-get purge -y sakura >>"$LOG" 2>&1 || true
  chroot "$TGT" apt-get autoremove --purge -y >>"$LOG" 2>&1 || true
  rm -f "$TGT/usr/local/bin/gocli" "$TGT/usr/local/bin/help"
  # No dead terminal launcher on the desktop either (Astro hides
  # its own terminal/installer icons when sakura is absent; the
  # .desktop copies are what PCManFM/Fluxbox would show).
  rm -f "$TGT/etc/skel/Desktop/sakura.desktop" \
        "$TGT/home/$NEWUSER/Desktop/sakura.desktop"
  # No tty logins at all; the greeter service owns tty1.
  for n in 1 2 3 4 5 6; do
    chroot "$TGT" systemctl mask "getty@tty$n.service" >>"$LOG" 2>&1 || true
  done
  rm -rf "$TGT/etc/systemd/system/getty@tty1.service.d"
  if [ "$GUI_AUTOLOGIN" -eq 1 ]; then
    printf '%s\n' "$NEWUSER" > "$TGT/etc/34os-gui-autologin"
  else
    rm -f "$TGT/etc/34os-gui-autologin"
  fi
  chroot "$TGT" systemctl enable 34os-greeter.service >>"$LOG" 2>&1 \
    || diecode GREETER_ENABLE_FAILED "GUIログイン画面の有効化に失敗しました"
  # Boot log suppression + splash: quiet/splash with the existing
  # Plymouth 34OS theme, no systemd status lines. Escape hatches:
  # GRUB menu (hold Shift / press Esc at power-on) -> edit the entry
  # and remove "quiet splash", or the recovery-mode entry under
  # "詳細オプション" still gives a root shell.
  if [ -f "$TGT/etc/default/grub" ]; then
    if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' "$TGT/etc/default/grub"; then
      sed -i 's|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3 systemd.show_status=false rd.udev.log_level=3 vt.global_cursor_default=0"|' "$TGT/etc/default/grub"
    else
      echo 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3 systemd.show_status=false rd.udev.log_level=3 vt.global_cursor_default=0"' >> "$TGT/etc/default/grub"
    fi
    # Keep a short GRUB menu window so the escape hatch is reachable.
    if grep -q '^GRUB_TIMEOUT=' "$TGT/etc/default/grub"; then
      sed -i 's|^GRUB_TIMEOUT=.*|GRUB_TIMEOUT=3|' "$TGT/etc/default/grub"
    else
      echo 'GRUB_TIMEOUT=3' >> "$TGT/etc/default/grub"
    fi
  fi
  log "form gui: done"
}

case "$FORM" in
  cli) apply_form_cli ;;
  gui) apply_form_gui ;;
  both) log "form both: nothing removed" ;;
esac

if grep -q '^#GRUB_DISABLE_OS_PROBER' "$TGT/etc/default/grub" 2>/dev/null; then
  sed -i 's/^#GRUB_DISABLE_OS_PROBER=.*/GRUB_DISABLE_OS_PROBER=false/' "$TGT/etc/default/grub"
elif ! grep -q '^GRUB_DISABLE_OS_PROBER' "$TGT/etc/default/grub" 2>/dev/null; then
  echo 'GRUB_DISABLE_OS_PROBER=false' >> "$TGT/etc/default/grub"
fi

log "installing bootloader uefi=$UEFI"
if [ "$UEFI" -eq 1 ]; then
  chroot "$TGT" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=34OS --uefi-secure-boot >>"$LOG" 2>&1 || diecode GRUB_INSTALL_FAILED "GRUB のインストールに失敗しました"
  if [ -f "$TGT/boot/efi/EFI/34OS/shimx64.efi" ]; then
    mkdir -p "$TGT/boot/efi/EFI/BOOT"
    cp "$TGT/boot/efi/EFI/34OS/shimx64.efi" "$TGT/boot/efi/EFI/BOOT/BOOTX64.EFI" || true
    for f in grubx64.efi mmx64.efi grub.cfg; do
      if [ -f "$TGT/boot/efi/EFI/34OS/$f" ]; then
        cp "$TGT/boot/efi/EFI/34OS/$f" "$TGT/boot/efi/EFI/BOOT/$f" || true
      fi
    done
  fi
else
  chroot "$TGT" grub-install --target=i386-pc "$DISK" >>"$LOG" 2>&1 || diecode GRUB_INSTALL_FAILED "GRUB のインストールに失敗しました"
fi
chroot "$TGT" update-initramfs -u >>"$LOG" 2>&1 || diecode INITRAMFS_REGENERATION_FAILED "initramfs の再生成に失敗しました"
chroot "$TGT" update-grub >>"$LOG" 2>&1 || diecode GRUB_SETTING_GENERATION_FAILED "GRUB 設定の生成に失敗しました"
rm -f "$TGT/usr/sbin/policy-rc.d"
cp "$LOG" "$TGT/var/log/install34.log" 2>/dev/null || true

cleanup_mounts
trap - EXIT
sync
log "install complete form=$FORM"
case "$FORM" in
  cli)  FORM_NOTE="形態: CLIのみ（GUIは削除済み）。起動すると文字のログイン画面になります。" ;;
  gui)
    if [ "$GUI_AUTOLOGIN" -eq 1 ]; then
      FORM_NOTE="形態: GUIのみ（自動ログイン）。起動画面のあと、パスワードなしでデスクトップに入ります。"
    else
      FORM_NOTE="形態: GUIのみ。起動画面のあと、ログイン画面でユーザー名とパスワードを入力してください。"
    fi ;;
  *)    FORM_NOTE="形態: 通常（CLI＋GUI）。ログイン後に gogui でGUIが起動します。" ;;
esac
wt_msg "インストール完了

ライブメディアを取り外して、再起動してください。
ログイン: $NEWUSER
パスワード:（設定したパスワード）
$FORM_NOTE

困ったときは再起動時にGRUBメニュー（Shift長押し／Esc）から
「詳細オプション」のリカバリーモードで復旧できます。"
say "=== インストール完了 ==="
say "ライブメディアを取り外して、再起動してください。"
say "ログイン: $NEWUSER パスワード:（設定したパスワード）"
say "$FORM_NOTE"
EOS34

sudo chmod +x "$ROOTFS/usr/local/bin/help" "$ROOTFS/usr/local/bin/gogui" "$ROOTFS/usr/local/bin/gocli" \
  "$ROOTFS/usr/local/bin/browser" "$ROOTFS/usr/local/bin/img" "$ROOTFS/usr/local/bin/play" \
  "$ROOTFS/usr/local/bin/install34"

# --- v1: front-stage PATH control ---
# Front commands are symlinks in /usr/local/34os-front. The live user's PATH
# is limited to the front stage + /usr/local/bin, so system internals stay
# installed but out of sight. Root keeps the full PATH.
FRONT_CMDS="ls clear cat nano sudo apt tar mkdir rm mv cp grep less dircolors lesspipe basename dirname iconv col tbl nroff groff grotty eqn pic gzip groups touch whoami"
sudo mkdir -p "$ROOTFS/usr/local/34os-front"
for c in $FRONT_CMDS; do
  for d in usr/bin bin usr/sbin sbin; do
    if [ -e "$ROOTFS/$d/$c" ]; then sudo ln -sf "/$d/$c" "$ROOTFS/usr/local/34os-front/$c"; break; fi
  done
done
# apt-installed commands join the front stage automatically:
# snapshot every build-time binary as the hidden baseline, then
# an apt DPkg::Post-Invoke hook links anything new that appears.
sudo mkdir -p "$ROOTFS/usr/local/share/34os"
for d in usr/bin bin usr/sbin sbin; do
  for f in "$ROOTFS/$d"/*; do
    [ -x "$f" ] && [ ! -d "$f" ] && echo "/$d/${f##*/}"
  done
done | sudo tee "$ROOTFS/usr/local/share/34os/front-baseline" >/dev/null
sudo cp ./v21/front-sync.sh "$ROOTFS/usr/local/bin/34os-front-sync"
sudo chmod +x "$ROOTFS/usr/local/bin/34os-front-sync"
printf 'DPkg::Post-Invoke { "/usr/local/bin/34os-front-sync || true"; };\n' | sudo tee "$ROOTFS/etc/apt/apt.conf.d/99-34os-front" >/dev/null
# man is a wrapper in /usr/local/bin (Japanese pages only, with a
# Japanese explanation when a page is missing), not a front link.
sudo cp ./v21/man-wrapper.sh "$ROOTFS/usr/local/bin/man"
sudo chmod +x "$ROOTFS/usr/local/bin/man"
# Default screen after login (both form): ~/.34os-default-screen
# holds cli|gui, set by the installer and the settings app.
# Runs once per boot so CLIに戻る does not bounce straight back.
sudo tee "$ROOTFS/etc/profile.d/34os-default-screen.sh" >/dev/null <<'EOFDS'
if [ -z "${DISPLAY:-}" ] && [ "$(/usr/bin/tty 2>/dev/null)" = "/dev/tty1" ] \
   && [ -x /usr/local/bin/gogui ] && [ -x /usr/local/bin/34os-wm ] \
   && [ ! -e "/run/34os-default-done-$USER" ] \
   && [ "$(cat "$HOME/.34os-default-screen" 2>/dev/null)" = "gui" ]; then
  touch "/run/34os-default-done-$USER" 2>/dev/null || true
  exec /usr/local/bin/gogui
fi
EOFDS
printf 'export PATH="/usr/local/34os-front:/usr/local/bin"\n' | sudo tee "$ROOTFS/etc/profile.d/34os-path.sh" >/dev/null
printf '\n# 34OS v1: front-stage commands only\nexport PATH="/usr/local/34os-front:/usr/local/bin"\n' | sudo tee -a "$ROOTFS/etc/bash.bashrc" >/dev/null

printf 'enable -n help\n' | sudo tee -a "$ROOTFS/etc/bash.bashrc" >/dev/null

# v1 polish: 34OS login texts (replace the Ubuntu MOTD help text and legal)
printf '34OS本体のライセンスはWTFPLです。好きに改変してもらって構いません。改変版を配布する場合、同じWTFPLを継承してください。\n同梱プログラムのライセンスは各自のものを継承します。\n（/usr/share/doc/*/copyright を参照）\n' | sudo tee "$ROOTFS/etc/legal" >/dev/null
if [ -f "$ROOTFS/etc/update-motd.d/10-help-text" ]; then
  printf '#!/bin/sh\necho " * Help: type help for the 34OS command list"\n' | sudo tee "$ROOTFS/etc/update-motd.d/10-help-text" >/dev/null
  sudo chmod +x "$ROOTFS/etc/update-motd.d/10-help-text"
fi

# v1.2: ship a clean /etc/hosts. The build host's hosts file was copied in
# for build-time networking and must not ship; a proper 34os entry also
# fixes sudo's "unable to resolve host 34os" warning.
printf '127.0.0.1 localhost\n127.0.1.1 34os\n::1 localhost ip6-localhost ip6-loopback\nfe00::0 ip6-localnet\nff00::0 ip6-mcastprefix\nff02::1 ip6-allnodes\nff02::2 ip6-allrouters\n' | sudo tee "$ROOTFS/etc/hosts" >/dev/null
# v1.2: Japanese keyboard. The live user's keyboard is a JIS layout, so
# load the jp106 console keymap at boot (the default US map puts symbols
# on the wrong keys). /etc/default/keyboard also documents the layout
# for the future X session in v2.
printf 'XKBMODEL="pc105"\nXKBLAYOUT="jp"\nXKBVARIANT=""\nXKBOPTIONS=""\nBACKSPACE="guess"\n' | sudo tee "$ROOTFS/etc/default/keyboard" >/dev/null
sudo tee "$ROOTFS/etc/systemd/system/34os-keymap.service" >/dev/null <<'EOF3'

[Unit]
Description=34OS: load the Japanese console keymap
After=local-fs.target
[Service]
Type=oneshot
ExecStart=/usr/bin/loadkeys jp106
[Install]
WantedBy=multi-user.target
EOF3

# fbterm's shell startup path reads neither /etc/profile.d nor bashrc in
# a way we can hook, so give fbterm a wrapper shell: it wipes the keymap
# warning fbterm printed before spawning it, then hands over to bash.
sudo tee "$ROOTFS/usr/local/bin/34os-fbshell" >/dev/null <<'EOF4'
#!/bin/bash
# 34OS: first thing inside fbterm - clear its keymap warning, then bash.
printf '\033[H\033[2J'
FBTERM_CLEARED=1
export FBTERM_CLEARED
exec /bin/bash -l
EOF4
sudo chmod +x "$ROOTFS/usr/local/bin/34os-fbshell"
in_chroot systemctl enable 34os-keymap.service

# 34OS is Japanese-only: pin the timezone to JST (the base image is UTC).
in_chroot ln -sf /usr/share/zoneinfo/Asia/Tokyo /etc/localtime
printf 'Asia/Tokyo\n' | sudo tee "$ROOTFS/etc/timezone" >/dev/null
# The RTC is read as local time, not UTC: most target machines dual-boot
# Windows, which keeps the hardware clock in local time. Without this,
# the clock shows +9h on such machines (found in the 2026-11-21
# real-hardware test).
printf '0.0 0 0.0\n0\nLOCAL\n' | sudo tee "$ROOTFS/etc/adjtime" >/dev/null

# v1.2: Japanese on the console. The raw console font has no Japanese
# glyphs (text renders as blocks), so tty1 sessions are handed to fbterm,
# which renders Japanese with BIZ UDGothic. Other ttys stay plain (fallback).
printf 'font-names=DejaVu Sans Mono,BIZ UDGothic\nfont-size=15\n' | sudo tee "$ROOTFS/home/user/.fbtermrc" "$ROOTFS/etc/skel/.fbtermrc" >/dev/null
in_chroot chown user:user /home/user/.fbtermrc
sudo tee "$ROOTFS/etc/profile.d/34os-fbterm.sh" >/dev/null <<'EOF2'
# 34OS: hand tty1 to fbterm so Japanese renders on the console.
# Never when DISPLAY is set: a GUI session (greeter/Astro) already
# owns the screen, and exec'ing fbterm there strands the desktop
# (v2.1l GUI-only black-screen bug).
if [ -z "${DISPLAY:-}" ] && [ "$(/usr/bin/tty)" = "/dev/tty1" ] && [ -z "${FBTERM_STARTED:-}" ] && [ -x /usr/bin/fbterm ] && [ -e /dev/fb0 ]; then
  FBTERM_STARTED=1
  export FBTERM_STARTED
  exec /usr/bin/fbterm -- /usr/local/bin/34os-fbshell 2>/tmp/fbterm-start.log
elif [ -n "${FBTERM_STARTED:-}" ] && [ -z "${FBTERM_CLEARED:-}" ]; then
  # fbterm prints its keymap warning straight to the terminal, not to
  # stderr, so the redirect above cannot catch it. Wipe the screen once
  # the shell inside fbterm is up so the login starts clean.
  FBTERM_CLEARED=1
  export FBTERM_CLEARED
  printf '\033[H\033[2J'
fi
EOF2

# fbterm spawns a non-login shell, so /etc/profile.d is not sourced inside
# it. Hook the same one-time screen wipe into bashrc, which every
# interactive bash reads.
sudo tee -a "$ROOTFS/etc/bash.bashrc" >/dev/null <<'EOF3'
# 34OS: fbterm prints its keymap warning straight to the terminal before
# the shell starts; clear it once per fbterm session.
if [ -n "${FBTERM_STARTED:-}" ] && [ -z "${FBTERM_CLEARED:-}" ]; then
  FBTERM_CLEARED=1
  export FBTERM_CLEARED
  printf '\033[H\033[2J'
fi
EOF3



# v2.1f: fbterm from the login screen on tty1 (getty drop-in).
sudo tee "$ROOTFS/usr/local/bin/34os-login-fbterm" >/dev/null <<'EOF2'
#!/bin/sh
# 34OS: tty1 login inside fbterm (see the getty override below).
# v2.1g: keep kernel messages off the console once fbterm owns it;
# late kernel writes garble fbterm's bottom rows (v2.1f real-
# hardware report: the bottom-right of the console was wrong).
/bin/dmesg -n 1 2>/dev/null || true
if [ -e /dev/fb0 ] && [ -x /usr/bin/fbterm ]; then
  FBTERM_STARTED=1
  export FBTERM_STARTED
  exec /usr/bin/fbterm -- /bin/login
fi
exec /sbin/agetty --noclear tty1 linux
EOF2
sudo chmod +x "$ROOTFS/usr/local/bin/34os-login-fbterm"
sudo mkdir -p "$ROOTFS/etc/systemd/system/getty@tty1.service.d"
printf '[Service]\nExecStart=\nExecStart=/usr/local/bin/34os-login-fbterm\n' | sudo tee "$ROOTFS/etc/systemd/system/getty@tty1.service.d/34os-fbterm.conf" >/dev/null

# v1.2: do not ship build-time network config (sandbox proxy / DNS)
sudo rm -f "$ROOTFS/etc/apt/apt.conf.d/99build-proxy"
# v2.1g: likewise drop the build-only proxy CA trust added above.
if [ -f "$ROOTFS/usr/local/share/ca-certificates/build-egress-ca.crt" ]; then
  sudo rm -f "$ROOTFS/usr/local/share/ca-certificates/build-egress-ca.crt"
  in_chroot update-ca-certificates >/dev/null 2>&1 || true
fi
# v2.1b: a comment-only resolv.conf leaves the live system with no DNS
# (Firefox could connect but never resolve names on real hardware).
# Ship a fallback nameserver; NetworkManager overwrites this when it
# manages a connection.
printf '# managed by the system\nnameserver 8.8.8.8\n' | sudo tee "$ROOTFS/etc/resolv.conf" >/dev/null


# ============ v2 slimming ============
# Firmware for datacenter/server hardware and discrete GPUs: 34OS
# targets old laptops (integrated graphics, common Wi-Fi chipsets).
# Removing subpackages also removes the linux-firmware and
# linux-image-generic metas; the versioned kernel packages stay.
in_chroot apt-get remove -y linux-firmware-nvidia-graphics linux-firmware-mellanox-spectrum linux-firmware-marvell-prestera linux-firmware-qualcomm-misc linux-firmware-qlogic linux-firmware-netronome || true
# Extra kernel modules STAY: linux-modules-extra holds the drivers
# most real laptops need (Intel graphics, Atheros Wi-Fi/Ethernet,
# HDA audio). Removing it (first slimming pass) left the test
# dynabook with no display driver, no network and no sound: 5,462
# of 6,473 modules were in that package. Prune only the module
# families a PC never uses, then rebuild the module indexes so
# udev autoload metadata stays exact for what remains.
in_chroot bash -c 'for d in /usr/lib/modules/*/kernel; do rm -rf "$d/drivers/iio" "$d/drivers/comedi" "$d/drivers/mtd"; done' || true
in_chroot bash -c 'for v in /usr/lib/modules/*; do depmod -a "$(basename "$v")"; done' || true
# iwlwifi firmware for API versions newer than kernel 6.8 requests:
# the driver asks for its own max API and walks down, and every
# version it can ask for stays on disk.
in_chroot bash -c 'rm -f /usr/lib/firmware/intel/iwlwifi/*-c9[1-9].ucode.zst /usr/lib/firmware/intel/iwlwifi/*-c10[0-9].ucode.zst /usr/lib/firmware/intel/iwlwifi/*-9[1-9].ucode.zst /usr/lib/firmware/intel/iwlwifi/*-10[0-9].ucode.zst' || true
# ============ v2.1c: boot-time Recovery screen ============
# When live-boot cannot find the live medium it panics with "Unable
# to find a medium containing a live file system" and drops to a bare
# busybox shell. Patch that failure path (in the rootfs copy of
# live-boot's 9990-main.sh, which live-boot's own initramfs hook
# copies verbatim into the initramfs) to run /bin/34os-recovery
# first: it displays the pre-rendered Recovery screen full-screen
# and stays there. If the screen cannot be shown (no framebuffer,
# no viewer), it returns and the normal panic proceeds. Normal
# boots never reach the patched line. The build fails loudly if
# the anchor text is not found, so a live-boot update cannot
# silently drop this feature.
sudo tee "$ROOTFS/usr/share/34os/34os-recovery" >/dev/null <<'EOFREC'
#!/bin/sh
# 34OS: boot-time Recovery screen (live medium not found).
# Runs inside the initramfs, called from live-boot's failure path.
# Shows the pre-rendered Recovery screen and never returns; if the
# screen cannot be shown, returns so the normal panic proceeds.
[ -e /dev/fb0 ] || exit 0
[ -x /usr/bin/fbi ] || exit 0
[ -f /usr/share/34os/recovery.png ] || exit 0
# Keep the console from blanking while the screen is up (best effort).
{ echo 0 > /sys/module/kernel/parameters/consoleblank; } 2>/dev/null || true
# fbi must run in the foreground, with the console as its stdin.
# Backgrounded, the shell feeds it /dev/null instead, and fbi dies
# on its VT ioctl ("VT_GETSTATE: not a linux console"). If fbi is
# gone again within a few seconds it never got the image up, so
# fall through to the normal panic; once it has displayed, hold
# the screen until power off.
START=$(date +%s)
/usr/bin/fbi -a --noverbose -d /dev/fb0 /usr/share/34os/recovery.png </dev/console
if [ $(( $(date +%s) - START )) -lt 3 ]; then
  exit 0
fi
while :; do sleep 3600; done
EOFREC
sudo chmod +x "$ROOTFS/usr/share/34os/34os-recovery"
sudo mkdir -p "$ROOTFS/etc/initramfs-tools/hooks"
sudo tee "$ROOTFS/etc/initramfs-tools/hooks/34os-recovery" >/dev/null <<'EOFREC'
#!/bin/sh
# 34OS: put the Recovery screen viewer, image and script into the
# initramfs. Used only when live-boot cannot find the live medium.
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "$1" in
  prereqs) prereqs; exit 0 ;;
esac
. /usr/share/initramfs-tools/hook-functions
copy_exec /usr/bin/fbi /usr/bin/fbi
mkdir -p "${DESTDIR}/bin" "${DESTDIR}/usr/share/34os"
cp -a /usr/share/34os/34os-recovery "${DESTDIR}/bin/34os-recovery"
chmod +x "${DESTDIR}/bin/34os-recovery"
cp -a /usr/share/34os/recovery.png "${DESTDIR}/usr/share/34os/recovery.png"
# fbi wants a fontconfig setup even with its status line hidden;
# give it the image's fonts.conf and one BIZ UDGothic face.
if [ -f /etc/fonts/fonts.conf ]; then
  mkdir -p "${DESTDIR}/etc/fonts"
  cp -a /etc/fonts/fonts.conf "${DESTDIR}/etc/fonts/fonts.conf"
fi
for _TTF in /usr/share/fonts/truetype/*/BIZUDGothic-Regular.ttf; do
  if [ -f "$_TTF" ]; then
    mkdir -p "${DESTDIR}/usr/share/fonts/truetype/34os"
    cp -a "$_TTF" "${DESTDIR}/usr/share/fonts/truetype/34os/"
  fi
done
EOFREC
sudo chmod +x "$ROOTFS/etc/initramfs-tools/hooks/34os-recovery"
RECOVERY_PATCHED=0
for f in "$ROOTFS/usr/share/initramfs-tools/scripts/live" "$ROOTFS"/lib/live/boot/*.sh; do
  [ -f "$f" ] || continue
  if grep -q 'panic "Unable to find a medium containing a live file system"' "$f"; then
    sudo sed -i '/panic "Unable to find a medium containing a live file system"/i [ -x /bin/34os-recovery ] && /bin/34os-recovery' "$f"
    if grep -q '34os-recovery' "$f"; then
      RECOVERY_PATCHED=1
    fi
  fi
done
if [ "$RECOVERY_PATCHED" != 1 ]; then
  echo "ERROR: live-boot panic anchor not found; the Recovery screen patch did not apply" >&2
  exit 1
fi

# v2.1f: Plymouth boot splash, 34OS theme (./assets/plymouth-34os, recovered
# from the v2.1f ISO). Ubuntu noble's plymouth initramfs hook picks
# the theme via the update-alternatives default.plymouth link, not
# plymouthd.conf (found during the v2.1f build), so register it there.
sudo mkdir -p "$ROOTFS/usr/share/plymouth/themes/34os"
sudo cp ./assets/plymouth-34os/* "$ROOTFS/usr/share/plymouth/themes/34os/"
sudo mkdir -p "$ROOTFS/etc/alternatives"
in_chroot update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth /usr/share/plymouth/themes/34os/34os.plymouth 100

# xz-compressed initramfs: a smaller live initrd for some boot CPU.
sudo printf 'COMPRESS=xz\n' | sudo tee "$ROOTFS/etc/initramfs-tools/conf.d/34os-compress.conf" >/dev/null
in_chroot update-initramfs -u || true

# ============ v2: GUI pack configuration ============
# NetworkManager on (Wi-Fi + hotspot are operated from the tray)
in_chroot systemctl enable NetworkManager || true

# Xorg.wrap only lets "console users" run X, but a session inside fbterm
# has a pty as its controlling terminal, so the check fails. 34OS is a
# single-user system: allow any local user to start the X server.
printf 'allowed_users=anybody\nneeds_root_rights=yes\n' | sudo tee "$ROOTFS/etc/X11/Xwrapper.config" >/dev/null

# wallpapers (bundled set; users can add their own into ~/Pictures)
sudo mkdir -p "$ROOTFS/usr/share/34os/wallpapers"
sudo cp ./assets/wallpaper-34os-16x9.png "$ROOTFS/usr/share/34os/wallpapers/steam-locomotive.png"
sudo cp ./assets/wallpaper-mountain-16x9.png "$ROOTFS/usr/share/34os/wallpapers/mountain-moon.png"
sudo cp ./assets/wallpaper-lighthouse-16x9.png "$ROOTFS/usr/share/34os/wallpapers/lighthouse.png"
# the live user must be able to READ the wallpapers: files copied from
# the build tree land root-only (640), and pcmanfm then silently falls
# back to the plain background color
sudo chmod 644 "$ROOTFS/usr/share/34os/wallpapers/"*.png
# v2.1b: Astro (34os-wm) loads its wallpapers by these exact names,
# which are the names installed above: steam-locomotive.png is the
# standard wallpaper, mountain-moon.png and lighthouse.png are the
# other two bundled ones. (The Fluxbox wallpaper menu scans the same
# folder, so the names line up for both sessions with no extra work.)
for f in steam-locomotive.png mountain-moon.png lighthouse.png; do
  [ -f "$ROOTFS/usr/share/34os/wallpapers/$f" ] || { echo "ERROR: wallpaper $f missing for 34os-wm" >&2; exit 1; }
done
# GUI font: BIZ UDGothic as the sans-serif default (decided
# 2026-11-21; Morisawa UD face under the OFL, safe to ship).
# BIZ UDGothic is the only Japanese font (VL Gothic removed).
sudo tee "$ROOTFS/etc/fonts/conf.d/60-34os-ui-font.conf" >/dev/null <<'EOF34F'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <alias binding="strong">
    <family>sans-serif</family>
    <prefer><family>BIZ UDGothic</family></prefer>
  </alias>
</fontconfig>
EOF34F
# Networking fixes from the 2026-11-21 real-hardware test: Ubuntu's
# 10-globally-managed-devices.conf leaves wired ethernet unmanaged, so
# NetworkManager showed no devices at all. Remove it.
sudo rm -f "$ROOTFS/usr/lib/NetworkManager/conf.d/10-globally-managed-devices.conf"
# The live user must be able to edit network settings without a root
# password (the live image has none, so the polkit prompt dead-ends).
sudo tee "$ROOTFS/etc/polkit-1/rules.d/49-34os-network.rules" >/dev/null <<'EOF34P'
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.NetworkManager.") === 0 &&
        subject.isInGroup("sudo")) {
        return polkit.Result.YES;
    }
});
EOF34P

# v2.1b: on real hardware the rule above alone did not stop NM denials,
# so NetworkManager's polkit checks are disabled outright. The live user
# already has passwordless sudo; 34OS is a single-user live OS.
sudo tee "$ROOTFS/etc/NetworkManager/conf.d/20-34os-auth.conf" >/dev/null <<'EOF34N'
[main]
auth-polkit=false
EOF34N

# Firefox default preferences (homepage = the hidden page for 34OS users)
sudo mkdir -p "$ROOTFS/usr/lib/firefox/defaults/pref"
sudo tee "$ROOTFS/usr/lib/firefox/defaults/pref/34os-prefs.js" >/dev/null <<'EOF2'
pref("browser.startup.homepage", "https://34os.nekomimi0128.com/for-34os.html");
pref("browser.shell.checkDefaultBrowser", false);
pref("intl.locale.requested", "ja");
EOF2

# hotspot helper (NetworkManager; driven from the Fluxbox menu)
sudo tee "$ROOTFS/usr/local/bin/34os-hotspot" >/dev/null <<'EOF2'
#!/bin/bash
# 34OS hotspot helper: start/stop a Wi-Fi access point via NetworkManager.
SSID="34OS"
PASS="34os1234"
notify() {
  if [ -n "${DISPLAY:-}" ] && [ -x /usr/bin/gxmessage ]; then
    /usr/bin/gxmessage -center "$1" &
  elif [ -n "${DISPLAY:-}" ] && [ -x /usr/bin/xmessage ]; then
    /usr/bin/xmessage -center "$1" &
  else
    echo "$1"
  fi
}
case "${1:-}" in
  on)
    DEV=$(/usr/bin/nmcli -t -f DEVICE,TYPE device 2>/dev/null | /usr/bin/awk -F: '$2=="wifi"{print $1; exit}')
    if [ -z "$DEV" ]; then notify "エラー [WIFI_ADAPTER_NOT_FOUND]: Wi-Fiアダプタが見つからないので、ホットスポットは使えません。"; exit 1; fi
    if /usr/bin/nmcli device wifi hotspot ifname "$DEV" ssid "$SSID" password "$PASS"; then
      notify "ホットスポットを開始しました。SSID: $SSID / パスワード: $PASS"
    else
      notify "ホットスポットの開始に失敗しました。"
    fi
    ;;
  off)
    /usr/bin/nmcli connection down Hotspot >/dev/null 2>&1 && notify "ホットスポットを停止しました。"
    ;;
  *) echo "usage: 34os-hotspot on|off" ;;
esac
EOF2
sudo chmod +x "$ROOTFS/usr/local/bin/34os-hotspot"

# notice watcher (low battery + live-USB warnings; started from .xinitrc)
sudo tee "$ROOTFS/usr/local/bin/34os-notice-watch" >/dev/null <<'EOF2'
#!/bin/bash
# 34OS notice watcher: low-battery notice and live-USB warnings.
export DISPLAY="${DISPLAY:-:0}"
notify() { if [ -x /usr/bin/gxmessage ]; then /usr/bin/gxmessage -center "$1" & elif [ -x /usr/bin/xmessage ]; then /usr/bin/xmessage -center "$1" & fi; }

LIVE=0
/bin/grep -q "boot=live" /proc/cmdline 2>/dev/null && LIVE=1
if [ "$LIVE" = 1 ]; then
# The stop screen pre-renders at startup and takes over the display
# if the boot device disappears (34os-bsod polls it from here on).
# v2.1i: boot-device detection used to be a single look at session
# start; if the live mount was not visible yet, BOOTDEV stayed
# empty and the stop screen was never launched at all. Retry for
# up to 2 minutes in the background and log every outcome, so a
# missing stop screen always leaves evidence in the log.
# v2.1g: supervise the stop screen. Relaunch it while the boot
# device is still present, pass XAUTHORITY explicitly, and keep
# its stderr in a log file.
export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
(
BOOTDEV=""
for try in $(seq 1 60); do
for m in /lib/live/mount/medium /run/live/medium /cdrom; do
if /usr/bin/mountpoint -q "$m" 2>/dev/null; then
BOOTDEV=$(/usr/bin/findmnt -n -o SOURCE "$m" 2>/dev/null)
[ -n "$BOOTDEV" ] && break
fi
done
[ -n "$BOOTDEV" ] && break
sleep 2
done
if [ -z "$BOOTDEV" ]; then
echo "34os-notice-watch: boot device not found after 120s, stop screen not armed" >>/tmp/34os-bsod.log
exit 0
fi
echo "34os-notice-watch: boot device is $BOOTDEV, launching stop screen" >>/tmp/34os-bsod.log
while true; do
/usr/local/bin/34os-bsod "$BOOTDEV" >>/tmp/34os-bsod.log 2>&1
if [ ! -e "$BOOTDEV" ]; then
echo "34os-notice-watch: boot device $BOOTDEV disappeared, showing stop screen" >>/tmp/34os-bsod.log
/usr/local/bin/34os-bsod --show USB-REMOVED >>/tmp/34os-bsod.log 2>&1
break
fi
sleep 2
done
) &
# v2.1k: wait for the WM to be ready before showing the live-USB
# warning. notice-watch starts before the WM in .xinitrc, and a
# gxmessage mapped during WM startup can fall into the gap between
# the WM selecting SubstructureRedirect on the root and its
# adoption scan (viewable windows only), leaving the warning
# window created but unmapped in the Astro session (seen in QEMU
# on v2.1i). Both 34os-wm and Fluxbox publish _NET_SUPPORTED
# once they are managing windows; wait for it, but never block
# the warning for more than 10 seconds.
for i in $(seq 1 50); do
  /usr/bin/xprop -root _NET_SUPPORTED 2>/dev/null | /bin/grep -q "ATOM" && break
  sleep 0.2
done
notify "34OSはUSBメモリから起動しています
終了するまで、USBメモリを絶対に抜かないでください。途中で抜くとシステムが停止したり、USBメモリが壊れたりすることがあります"
fi

warned20=0
warned10=0
# Stop-screen detection: kernel OOM kills and a full disk.
# oom_kill in /proc/vmstat only increases when the OOM killer
# actually fires, so a delta is a real OOM event, not pressure.
oom_base=$(/usr/bin/awk '/^oom_kill /{print $2}' /proc/vmstat 2>/dev/null)
oom_shown=0
disk_low=0
disk_shown=0
while true; do
if [ "$oom_shown" = 0 ] && [ -n "$oom_base" ]; then
  oom_now=$(/usr/bin/awk '/^oom_kill /{print $2}' /proc/vmstat 2>/dev/null)
  if [ -n "$oom_now" ] && [ "$oom_now" -gt "$oom_base" ]; then
    oom_shown=1
    echo "34os-notice-watch: OOM kill detected ($oom_base -> $oom_now)" >>/tmp/34os-bsod.log
    /usr/local/bin/34os-bsod --show OOM >>/tmp/34os-bsod.log 2>&1 &
  fi
fi
if [ "$disk_shown" = 0 ]; then
  avail=$(/usr/bin/df -P / "$HOME" 2>/dev/null | /usr/bin/awk 'NR>1{print $4}' | /usr/bin/sort -n | /usr/bin/head -1)
  case "$avail" in ''|*[!0-9]*) avail=999999999;; esac
  if [ "$avail" -lt 8192 ]; then
    disk_low=$((disk_low+1))
    if [ "$disk_low" -ge 2 ]; then
      disk_shown=1
      echo "34os-notice-watch: disk full (avail ${avail}KB)" >>/tmp/34os-bsod.log
      /usr/local/bin/34os-bsod --show DISK-FULL >>/tmp/34os-bsod.log 2>&1 &
    fi
  else
    disk_low=0
  fi
fi
for cap in /sys/class/power_supply/BAT*/capacity; do
[ -r "$cap" ] || continue
lvl=$(/bin/cat "$cap" 2>/dev/null)
case "$lvl" in ''|*[!0-9]*) continue;; esac
st=$(/bin/cat "$(/usr/bin/dirname "$cap")/status" 2>/dev/null)
if [ "$st" = "Charging" ] || [ "$st" = "Full" ]; then
warned20=0
warned10=0
continue
fi
if [ "$lvl" -le 10 ] && [ "$warned10" = 0 ]; then
notify "バッテリー残量が少なくなっています
このまま使い続けると突然電源が落ちて、作業中のデータが消えることがあります。早めに充電してください
作業中のデータは、USBメモリかパソコン本体のディスクに保存してください"
warned10=1
warned20=1
elif [ "$lvl" -le 20 ] && [ "$warned20" = 0 ]; then
notify "バッテリー残量が少なくなっています
このまま使い続けると突然電源が落ちて、作業中のデータが消えることがあります。早めに充電してください
作業中のデータは、USBメモリかパソコン本体のディスクに保存してください"
warned20=1
fi
done
/bin/sleep 15
done
EOF2
sudo chmod +x "$ROOTFS/usr/local/bin/34os-notice-watch"


# Fluxbox menu generator: Japanese menu; the wallpaper submenu is rebuilt
# from the wallpaper folders on every X start, so wallpapers a user drops
# into ~/Pictures show up automatically.
sudo tee "$ROOTFS/usr/local/bin/34os-genmenu" >/dev/null <<'EOF2'
#!/bin/bash
MENU="$HOME/.fluxbox/menu"
mkdir -p "$HOME/.fluxbox"
wp_label() {
  case "$(basename "$1")" in
    steam-locomotive.png) echo "加速する動輪（標準）" ;;
    mountain-moon.png) echo "月影" ;;
    lighthouse.png) echo "道標" ;;
    *) basename "$1" ;;
  esac
}
{
  echo '[begin] (34OS)'
  [ -x /usr/local/bin/browser ] && echo '  [exec] (Firefox) {/usr/local/bin/browser}'
  [ -x /usr/bin/pcmanfm ] && echo '  [exec] (書庫) {/usr/bin/pcmanfm}'
  [ -x /usr/bin/sakura ] && echo '  [exec] (ターミナル) {/usr/bin/sakura}'
  [ -x /usr/local/bin/34os-typewriter ] && echo '  [exec] (タイプライター) {/usr/local/bin/34os-typewriter}'
  [ -x /usr/bin/galculator ] && echo '  [exec] (電卓) {/usr/bin/galculator}'
  echo '  [separator]'
  echo '  [submenu] (壁紙)'
  for f in /usr/share/34os/wallpapers/*.png /usr/share/34os/wallpapers/*.jpg "$HOME"/Pictures/*.png "$HOME"/Pictures/*.jpg; do
    [ -f "$f" ] || continue
    echo "    [exec] ($(wp_label "$f")) {/usr/bin/pcmanfm --set-wallpaper $f}"
  done
  echo '    [exec] (壁紙フォルダ) {/usr/bin/pcmanfm Pictures}'
  echo '  [end]'
  echo '  [submenu] (共感通信)'
  echo '    [exec] (スタート) {/usr/local/bin/34os-hotspot on}'
  echo '    [exec] (ストップ) {/usr/local/bin/34os-hotspot off}'
  echo '  [end]'
  echo '  [separator]'
  echo '  [workspaces] (作業場)'
  echo '  [config] (Fluxbox設定)'
  echo '  [separator]'
  [ -x /usr/local/bin/gocli ] && echo '  [exec] (CLIに戻る) {/usr/local/bin/gocli}'
  echo '  [exec] (再起動) {/usr/bin/systemctl reboot}'
  echo '  [exec] (シャットダウン) {/usr/bin/systemctl poweroff}'
  echo '[end]'
} > "$MENU"
EOF2
sudo chmod +x "$ROOTFS/usr/local/bin/34os-genmenu"

# X session files for the live user and future users (skel)
for D in "$ROOTFS/etc/skel" "$ROOTFS/home/user"; do
  sudo mkdir -p "$D/.fluxbox" "$D/.config/fcitx5" "$D/.config/pcmanfm/default" "$D/Desktop" "$D/Pictures"
  sudo tee "$D/.xinitrc" >/dev/null <<'EOF2'
#!/bin/sh
# 34OS X session startup
/usr/bin/setxkbmap jp
export GTK_IM_MODULE=fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx
[ -x /usr/local/bin/34os-genmenu ] && /usr/local/bin/34os-genmenu
/usr/bin/fcitx5 -d 2>/dev/null
/usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1 &
/usr/bin/nm-applet &
# Unmute the common ALSA controls once per session: a fresh
# live boot otherwise starts muted on some codecs and looks
# like "no sound" even when the driver is fine.
for c in Master Speaker Headphone PCM Front; do
  /usr/bin/amixer -q sset "$c" unmute 80% 2>/dev/null
done
/usr/bin/volumeicon &
/usr/bin/cbatticon &
# Astro (34os-wm) draws its own desktop icons, so PCManFM's desktop
# layer runs only in the Fluxbox session.
if [ -f "$HOME/.34os-fluxbox" ] || [ ! -x /usr/local/bin/34os-wm ]; then
  /usr/bin/pcmanfm --desktop &
else
  : # Astro session: 34os-wm provides the desktop icons itself
fi
/usr/local/bin/34os-notice-watch &
# 34OS v2.1k: Astro (34os-wm) is the standard session. Fluxbox is
# kept as a fallback: run "touch ~/.34os-fluxbox" and gogui, or
# "gogui fluxbox", to use it; remove the flag to return to Astro.
# Browser requested from the CLI: launch it once the desktop
# session is starting, then clear the marker.
if [ -f "$HOME/.34os-autostart-browser" ]; then
  mapfile -t _browser_args < "$HOME/.34os-autostart-browser"
  rm -f "$HOME/.34os-autostart-browser"
  ( sleep 3; /usr/local/bin/browser "${_browser_args[@]}" ) &
fi
# Run the WM without exec so a crash can be told apart from an
# intentional exit (CLIに戻る / Fluxbox exit menu return 0).
# X is still alive while .xinitrc runs, so the stop screen can
# be shown on it. If no WM binary exists at all, that is a
# boot failure.
if [ -f "$HOME/.34os-fluxbox" ] && [ -x /usr/bin/fluxbox ]; then
  /usr/bin/fluxbox; wm_rc=$?
elif [ -x /usr/local/bin/34os-wm ]; then
  /usr/local/bin/34os-wm; wm_rc=$?
else
  exec /usr/local/bin/34os-bsod --show BOOT-FAILED
fi
# 143/130 = SIGTERM/SIGINT, and the marker file is gocli's
# intentional-exit signal (Fluxbox exits non-zero on SIGTERM).
if [ -e /tmp/34os-session-exit-intentional ]; then
  rm -f /tmp/34os-session-exit-intentional
elif [ "$wm_rc" -ne 0 ] && [ "$wm_rc" -ne 143 ] && [ "$wm_rc" -ne 130 ]; then
  exec /usr/local/bin/34os-bsod --show X-CRASH
fi
EOF2
  # ship a complete init: a partial one makes fluxbox log a
  # "Failed to read" line for every missing key when the session ends
  sudo tee "$D/.fluxbox/init" >/dev/null <<'EOF2'
session.screen0.toolbar.tools: workspacename, prevworkspace, nextworkspace, iconbar, systemtray, clock
session.screen0.clockFormat: %H:%M
session.screen0.toolbar.widthPercent: 100
session.screen0.workspaces: 2
session.screen0.toolbar.visible: true
session.screen0.toolbar.alpha: 255
session.screen0.toolbar.layer: AboveDock
session.screen0.toolbar.onhead: 0
session.screen0.toolbar.placement: BottomCenter
session.screen0.toolbar.height: 0
session.screen0.iconbar.alignment: Relative
session.screen0.iconbar.iconWidth: 128
session.screen0.iconbar.iconTextPadding: 10
session.screen0.iconbar.usePixmap: true
session.screen0.strftimeFormat: %H:%M
session.screen0.titlebar.left: Stick
session.screen0.titlebar.right: Minimize Maximize Close
session.screen0.toolbar.autoHide: false
session.screen0.toolbar.maxOver: false
session.screen0.slit.acceptKdeDockapps: true
session.screen0.slit.autoHide: false
session.screen0.slit.maxOver: false
session.screen0.slit.alpha: 255
session.screen0.slit.onhead: 0
session.screen0.slit.layer: AboveDock
EOF2
  sudo tee "$D/.config/fcitx5/profile" >/dev/null <<'EOF2'
[Groups/0]
Name=Default
Default Layout=jp
DefaultIM=mozc

[Groups/0/Items/0]
Name=keyboard-jp
Layout=

[Groups/0/Items/1]
Name=mozc
Layout=

[GroupOrder]
0=Default
EOF2
  sudo tee "$D/.config/pcmanfm/default/pcmanfm.conf" >/dev/null <<'EOF2'
[desktop]
wallpaper_mode=crop
wallpaper=/usr/share/34os/wallpapers/steam-locomotive.png
desktop_bg=#1a1d20
show_documents=0
show_trash=1
show_home=1
show_wm_menu=1
show_mounts=0
EOF2
  # v2.1b: libfm asks for confirmation on every executable double-click
  # unless quick_exec is set (this is what made the desktop launchers
  # show the "execute" dialog on real hardware).
  sudo tee "$D/.fluxbox/keys" >/dev/null <<'EOF2'
# 34OS fluxbox keys
Print :ExecCommand /usr/bin/scrot $HOME/Pictures/screenshot-%Y%m%d-%H%M%S.png
EOF2
  sudo mkdir -p "$D/.config/libfm"
  sudo tee "$D/.config/libfm/libfm.conf" >/dev/null <<'EOF2'
[config]
quick_exec=1
EOF2
done
sudo chmod +x "$ROOTFS/etc/skel/.xinitrc" "$ROOTFS/home/user/.xinitrc"
in_chroot chown -R user:user /home/user/.xinitrc /home/user/.fluxbox /home/user/.config /home/user/Desktop /home/user/Pictures

# desktop icons: the apps' own .desktop files (they carry Japanese names)
for app in firefox pcmanfm sakura galculator; do
  if [ -f "$ROOTFS/usr/share/applications/$app.desktop" ]; then
    sudo cp "$ROOTFS/usr/share/applications/$app.desktop" "$ROOTFS/etc/skel/Desktop/"
    sudo cp "$ROOTFS/usr/share/applications/$app.desktop" "$ROOTFS/home/user/Desktop/"
  fi
done
# v2.1f: the Desktop Firefox launcher also goes through apulse, so
# every launch path has sound.
for D in "$ROOTFS/etc/skel/Desktop" "$ROOTFS/home/user/Desktop"; do
  if [ -f "$D/firefox.desktop" ]; then
    sudo sed -i 's|^Exec=firefox |Exec=/usr/bin/apulse /usr/bin/firefox |' "$D/firefox.desktop"
  fi
done
in_chroot chown -R user:user /home/user/Desktop
# Desktop launchers must be executable, or PCManFM asks for
# confirmation on every double-click.
sudo find "$ROOTFS/home/user/Desktop" "$ROOTFS/etc/skel/Desktop" -name '*.desktop' -exec chmod 755 {} + 2>/dev/null || true

# 3) slimming: docs, apt cache/lists
in_chroot apt-get clean
sudo rm -rf "$ROOTFS/usr/share/doc/"* \
            "$ROOTFS/var/lib/apt/lists/"* "$ROOTFS/var/cache/apt/"*.bin \
            "$ROOTFS/tmp/"* "$ROOTFS/root/.bash_history" 2>/dev/null || true

# firmware trim: keep common NIC / Wi-Fi only (linux-firmware alone is ~650MB;
# nvidia/mellanox/qcom etc. are dead weight for a minimal live ISO)
if [ -d "$ROOTFS/usr/lib/firmware" ]; then
  sudo find "$ROOTFS/usr/lib/firmware" -mindepth 1 -maxdepth 1 \
    ! -name 'rtl_nic' ! -name 'iwlwifi-*' ! -name 'intel' \
    ! -name 'rtw88' ! -name 'rtw89' ! -name 'ath10k' ! -name 'ath11k' \
    ! -name 'brcm' ! -name 'e100' ! -name 'tigon' \
    ! -name 'cirrus' ! -name 'realtek' ! -name 'i915' \
    -exec rm -rf {} +
fi

# v2.1l safe slimming (2026-12-17 audit): iwlwifi family-max only,
# locale/i18n ja+en, System.map, caches/logs, python caches/tests,
# non-ja/en man + abiword strings; binutils orphan purge; then
# regenerate initrd so firmware slimming + COMPRESS=xz take effect.
in_chroot apt-get purge -y binutils binutils-x86-64-linux-gnu binutils-common libbinutils libctf0 libctf-nobfd0 libgprofng0 libsframe1 || true
# x11-apps (xeyes/xcalc/xclock) and cpp removed per user
# decision. cpp is x11-xserver-utils' dependency (xrdb), so
# x11-xserver-utils goes too: xrandr/xrdb/xset/xmodmap are
# gone. No 34OS script uses them. apulse/alsa stay (audio).
in_chroot apt-get purge -y x11-apps x11-xserver-utils cpp cpp-13 || true
in_chroot apt-get autoremove --purge -y || true
sudo bash ./v21/slim-rootfs.sh "$ROOTFS"
in_chroot update-initramfs -u

# unmount /proc and empty the fake /dev/null before measuring / packing
sudo umount "$ROOTFS/proc" 2>/dev/null || true
[ -f "$ROOTFS/dev/null" ] && sudo truncate -s 0 "$ROOTFS/dev/null" || true

echo "--- rootfs size (uncompressed) ---"
sudo du -sh "$ROOTFS" || true

# 4) squashfs + kernel/initrd for live boot
mkdir -p "$ISODIR/casper" "$ISODIR/boot/grub"
sudo rm -f "$ISODIR/casper/filesystem.squashfs"
sudo mksquashfs "$ROOTFS" "$ISODIR/casper/filesystem.squashfs" -comp xz -b 1048576 -processors 1 -noappend -wildcards -e "boot/vmlinuz-*" "boot/initrd.img-*" || \
sudo mksquashfs "$ROOTFS" "$ISODIR/casper/filesystem.squashfs" -comp xz -b 1048576 -processors 1 -noappend

VMLINUZ=$(ls "$ROOTFS"/boot/vmlinuz-* | sort -V | tail -1)
INITRD=$(ls "$ROOTFS"/boot/initrd.img-* | sort -V | tail -1)
sudo cp "$VMLINUZ" "$ISODIR/casper/vmlinuz"
sudo cp "$INITRD" "$ISODIR/casper/initrd.img"
sudo chown -R "$(id -u):$(id -g)" "$ISODIR"

cat > "$ISODIR/boot/grub/grub.cfg" <<'EOF'
set default=0
set timeout=5
menuentry "34OS v2.1o (live)" {
  linux /casper/vmlinuz boot=live live-media-path=/casper hostname=34os locales=ja_JP.UTF-8 splash quiet loglevel=0 ---
  initrd /casper/initrd.img
}
EOF
echo "34OS v2.1o" > "$ISODIR/README.txt"

# 5) ISO (BIOS + UEFI hybrid, Secure Boot ready)
# The UEFI side no longer uses grub-mkrescue's unsigned GRUB. An EFI
# system partition image carrying Ubuntu's signed chain -- shim
# (Microsoft-signed) -> gcdx64 (Canonical-signed CD GRUB) -> the stock
# Canonical-signed kernel -- is appended to the ISO, so it boots with
# Secure Boot ON. The same loader files also live in the ISO
# filesystem under /EFI/BOOT for tools that boot from there (Ventoy,
# Rufus ISO mode). BIOS boot uses a classic grub core image.
# Resolve the shim inside the rootfs: shimx64.efi.signed is an
# update-alternatives symlink whose targets are absolute paths, so
# rebase each hop under $ROOTFS instead of using readlink -f.
resolve_in_rootfs() {
  local p="$1" t
  while [ -L "$p" ]; do
    t=$(readlink "$p")
    case "$t" in
      /*) p="$ROOTFS$t" ;;
      *)  p="$(dirname "$p")/$t" ;;
    esac
  done
  printf '%s' "$p"
}
SHIM_EFI=$(resolve_in_rootfs "$ROOTFS/usr/lib/shim/shimx64.efi.signed")
GRUB_EFI="$ROOTFS/usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed"
MMX_EFI="$ROOTFS/usr/lib/shim/mmx64.efi"
for f in "$SHIM_EFI" "$GRUB_EFI" "$MMX_EFI"; do
  [ -f "$f" ] || { echo "ERROR: Secure Boot chain file missing: $f" >&2; exit 1; }
done

# Stub config for the signed GRUB: find the ISO by its kernel file and
# hand over to the real menu in /boot/grub/grub.cfg.
cat > "$WORK/esp-grub.cfg" <<'EOF'
search --set=root --file /casper/vmlinuz
set prefix=($root)/boot/grub
configfile ($root)/boot/grub/grub.cfg
EOF

# Loader files inside the ISO filesystem
sudo mkdir -p "$ISODIR/EFI/BOOT" "$ISODIR/.disk"
sudo cp "$SHIM_EFI" "$ISODIR/EFI/BOOT/BOOTX64.EFI"
sudo cp "$GRUB_EFI" "$ISODIR/EFI/BOOT/grubx64.efi"
sudo cp "$MMX_EFI"  "$ISODIR/EFI/BOOT/mmx64.efi"
sudo cp "$WORK/esp-grub.cfg" "$ISODIR/EFI/BOOT/grub.cfg"
echo "34OS v2.1o" | sudo tee "$ISODIR/.disk/info" >/dev/null

# EFI system partition image (FAT16, 6MB) for the appended partition
EFI_IMG="$WORK/efi.img"
rm -f "$EFI_IMG"
dd if=/dev/zero of="$EFI_IMG" bs=1M count=6 2>/dev/null
mformat -i "$EFI_IMG" -v EFIBOOT -T 12288 -h 64 -s 32 ::
mmd -i "$EFI_IMG" ::/EFI ::/EFI/BOOT
mcopy -i "$EFI_IMG" "$SHIM_EFI" ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "$EFI_IMG" "$GRUB_EFI" ::/EFI/BOOT/GRUBX64.EFI
mcopy -i "$EFI_IMG" "$MMX_EFI"  ::/EFI/BOOT/MMX64.EFI
mcopy -i "$EFI_IMG" "$WORK/esp-grub.cfg" ::/EFI/BOOT/GRUB.CFG

# BIOS core image (cdboot.img + GRUB core, prefix /boot/grub)
GRUBPCDIR=/usr/lib/grub/i386-pc
[ -f "$GRUBPCDIR/boot_hybrid.img" ] || GRUBPCDIR="$ROOTFS/usr/lib/grub/i386-pc"
grub-mkimage -O i386-pc -o "$WORK/core.img" -p /boot/grub \
  biosdisk iso9660 part_gpt part_msdos normal configfile linux echo test search
cat "$GRUBPCDIR/cdboot.img" "$WORK/core.img" | sudo tee "$ISODIR/boot/grub/bios.img" >/dev/null

rm -f "$OUT"
xorriso -as mkisofs \
  -iso-level 3 -full-iso9660-filenames \
  -volid "34OS" \
  -o "$OUT" \
  --grub2-mbr "$GRUBPCDIR/boot_hybrid.img" \
  --mbr-force-bootable \
  -partition_offset 16 \
  -eltorito-boot boot/grub/bios.img -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
  -eltorito-alt-boot -e --interval:appended_partition_2_start_0s:count_0s:PTBL -no-emul-boot \
  -append_partition 2 0xef "$EFI_IMG" \
  --protective-msdos-label \
  "$ISODIR"

echo "--- result ---"
du -h "$ISODIR/casper/filesystem.squashfs" "$OUT"
echo "=== 34OS v1 build finished: $(date -Is) ==="
