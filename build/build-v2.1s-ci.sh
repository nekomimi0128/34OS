#!/usr/bin/env bash
# CI rebuild variant of build-v2.1s.sh for GitHub Actions (ubuntu-24.04).
# Differences: WORK under the checkout, upstream Mozilla repo instead of
# the local mozrepo-mirror, asset paths under assets/. Generated 2026-12-28
# to restore an ISO for the record-only v2.1s release; package versions
# and v21 sources are newer than the original build.
# 34OS v2.1s: fixes from v2.1r QEMU verification (2026-12-20):
# (1) poweroff/reboot polkit rule ships in the live image itself
# and install34 rewrites+verifies it with an explicit owner-user
# clause (v2.1r target had empty rules.d, poweroff demanded auth);
# (2) CLI-only purge failed: x11-apps purged at build time stayed
# in install34 list and empty apt lists made apt abort the whole
# purge; install34 now filters to installed packages only;
# (3) apt cache .bin files removed before packing.
# 34OS v2.1s build (v2.2 candidate). Bug-fix release based on
# build-v2.1q.sh, addressing the 2026-12-20 bug hunt
# (your_files/34os-pitch/bug-hunt-20261220.md). Build-side fixes:
# H4 keep x11-utils/x11-xserver-utils (xprop/setxkbmap are used;
# x11-apps stays purged and the dead xmessage fallbacks are gone),
# H5 command-not-found out of profile.d (bash-only syntax),
# H11 fbterm failure fallback (no login loop), M5 root keeps the
# full PATH, M6 default-screen once-per-boot guard keyed by
# boot_id in $HOME, M11 live-only security relaxations listed in
# /usr/local/share/34os/live-only.txt for install34 to tighten,
# noble-security apt pocket added, per-start random hotspot
# password, M12 build lock / rootfs-reuse warning / idempotent
# bash.bashrc appends / strict proc umount + proxy-CA removal /
# libgtk-3-dev purge / ldd check for all five 34OS binaries,
# M15 notice-watch BSOD restart cap + backoff + log rotation,
# M23 firmware trim keeps mediatek/ath9k_htc/qca/ath12k/rtlwifi
# (current-laptop Wi-Fi; ISO grows, see the trim comment),
# M24 Plymouth theme --set + readlink verification, plus the
# low-severity build items (installer.desktop, /etc/legal text,
# NetworkManager enable failure is fatal, Firefox langpack and
# Mozilla key verification, resolv.conf fallback, /dev/null mode,
# root .fbtermrc, sakura font). The embedded install34 heredoc
# is gone: ./install34.sh is copied in at build time instead, so
# the installer has exactly one source. Original v2.1q header:
# 34OS v2.1q build (v2.2 candidate). Based on build-v2.1p.sh;
# changes (2026-12-20, installer removal after install):
# - install34 removes itself, its icon and its help line from the
#   installed target in every form. Astro already hides the
#   installer icon/menu when /usr/local/bin/install34 is absent,
#   so the live session keeps the installer and installed systems
#   do not. Original v2.1p header follows.
# 34OS v2.1p build (v2.2 candidate). Based on build-v2.1m.sh;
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
WORK="${WORK:-$PWD/build-work}"
mkdir -p "$WORK"
# M12: one build at a time per WORK dir. A second concurrent build
# sharing $WORK/rootfs would corrupt both images; fail fast instead.
# (Builds that predate this lock do not hold it, so still do not run
# this next to an old build script pointed at the same WORK.)
exec 9>"$WORK/.build.lock"
if ! flock -n 9; then
  echo "ERROR: another 34OS build is already running in $WORK" >&2
  exit 1
fi
ROOTFS=$WORK/rootfs
ISODIR=$WORK/iso
OUT="${OUT:-34os-v2.1s.iso}"
LOG=build-v2.1s.log

exec > >(tee -a "$LOG") 2>&1
echo "=== 34OS v2.1s build started: $(date -Is) ==="

# 1) base system (minbase) — pass proxy env through sudo for debootstrap's wget
# M12: reusing an old rootfs is supported (incremental rebuilds) but
# must be explicit: packages/files removed from this script since the
# last build would otherwise linger in the image unnoticed.
# FRESH_ROOTFS=1 wipes it and debootstraps from scratch.
if [ "${FRESH_ROOTFS:-0}" = 1 ] && [ -d "$ROOTFS" ]; then
  echo "FRESH_ROOTFS=1: wiping existing rootfs at $ROOTFS"
  sudo rm -rf "$ROOTFS"
elif [ -d "$ROOTFS/bin" ]; then
  echo "WARNING: reusing existing rootfs at $ROOTFS (set FRESH_ROOTFS=1 for a clean debootstrap);" >&2
  echo "WARNING: anything removed from the build script since that rootfs was made may still be in the image" >&2
fi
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
# M11: noble-security was missing, so installed systems never got
# security-pocket updates. (archive.ubuntu.com serves it too.)
echo "deb $MIRROR $SUITE-security main universe" | sudo tee -a "$ROOTFS/etc/apt/sources.list" >/dev/null
echo "34os" | sudo tee "$ROOTFS/etc/hostname" >/dev/null

# v1 branding: show 34OS, not Ubuntu (login banner + release info)
sudo tee "$ROOTFS/etc/issue" >/dev/null <<'EOS'
34OS v2.1s \n \l
EOS
sudo sed -i 's/^NAME=.*/NAME="34OS"/; s/^PRETTY_NAME=.*/PRETTY_NAME="34OS v2.1s"/' "$ROOTFS/etc/os-release"
if [ -f "$ROOTFS/etc/lsb-release" ]; then
  sudo sed -i 's/^DISTRIB_ID=.*/DISTRIB_ID=34OS/; s/^DISTRIB_DESCRIPTION=.*/DISTRIB_DESCRIPTION="34OS v2.1s"/' "$ROOTFS/etc/lsb-release"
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
# Verify the fetched key against the fingerprint Mozilla publishes
# in its own support docs (support.mozilla.org, "Install Firefox on
# Linux"): 35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3. The key's uid
# is "Artifact Registry Repository Signer", not Mozilla, so a uid
# check would be wrong. If Mozilla rotates the key this fails
# loudly; update the pin from Mozilla's docs, do not just accept
# whatever the fetch returned.
MOZKEY_FPR=35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3
MOZKEY_TMP=$(mktemp)
curl -fsSL --connect-timeout 30 --max-time 300 https://packages.mozilla.org/apt/repo-signing-key.gpg -o "$MOZKEY_TMP"
if ! gpg --show-keys --with-fingerprint --with-colons "$MOZKEY_TMP" > /tmp/34os-mozkey.txt 2>/dev/null \
   || ! grep -q "^fpr:::::::::$MOZKEY_FPR:" /tmp/34os-mozkey.txt; then
  echo "ERROR: Mozilla apt signing key fingerprint mismatch (expected $MOZKEY_FPR)" >&2
  gpg --show-keys --with-fingerprint "$MOZKEY_TMP" >&2 || true
  rm -f "$MOZKEY_TMP"
  exit 1
fi
echo "Mozilla apt signing key fingerprint verified: $MOZKEY_FPR"
sudo cp "$MOZKEY_TMP" "$ROOTFS/etc/apt/keyrings/packages.mozilla.org.asc"
rm -f "$MOZKEY_TMP"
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
# laptop needs. The split subpackages are named explicitly so
# they are marked manual: otherwise removing the datacenter
# subpackages drops the linux-firmware meta and the later
# autoremove purges intel-wireless/graphics too (found in the
# 2026-12-20 v2.1q full build: only SOF firmware survived).
in_chroot apt-get install -y --no-install-recommends \
  linux-image-generic linux-firmware firmware-sof-signed live-boot systemd-sysv \
  linux-firmware-intel-wireless linux-firmware-intel-graphics \
  linux-firmware-intel-misc linux-firmware-realtek \
  linux-firmware-broadcom-wireless linux-firmware-mediatek \
  linux-firmware-qualcomm-wireless linux-firmware-marvell-wireless \
  linux-firmware-misc \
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
# M23: fbi + the Recovery screen below are live-only (initramfs,
# live-medium-not-found path). They are listed in
# /usr/local/share/34os/live-only.txt so install34 can strip them
# from installed systems instead of carrying them forever.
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
# Verify the langpack against Mozilla's published SHA256SUMS for
# this exact release when that file is reachable; the XPI is a zip,
# so at minimum prove it is an intact archive before shipping it.
LANGPACK_TMP=$(mktemp)
curl -fsSL --connect-timeout 30 --max-time 300 "https://releases.mozilla.org/pub/firefox/releases/${FFVER}/linux-x86_64/xpi/ja.xpi" -o "$LANGPACK_TMP"
if curl -fsSL --connect-timeout 30 --max-time 300 "https://releases.mozilla.org/pub/firefox/releases/${FFVER}/SHA256SUMS" -o /tmp/34os-ff-sha256sums 2>/dev/null \
   && grep -q 'linux-x86_64/xpi/ja.xpi$' /tmp/34os-ff-sha256sums; then
  want=$(grep 'linux-x86_64/xpi/ja.xpi$' /tmp/34os-ff-sha256sums | awk '{print $1}')
  got=$(sha256sum "$LANGPACK_TMP" | awk '{print $1}')
  if [ "$want" != "$got" ]; then
    echo "ERROR: Firefox ja langpack sha256 mismatch (want $want, got $got)" >&2
    rm -f "$LANGPACK_TMP"
    exit 1
  fi
  echo "Firefox ja langpack sha256 verified against Mozilla SHA256SUMS"
else
  echo "WARNING: Mozilla SHA256SUMS unavailable for $FFVER; falling back to zip integrity check only" >&2
fi
python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1]); bad = z.testzip(); sys.exit(1 if bad else 0)' "$LANGPACK_TMP" \
  || { echo "ERROR: Firefox ja langpack is not an intact zip/XPI" >&2; rm -f "$LANGPACK_TMP"; exit 1; }
sudo cp "$LANGPACK_TMP" "$ROOTFS/usr/lib/firefox/browser/extensions/langpack-ja@firefox.mozilla.org.xpi"
rm -f "$LANGPACK_TMP"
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
# NOTE (low, bug hunt 2026-12-20): icons/settings.png is generated
# at 96x96 while the other icons are 192x192. Astro displays them
# at 48px so there is no visible defect; regenerate settings at
# 192x192 in v21/make-icons.py when that file is next touched.
sudo cp ./v21/make-icons.py "$ROOTFS/tmp/make-icons.py"
in_chroot bash -c 'python3 /tmp/make-icons.py && mkdir -p /usr/share/34os/icons && cp /tmp/icons/firefox.png /tmp/icons/files.png /tmp/icons/terminal.png /tmp/icons/writer.png /tmp/icons/calc.png /tmp/icons/installer.png /tmp/icons/settings.png /usr/share/34os/icons/'
sudo rm -f "$ROOTFS/tmp/make-icons.py"
sudo cp ./v21/greeter.c "$ROOTFS/tmp/greeter.c"
in_chroot bash -c 'gcc -O2 -Wall -Wextra -o /usr/local/bin/34os-greeter /tmp/greeter.c $(pkg-config --cflags --libs x11 xft) -lcrypt'
sudo rm -f "$ROOTFS/tmp/greeter.c"
# M11: the greeter/boot-failed X servers run with -ac (access
# control off). That is deliberate for now: the greeter drops to
# the login user and execs ~/.xinitrc on the same X server, and
# that user has no Xauthority cookie for it. Removing -ac needs a
# cookie hand-off in v21/greeter.c (not a build-script change).
# Until then any local process can talk to that X server; this is
# listed in /usr/local/share/34os/live-only.txt. -nolisten tcp
# keeps it off the network.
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
StartLimitIntervalSec=120
StartLimitBurst=10

[Service]
ExecStart=/usr/bin/xinit /usr/local/bin/34os-bsod --show BOOT-FAILED -- :0 vt1 -ac -nolisten tcp
Restart=on-failure
RestartSec=5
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
# M12: libgtk-3-dev was missing from this purge list, so the GTK
# development package shipped in the image.
in_chroot apt-get remove --purge -y \
  gcc pkg-config libx11-dev libxft-dev libfreetype-dev libimlib2-dev python3-pil libcrypt-dev libgtk-3-dev
in_chroot apt-get autoremove --purge -y
in_chroot dpkg-query -W -f='${Package}\n' | sort > /tmp/34os-pkg-after.txt || true
echo "--- packages removed with the WM toolchain (before/after diff) ---"
comm -23 /tmp/34os-pkg-before.txt /tmp/34os-pkg-after.txt || true
echo "--- packages added vs before (runtime libs only) ---"
comm -13 /tmp/34os-pkg-before.txt /tmp/34os-pkg-after.txt || true
# M12: check every 34OS binary, not just wm/bsod: greeter, settings
# and typewriter link libraries the purge above could have taken.
for b in 34os-wm 34os-bsod 34os-greeter 34os-settings 34os-typewriter; do
  if in_chroot ldd "/usr/local/bin/$b" | grep -q "not found"; then
    echo "ERROR: $b has unresolved libraries after the toolchain purge" >&2
    in_chroot ldd "/usr/local/bin/$b" >&2 || true
    exit 1
  fi
done

# locale: Japanese only
echo "ja_JP.UTF-8 UTF-8" | sudo tee "$ROOTFS/etc/locale.gen" >/dev/null
in_chroot locale-gen ja_JP.UTF-8
echo "LANG=ja_JP.UTF-8" | sudo tee "$ROOTFS/etc/default/locale" >/dev/null

# live user: created at build time (this image has no live-config, so nothing
# would create the account at boot and the getty login could never succeed).
# Login: user / live. Sudo is passwordless.
# M12: on a reused rootfs the live user already exists and a bare
# useradd would kill the build under set -e.
if in_chroot id user >/dev/null 2>&1; then
  echo "live user 'user' already exists in reused rootfs; keeping it"
else
  in_chroot useradd -m -s /bin/bash user
fi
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
  ls / cat / 34man / nano  見る・読む・編集する（manも同じ）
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

# v1.2: installer (install34) - installs the live system to disk.
# v2.1r: single source. The installer used to be embedded here as a
# ~650-line heredoc AND kept as ./install34.sh, two copies that had
# to be edited in lockstep. Now ./install34.sh next to this script
# is copied into the image at build time, so whatever is current in
# the tree is what ships. Nothing else in this script depended on
# the heredoc body (the chmod below and install34's own self-removal
# paths are unchanged).
if [ ! -f ./install34.sh ]; then
  echo "ERROR: ./install34.sh not found next to the build script" >&2
  exit 1
fi
bash -n ./install34.sh || { echo "ERROR: ./install34.sh has a syntax error" >&2; exit 1; }
sudo cp ./install34.sh "$ROOTFS/usr/local/bin/install34"
sudo chmod +x "$ROOTFS/usr/local/bin/install34"
bash -n "$ROOTFS/usr/local/bin/install34" || { echo "ERROR: copied install34 has a syntax error" >&2; exit 1; }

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
# 34man: original manual UI (Japanese pages only, charcoal/gold
# framing, list/search). man is the same UI under the old name.
sudo cp ./v21/34man.sh "$ROOTFS/usr/local/bin/34man"
sudo cp ./v21/34man.sh "$ROOTFS/usr/local/bin/man"
sudo chmod 755 "$ROOTFS/usr/local/bin/34man" "$ROOTFS/usr/local/bin/man"
# Easter egg (added after v2.1p): "34" runs a locomotive.
# Kept in CLI/both forms; GUI-only form removes it with help/gocli
# is NOT done here, the installer form code decides. It lives in
# /usr/local/bin so it is on the front stage but not listed in help.
sudo cp ./v21/easter-34.sh "$ROOTFS/usr/local/bin/34"
sudo chmod 755 "$ROOTFS/usr/local/bin/34"
# M12: bash.bashrc appends below are wrapped in 34OS-BEGIN/END
# markers and stripped before re-appending, so rebuilding on a
# reused rootfs does not stack duplicates. Legacy unmarked lines
# from pre-v2.1r builds are removed too.
if [ -f "$ROOTFS/etc/bash.bashrc" ]; then
  sudo sed -i '/^# 34OS-BEGIN /,/^# 34OS-END /d' "$ROOTFS/etc/bash.bashrc"
  sudo sed -i -e '/34os-command-not-found\.sh/d' \
              -e '/^# 34OS v1: front-stage commands only$/d' \
              -e '/^export PATH="\/usr\/local\/34os-front/d' \
              -e '/^enable -n help$/d' \
              -e '/^# 34OS: fbterm prints its keymap warning/,/^fi$/d' \
              "$ROOTFS/etc/bash.bashrc"
fi
# Japanese command-not-found: back-stage commands get
# 「エラー: そのコマンドは表舞台にはありません」 instead of bash English.
# H5: this file is bash-only (arrays, ERR trap, builtin cd), so it
# must NOT live in /etc/profile.d: /etc/profile sources profile.d
# for dash login shells too, and dash cannot even parse it, which
# breaks "sh -l". It lives under /usr/local/share/34os and is
# sourced only from bash.bashrc, behind an explicit bash check.
sudo mkdir -p "$ROOTFS/usr/local/share/34os"
sudo cp ./v21/command-not-found.sh "$ROOTFS/usr/local/share/34os/command-not-found.sh"
sudo chmod 644 "$ROOTFS/usr/local/share/34os/command-not-found.sh"
sudo rm -f "$ROOTFS/etc/profile.d/34os-command-not-found.sh"
sudo tee -a "$ROOTFS/etc/bash.bashrc" >/dev/null <<'EOFBRC'
# 34OS-BEGIN command-not-found
if [ -n "${BASH_VERSION:-}" ] && [ -f /usr/local/share/34os/command-not-found.sh ]; then
  . /usr/local/share/34os/command-not-found.sh
fi
# 34OS-END command-not-found
EOFBRC
# Default screen after login (both form): ~/.34os-default-screen
# holds cli|gui, set by the installer and the settings app.
# Runs once per boot so CLIに戻る does not bounce straight back.
# M6: the once-per-boot marker used to be /run/34os-default-done-$USER,
# but /run is root-owned 755 and a normal user cannot create files
# there, so the guard never engaged and every tty1 login exec'd
# gogui again (gocli bounced straight back; a broken X looped).
# The marker now lives in $HOME and records the kernel boot_id:
# same boot_id = already ran this boot, stay in CLI; a new boot
# has a new boot_id, so the GUI default applies again. The marker
# is written before exec, so even a failing gogui cannot loop.
sudo tee "$ROOTFS/etc/profile.d/34os-default-screen.sh" >/dev/null <<'EOFDS'
# 34OS: default screen (gui) once per boot; see build script M6.
if [ -z "${DISPLAY:-}" ] && [ "$(/usr/bin/tty 2>/dev/null)" = "/dev/tty1" ] \
   && [ -n "${HOME:-}" ] && [ -x /usr/local/bin/gogui ] && [ -x /usr/local/bin/34os-wm ] \
   && [ "$(cat "$HOME/.34os-default-screen" 2>/dev/null)" = "gui" ]; then
  _34os_boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
  if [ -n "$_34os_boot_id" ] \
     && [ "$(cat "$HOME/.34os-default-done" 2>/dev/null)" != "$_34os_boot_id" ]; then
    printf '%s\n' "$_34os_boot_id" > "$HOME/.34os-default-done" 2>/dev/null
    unset _34os_boot_id
    exec /usr/local/bin/gogui
  fi
  unset _34os_boot_id
fi
EOFDS
# M5: the front-stage PATH is for normal users only. Root keeps the
# full PATH (the comment at the front-stage setup always said so,
# but the export was unconditional, so root recovery shells could
# not find mount/systemctl/...). POSIX sh: profile.d is also read
# by dash login shells.
sudo tee "$ROOTFS/etc/profile.d/34os-path.sh" >/dev/null <<'EOFPATH'
# 34OS: front-stage PATH for normal users; root keeps the full PATH.
if [ "$(/usr/bin/id -u 2>/dev/null)" != "0" ]; then
  PATH="/usr/local/34os-front:/usr/local/bin"
  export PATH
fi
EOFPATH
sudo tee -a "$ROOTFS/etc/bash.bashrc" >/dev/null <<'EOFBRC'
# 34OS-BEGIN front-path
# 34OS: front-stage commands only (root keeps the full PATH)
if [ "$(/usr/bin/id -u 2>/dev/null)" != "0" ]; then
  export PATH="/usr/local/34os-front:/usr/local/bin"
fi
enable -n help
# 34OS-END front-path
EOFBRC

# v1 polish: 34OS login texts (replace the Ubuntu MOTD help text and legal)
# NOTE: /usr/share/doc is deleted by the slimming step below, so
# /etc/legal must not point at /usr/share/doc/*/copyright (it did,
# and the reference was dangling).
printf '34OS本体のライセンスはWTFPLです。好きに改変してもらって構いません。改変版を配布する場合、同じWTFPLを継承してください。\n同梱プログラムのライセンスは各自のものを継承します。\n（各プログラムのライセンスは配布元の表示に従います。容量削減のため /usr/share/doc は同梱していません）\n' | sudo tee "$ROOTFS/etc/legal" >/dev/null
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
# root gets one too: root tty1 logins go through fbterm as well and
# previously fell back to fbterm's defaults (no Japanese font).
printf 'font-names=DejaVu Sans Mono,BIZ UDGothic\nfont-size=15\n' | sudo tee "$ROOTFS/home/user/.fbtermrc" "$ROOTFS/etc/skel/.fbtermrc" "$ROOTFS/root/.fbtermrc" >/dev/null
in_chroot chown user:user /home/user/.fbtermrc
sudo tee "$ROOTFS/etc/profile.d/34os-fbterm.sh" >/dev/null <<'EOF2'
# 34OS: hand tty1 to fbterm so Japanese renders on the console.
# Never when DISPLAY is set: a GUI session (greeter/Astro) already
# owns the screen, and exec'ing fbterm there strands the desktop
# (v2.1l GUI-only black-screen bug).
# H11: fbterm is run, not exec'd. If it dies immediately the old
# exec turned that into a logout, getty respawned, login exec'd
# fbterm again: a black/flickering login loop with no way in.
# Now a quick failure falls through to the plain shell that was
# already logged in, and after 3 quick failures fbterm is skipped
# for the rest of the boot (marker under XDG_RUNTIME_DIR or /tmp).
if [ -z "${DISPLAY:-}" ] && [ "$(/usr/bin/tty)" = "/dev/tty1" ] && [ -z "${FBTERM_STARTED:-}" ] && [ -x /usr/bin/fbterm ] && [ -e /dev/fb0 ]; then
  _34os_fb_fail="${XDG_RUNTIME_DIR:-/tmp}/34os-fbterm-fails-${USER:-$(/usr/bin/id -un 2>/dev/null)}"
  _34os_fb_n=$(cat "$_34os_fb_fail" 2>/dev/null)
  case "$_34os_fb_n" in ''|*[!0-9]*) _34os_fb_n=0 ;; esac
  if [ "$_34os_fb_n" -ge 3 ]; then
    echo "34OS: fbtermの起動に繰り返し失敗したため、通常のコンソールで続行します（/tmp/fbterm-start.log）"
  else
    FBTERM_STARTED=1
    export FBTERM_STARTED
    _34os_fb_t0=$(/usr/bin/date +%s)
    /usr/bin/fbterm -- /usr/local/bin/34os-fbshell 2>/tmp/fbterm-start.log
    _34os_fb_rc=$?
    _34os_fb_dt=$(( $(/usr/bin/date +%s) - _34os_fb_t0 ))
    if [ "$_34os_fb_dt" -ge 5 ]; then
      # A real session happened; leaving fbterm means logout, as
      # with the old exec. Reset the failure count.
      rm -f "$_34os_fb_fail"
      unset _34os_fb_fail _34os_fb_n _34os_fb_t0 _34os_fb_rc _34os_fb_dt
      exit 0
    fi
    _34os_fb_n=$((_34os_fb_n + 1))
    printf '%s\n' "$_34os_fb_n" > "$_34os_fb_fail" 2>/dev/null
    echo "34OS: fbtermの起動に失敗しました（終了コード $_34os_fb_rc）。通常のコンソールで続行します"
    # Do not let the screen-wipe branch below fire in this shell.
    FBTERM_CLEARED=1
    export FBTERM_CLEARED
  fi
  unset _34os_fb_fail _34os_fb_n _34os_fb_t0 _34os_fb_rc _34os_fb_dt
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
# 34OS-BEGIN fbterm-wipe
# 34OS: fbterm prints its keymap warning straight to the terminal before
# the shell starts; clear it once per fbterm session.
if [ -n "${FBTERM_STARTED:-}" ] && [ -z "${FBTERM_CLEARED:-}" ]; then
  FBTERM_CLEARED=1
  export FBTERM_CLEARED
  printf '\033[H\033[2J'
fi
# 34OS-END fbterm-wipe
EOF3



# v2.1f: fbterm from the login screen on tty1 (getty drop-in).
sudo tee "$ROOTFS/usr/local/bin/34os-login-fbterm" >/dev/null <<'EOF2'
#!/bin/sh
# 34OS: tty1 login inside fbterm (see the getty override below).
# v2.1g: keep kernel messages off the console once fbterm owns it;
# late kernel writes garble fbterm's bottom rows (v2.1f real-
# hardware report: the bottom-right of the console was wrong).
# H11: fbterm is run, not exec'd. An instantly-dying fbterm used
# to make getty respawn straight into the same failure (login
# loop, black/flickering screen). A quick failure now falls back
# to a plain agetty login on the same tty, and after 3 quick
# failures in a boot fbterm is skipped until reboot (marker in
# /run, which this root-owned script can write).
/bin/dmesg -n 1 2>/dev/null || true
FAIL_FILE=/run/34os-fbterm-login-fails
fails=$(cat "$FAIL_FILE" 2>/dev/null)
case "$fails" in ''|*[!0-9]*) fails=0 ;; esac
if [ -e /dev/fb0 ] && [ -x /usr/bin/fbterm ] && [ "$fails" -lt 3 ]; then
  FBTERM_STARTED=1
  export FBTERM_STARTED
  t0=$(/usr/bin/date +%s)
  /usr/bin/fbterm -- /bin/login
  rc=$?
  dt=$(( $(/usr/bin/date +%s) - t0 ))
  if [ "$dt" -ge 5 ]; then
    # Normal login session ran and ended; let getty respawn us.
    rm -f "$FAIL_FILE"
    exit 0
  fi
  fails=$((fails + 1))
  printf '%s\n' "$fails" > "$FAIL_FILE" 2>/dev/null
  echo "34OS: fbtermの起動に失敗しました（終了コード $rc）。通常のログイン画面に切り替えます" > /dev/tty1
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
  # M12: this must not fail silently. If update-ca-certificates
  # fails, the sandbox MITM proxy CA stays trusted in the shipped
  # image; stop the build instead of shipping that.
  if ! in_chroot update-ca-certificates; then
    echo "ERROR: update-ca-certificates failed after removing the build proxy CA; refusing to ship" >&2
    exit 1
  fi
  if [ -e "$ROOTFS/etc/ssl/certs/build-egress-ca.pem" ]; then
    echo "ERROR: build proxy CA still linked in /etc/ssl/certs; refusing to ship" >&2
    exit 1
  fi
fi
# v2.1b: a comment-only resolv.conf leaves the live system with no DNS
# (Firefox could connect but never resolve names on real hardware).
# Ship a fallback nameserver; NetworkManager overwrites this when it
# manages a connection.
# Reviewed (low, bug hunt): a static public resolver is only a
# fallback. NetworkManager rewrites /etc/resolv.conf for managed
# connections, so DHCP-provided DNS wins whenever NM is in charge;
# this file matters only before/without NM. Two providers so one
# being unreachable does not kill name resolution entirely.
printf '# managed by the system (NetworkManager overwrites this)\nnameserver 8.8.8.8\nnameserver 1.1.1.1\n' | sudo tee "$ROOTFS/etc/resolv.conf" >/dev/null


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
# Theme files copied from the build tree can land root-only (640);
# plymouthd runs as root, but make them plainly readable anyway.
sudo chmod 644 "$ROOTFS/usr/share/plymouth/themes/34os/"*
sudo mkdir -p "$ROOTFS/etc/alternatives"
in_chroot update-alternatives --install /usr/share/plymouth/themes/default.plymouth default.plymouth /usr/share/plymouth/themes/34os/34os.plymouth 100
# M24: --install alone does not select the theme: priority 100 only
# wins in auto mode against lower priorities, and nothing verified
# the result, so an ISO could ship with another theme selected.
# Force the selection and verify both symlink hops.
in_chroot update-alternatives --set default.plymouth /usr/share/plymouth/themes/34os/34os.plymouth
if [ "$(readlink "$ROOTFS/etc/alternatives/default.plymouth" 2>/dev/null)" != "/usr/share/plymouth/themes/34os/34os.plymouth" ]; then
  echo "ERROR: Plymouth default theme is not 34os after --set" >&2
  ls -l "$ROOTFS/usr/share/plymouth/themes/default.plymouth" "$ROOTFS/etc/alternatives/default.plymouth" >&2 || true
  exit 1
fi
echo "Plymouth default theme verified: 34os"

# xz-compressed initramfs: a smaller live initrd for some boot CPU.
sudo printf 'COMPRESS=xz\n' | sudo tee "$ROOTFS/etc/initramfs-tools/conf.d/34os-compress.conf" >/dev/null
in_chroot update-initramfs -u || true

# ============ v2: GUI pack configuration ============
# NetworkManager on (Wi-Fi + hotspot are operated from the tray)
# Low (bug hunt): do not swallow this. A silently disabled
# NetworkManager ships as "no network management" with no clue why.
in_chroot systemctl enable NetworkManager
if [ ! -L "$ROOTFS/etc/systemd/system/multi-user.target.wants/NetworkManager.service" ] \
   && [ ! -L "$ROOTFS/etc/systemd/system/dbus-org.freedesktop.NetworkManager.service" ]; then
  echo "ERROR: NetworkManager enable did not create its wanted-by symlink" >&2
  exit 1
fi

# Xorg.wrap only lets "console users" run X, but a session inside fbterm
# has a pty as its controlling terminal, so the check fails. 34OS is a
# single-user system: allow any local user to start the X server.
# M11: anybody+root-rights is a real relaxation (any local user can
# start a root X server). It is kept because the fbterm session's
# controlling terminal is a pty, so allowed_users=console rejects
# gogui/startx from the normal CLI path, live and installed alike.
# Listed in live-only.txt so install34 can revisit it if the
# session path changes; do not tighten it here blind.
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

# v2.1s: poweroff/reboot rule ships in the live image too, so the
# installed target inherits it by copy even if install34's rewrite
# is skipped; install34 rewrites it with an explicit owner clause
# and verifies it. v2.1r verification found rules.d empty on the
# installed target and systemctl poweroff demanding polkit auth
# (Astro menu uses the same path). Local active sessions and the
# sudo group may power off / reboot without a password prompt;
# this is a single-user OS.
sudo tee "$ROOTFS/etc/polkit-1/rules.d/49-34os-power.rules" >/dev/null <<'EOF34PW'
// 34OS: let the owner reboot / power off from the desktop or
// terminal without a password prompt (Astro menu, systemctl).
polkit.addRule(function(action, subject) {
    if ((action.id == "org.freedesktop.login1.reboot" ||
         action.id == "org.freedesktop.login1.reboot-multiple-sessions" ||
         action.id == "org.freedesktop.login1.poweroff" ||
         action.id == "org.freedesktop.login1.poweroff-multiple-sessions" ||
         action.id == "org.freedesktop.login1.halt" ||
         action.id == "org.freedesktop.login1.halt-multiple-sessions") &&
        (subject.isInGroup("sudo") || (subject.local && subject.active))) {
        return polkit.Result.YES;
    }
});
EOF34PW
sudo chmod 644 "$ROOTFS/etc/polkit-1/rules.d/49-34os-power.rules"

# v2.1b: on real hardware the rule above alone did not stop NM denials,
# so NetworkManager's polkit checks are disabled outright. The live user
# already has passwordless sudo; 34OS is a single-user live OS.
# M11: on an installed system this means any local user can change
# network settings without authentication. The file is a single
# drop-in (20-34os-auth.conf) precisely so install34 can delete it
# on the target, where the real user has a password for polkit
# prompts; it is listed in live-only.txt. The sudo-group polkit
# rule above is the narrower mechanism and can stay.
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
# M11: no fixed password. The old hardcoded 34os1234 was the same
# on every machine and readable in the public source. A fresh
# random password is generated per start and shown by notify()
# below, so the user still learns it from the screen. (It still
# passes through nmcli's argv, visible in ps while nmcli runs;
# nmcli has no stdin password path for hotspot creation.)
PASS=""
notify() {
  # xmessage fallback removed in v2.1r: x11-apps is purged (H4),
  # so that branch was dead code. gxmessage or plain echo.
  if [ -n "${DISPLAY:-}" ] && [ -x /usr/bin/gxmessage ]; then
    /usr/bin/gxmessage -center "$1" &
  else
    echo "$1"
  fi
}
case "${1:-}" in
  on)
    DEV=$(/usr/bin/nmcli -t -f DEVICE,TYPE device 2>/dev/null | /usr/bin/awk -F: '$2=="wifi"{print $1; exit}')
    if [ -z "$DEV" ]; then notify "エラー [WIFI_ADAPTER_NOT_FOUND]: Wi-Fiアダプタが見つからないので、ホットスポットは使えません。"; exit 1; fi
    PASS=$(/usr/bin/tr -dc 'a-z0-9' < /dev/urandom | /usr/bin/head -c 12)
    if [ "${#PASS}" -lt 8 ]; then notify "ホットスポットのパスワード生成に失敗しました。"; exit 1; fi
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
# xmessage fallback removed in v2.1r: x11-apps is purged (H4).
notify() { if [ -x /usr/bin/gxmessage ]; then /usr/bin/gxmessage -center "$1" & fi; }
# M15: /tmp is tmpfs (RAM). Keep the BSOD log bounded: rotate at
# 256KB, keep one old file, so the pair never exceeds ~512KB.
rotate_bsod_log() {
  _sz=$(/usr/bin/stat -c %s /tmp/34os-bsod.log 2>/dev/null || echo 0)
  case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
  if [ "$_sz" -gt 262144 ]; then
    /bin/mv -f /tmp/34os-bsod.log /tmp/34os-bsod.log.1 2>/dev/null
    : > /tmp/34os-bsod.log 2>/dev/null
  fi
}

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
# M15: cap rapid restarts with backoff. A BSOD binary that dies
# instantly used to relaunch every 2s forever, growing the tmpfs
# log without bound. A run that stays up >=30s resets the count;
# 10 rapid failures in a row stop supervision (logged) instead of
# spinning. Backoff doubles 2s -> 60s cap between rapid failures.
rapid=0
backoff=2
while true; do
rotate_bsod_log
t0=$(/usr/bin/date +%s)
/usr/local/bin/34os-bsod "$BOOTDEV" >>/tmp/34os-bsod.log 2>&1
dt=$(( $(/usr/bin/date +%s) - t0 ))
if [ ! -e "$BOOTDEV" ]; then
echo "34os-notice-watch: boot device $BOOTDEV disappeared, showing stop screen" >>/tmp/34os-bsod.log
rotate_bsod_log
/usr/local/bin/34os-bsod --show USB-REMOVED >>/tmp/34os-bsod.log 2>&1
break
fi
if [ "$dt" -ge 30 ]; then
rapid=0
backoff=2
sleep 2
else
rapid=$((rapid + 1))
echo "34os-notice-watch: stop screen exited after ${dt}s (rapid failure $rapid/10), retry in ${backoff}s" >>/tmp/34os-bsod.log
if [ "$rapid" -ge 10 ]; then
echo "34os-notice-watch: stop screen keeps dying immediately; giving up supervision" >>/tmp/34os-bsod.log
break
fi
sleep "$backoff"
backoff=$((backoff * 2))
[ "$backoff" -gt 60 ] && backoff=60
fi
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
rotate_bsod_log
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
    # Quote the path for the shell Fluxbox runs, and strip menu
    # metacharacters from the label, so filenames with spaces or
    # parentheses cannot break (or inject into) the menu.
    qf=$(printf '%s' "$f" | sed "s/'/'\\\\''/g")
    lbl=$(wp_label "$f" | tr -d '(){}')
    echo "    [exec] ($lbl) {/usr/bin/pcmanfm --set-wallpaper '$qf'}"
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
  # .xinitrc runs under /bin/sh (dash), so no mapfile/arrays here.
  # Marker format: one argument per line (browser writes it with
  # printf '%s\n' "$@"; zero arguments leave one empty line).
  (
    set --
    while IFS= read -r _a || [ -n "$_a" ]; do
      [ -n "$_a" ] && set -- "$@" "$_a"
    done < "$HOME/.34os-autostart-browser"
    rm -f "$HOME/.34os-autostart-browser"
    sleep 3
    exec /usr/local/bin/browser "$@"
  ) &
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
  # sakura had no font config, so it fell back to a default that
  # may not cover Japanese; pin BIZ UDGothic like fbterm/GUI.
  sudo mkdir -p "$D/.config/sakura"
  sudo tee "$D/.config/sakura/sakura.conf" >/dev/null <<'EOF2'
[sakura]
font=BIZ UDGothic 12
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
# Low (bug hunt): installer.desktop never existed, so the Fluxbox/
# PCManFM desktop had no installer icon and install34's removal of
# it was a no-op. Create it on the Desktop only (not in
# /usr/share/applications): install34 already deletes exactly
# these two Desktop copies from the installed target.
for D in "$ROOTFS/etc/skel/Desktop" "$ROOTFS/home/user/Desktop"; do
  sudo tee "$D/installer.desktop" >/dev/null <<'EOFINST'
[Desktop Entry]
Type=Application
Name=インストーラー
Comment=34OSをディスクにインストールする
Exec=/usr/bin/sakura -e /usr/local/bin/install34
Icon=/usr/share/34os/icons/installer.png
Terminal=false
Categories=System;
EOFINST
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
# M23: the keep-list was too aggressive for current laptops. It
# deleted mediatek/ (MT7921/MT7922/MT7925, the common AMD-laptop
# Wi-Fi), ath9k_htc/ (USB Atheros), qca/ (Qualcomm BT/Wi-Fi blobs
# ath10k/11k/12k load), ath12k/ (Wi-Fi 7) and rtlwifi/ (older
# Realtek PCIe), so those machines booted with dead Wi-Fi. They
# are kept now. Size cost, estimated from the upstream tree (not
# measured in a build yet): roughly +60-100MB uncompressed in the
# rootfs, most of it mediatek/, for an ISO increase of roughly
# +20-40MB after xz (firmware blobs are already .zst-compressed,
# so squashfs gains less than usual). Verify against the real
# rootfs/ISO sizes printed at the end of the first v2.1r build.
if [ -d "$ROOTFS/usr/lib/firmware" ]; then
  sudo find "$ROOTFS/usr/lib/firmware" -mindepth 1 -maxdepth 1 \
    ! -name 'rtl_nic' ! -name 'iwlwifi-*' ! -name 'intel' \
    ! -name 'rtw88' ! -name 'rtw89' ! -name 'ath10k' ! -name 'ath11k' \
    ! -name 'ath12k' ! -name 'ath9k_htc' ! -name 'qca' \
    ! -name 'mediatek' ! -name 'rtlwifi' \
    ! -name 'brcm' ! -name 'e100' ! -name 'tigon' \
    ! -name 'cirrus' ! -name 'realtek' ! -name 'i915' \
    -exec rm -rf {} +
fi

# v2.1l safe slimming (2026-12-17 audit): iwlwifi family-max only,
# locale/i18n ja+en, System.map, caches/logs, python caches/tests,
# non-ja/en man + abiword strings; binutils orphan purge; then
# regenerate initrd so firmware slimming + COMPRESS=xz take effect.
in_chroot apt-get purge -y binutils binutils-x86-64-linux-gnu binutils-common libbinutils libctf0 libctf-nobfd0 libgprofng0 libsframe1 || true
# x11-apps (xeyes/xcalc/xclock/xmessage) removed per user
# decision; the xmessage fallbacks in 34os-hotspot and
# 34os-notice-watch were removed with it (H4: dead code).
# x11-utils and x11-xserver-utils STAY (H4): 34os-notice-watch
# waits for the WM with xprop (x11-utils) and .xinitrc plus the
# greeter set the JIS layout with setxkbmap (x11-xserver-utils).
# Purging them cost a 10s warning delay and could leave the
# greeter on a US layout, where symbol passwords type wrong.
# cpp stays as x11-xserver-utils' dependency. Keeping these two
# packages vs v2.1q adds an estimated few MB to the ISO.
# apulse/alsa stay (audio).
in_chroot apt-get purge -y x11-apps || true
in_chroot apt-get autoremove --purge -y || true
for x in xprop setxkbmap; do
  if [ ! -x "$ROOTFS/usr/bin/$x" ]; then
    echo "ERROR: /usr/bin/$x missing after slimming purge (H4 regression)" >&2
    exit 1
  fi
done
sudo bash ./v21/slim-rootfs.sh "$ROOTFS"
in_chroot update-initramfs -u
# v2.1s size: apt cache indexes (~3.7MB in v2.1r) regenerate on
# first apt use; do not ship them.
sudo rm -f "$ROOTFS/var/cache/apt/pkgcache.bin" \
           "$ROOTFS/var/cache/apt/srcpkgcache.bin"
sudo rm -rf "$ROOTFS/var/cache/apt/archives"/*.deb 2>/dev/null || true

# M11/M23: one explicit list of live-only relaxations and payload
# so install34 (single source: ./install34.sh) can strip/tighten
# them on the installed target instead of each being rediscovered.
# This file itself is documentation for the installer; keep it in
# sync when adding live-only behaviour.
sudo mkdir -p "$ROOTFS/usr/local/share/34os"
sudo tee "$ROOTFS/usr/local/share/34os/live-only.txt" >/dev/null <<'EOFLIVE'
# 34OS live-only items: present in the live image for convenience,
# to be removed or tightened by install34 on the installed target.
# One path per line; comments explain why each exists live.
/etc/NetworkManager/conf.d/20-34os-auth.conf
#   auth-polkit=false: live user has no root password for prompts.
#   Delete on target; polkit rule below is the narrower mechanism.
/etc/polkit-1/rules.d/49-34os-network.rules
#   sudo-group may manage NetworkManager without a prompt. May stay.
/etc/X11/Xwrapper.config
#   allowed_users=anybody + needs_root_rights=yes: fbterm pty
#   sessions are not "console users" for startx. Revisit only if
#   the session path changes; tightening blind breaks gogui.
/etc/systemd/system/34os-greeter.service
/etc/systemd/system/34os-boot-failed.service
#   X runs with -ac (no access control): greeter session user has
#   no Xauthority cookie. Needs a greeter.c cookie hand-off first.
/etc/sudoers.d/34os
#   NOPASSWD sudo for the live user. Must not survive install.
/usr/local/bin/install34
/etc/skel/Desktop/installer.desktop
#   The installer itself (install34 already removes these).
/usr/share/34os/34os-recovery
/usr/share/34os/recovery.png
/etc/initramfs-tools/hooks/34os-recovery
#   Live-medium-not-found Recovery screen + fbi package: only the
#   live initramfs path uses them. Strip on target (and fbi) so
#   update-initramfs stops carrying them.
/usr/local/bin/34os-hotspot
#   Hotspot helper; password is random per start since v2.1r.
EOFLIVE
sudo chmod 644 "$ROOTFS/usr/local/share/34os/live-only.txt"

# M23: build-only apt config must not ship. 99build-proxy is removed
# earlier; 99build-timeouts was forgotten and reached installed
# systems. Remove it here, after the last apt run above.
sudo rm -f "$ROOTFS/etc/apt/apt.conf.d/99build-timeouts" \
           "$ROOTFS/etc/apt/apt.conf.d/99build-proxy"

# unmount /proc and empty the fake /dev/null before measuring / packing
# M12: a failed proc umount must stop the build: packing with proc
# still mounted bakes a live procfs view into the squashfs (or
# fails obscurely inside mksquashfs).
if sudo mountpoint -q "$ROOTFS/proc"; then
  if ! sudo umount "$ROOTFS/proc"; then
    echo "ERROR: could not unmount $ROOTFS/proc; refusing to pack" >&2
    exit 1
  fi
fi
if sudo mountpoint -q "$ROOTFS/proc"; then
  echo "ERROR: $ROOTFS/proc is still mounted; refusing to pack" >&2
  exit 1
fi
# The build-time /dev/null is a regular file (sandbox cannot mknod)
# made 666 so chroot writes work. devtmpfs covers it at boot, but
# do not ship a world-writable regular file as /dev/null: empty it
# and drop it to 644. The next build re-raises it to 666 at start.
if [ -f "$ROOTFS/dev/null" ]; then
  sudo truncate -s 0 "$ROOTFS/dev/null"
  sudo chmod 644 "$ROOTFS/dev/null"
fi

echo "--- rootfs size (uncompressed) ---"
sudo du -sh "$ROOTFS" || true

# 4) squashfs + kernel/initrd for live boot
mkdir -p "$ISODIR/casper" "$ISODIR/boot/grub"
sudo rm -f "$ISODIR/casper/filesystem.squashfs"
# -noappend on both attempts (M12) plus removing any partial file
# before the fallback, so a failed first pass can never be appended
# to or mistaken for a finished squashfs.
if ! sudo mksquashfs "$ROOTFS" "$ISODIR/casper/filesystem.squashfs" -comp xz -b 1048576 -processors 1 -noappend -wildcards -e "boot/vmlinuz-*" "boot/initrd.img-*"; then
  echo "mksquashfs with exclusions failed; retrying without exclusions" >&2
  sudo rm -f "$ISODIR/casper/filesystem.squashfs"
  sudo mksquashfs "$ROOTFS" "$ISODIR/casper/filesystem.squashfs" -comp xz -b 1048576 -processors 1 -noappend
fi

VMLINUZ=$(ls "$ROOTFS"/boot/vmlinuz-* | sort -V | tail -1)
INITRD=$(ls "$ROOTFS"/boot/initrd.img-* | sort -V | tail -1)
sudo cp "$VMLINUZ" "$ISODIR/casper/vmlinuz"
sudo cp "$INITRD" "$ISODIR/casper/initrd.img"
sudo chown -R "$(id -u):$(id -g)" "$ISODIR"

cat > "$ISODIR/boot/grub/grub.cfg" <<'EOF'
set default=0
set timeout=5
menuentry "34OS v2.1s (live)" {
  linux /casper/vmlinuz boot=live live-media-path=/casper hostname=34os locales=ja_JP.UTF-8 splash quiet loglevel=0 ---
  initrd /casper/initrd.img
}
EOF
echo "34OS v2.1s" > "$ISODIR/README.txt"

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
echo "34OS v2.1s" | sudo tee "$ISODIR/.disk/info" >/dev/null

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
echo "=== 34OS v2.1s build finished: $(date -Is) ==="
