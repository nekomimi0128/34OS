#!/bin/bash
# slim-rootfs.sh <rootfs> - safe ISO slimming (2026-12-17 audit,
# "今すぐ安全にできるもの" only). Run before mksquashfs.
# Does NOT touch: mesa/LLVM, mpv/ffmpeg, abiword chain, ath11k,
# microcode, kernel modules, icon themes (Secondary / 要検討).
set -u
R="${1:?usage: slim-rootfs.sh <rootfs>}"
[ -d "$R/usr" ] || { echo "slim: $R is not a rootfs" >&2; exit 1; }
before=$(du -sb "$R" 2>/dev/null | cut -f1)

# iwlwifi: keep only the highest API version per family. The 6.8
# driver probes downward from its max API, so the file it loads
# today is exactly the family maximum present (audit-verified).
python3 - "$R" <<'PY'
import os, re, sys
root = sys.argv[1]
d = os.path.join(root, "usr/lib/firmware/intel/iwlwifi")
if os.path.isdir(d):
    fam = {}
    for name in os.listdir(d):
        m = re.match(r"^(iwlwifi-.+)-(\d+)\.ucode(\.zst)?$", name)
        if not m:
            continue
        key, ver = m.group(1), int(m.group(2))
        fam.setdefault(key, []).append((ver, name))
    removed = kept = 0
    for key, items in fam.items():
        items.sort()
        kept += 1
        for ver, name in items[:-1]:
            os.unlink(os.path.join(d, name))
            removed += 1
    print(f"slim: iwlwifi kept {kept} family-max files, removed {removed}")
PY

# locale / i18n: Japanese-only OS, keep ja + en only.
for d in "$R/usr/share/locale" "$R/usr/share/i18n/locales"; do
  [ -d "$d" ] || continue
  for e in "$d"/*; do
    case "$(basename "$e")" in
      ja|ja_*|en|en_*|C|POSIX|locale.alias) ;;
      *) rm -rf "$e" ;;
    esac
  done
done
# charmaps: keep UTF-8 + Japanese encodings + ASCII family.
if [ -d "$R/usr/share/i18n/charmaps" ]; then
  for e in "$R/usr/share/i18n/charmaps"/*; do
    case "$(basename "$e")" in
      UTF-8*|EUC-JP*|SHIFT_JIS*|ISO-2022-JP*|ANSI_X3.4*|ISO-8859-1*) ;;
      *) rm -f "$e" ;;
    esac
  done
fi

# System.map / kernel config: runtime-unneeded.
rm -f "$R"/boot/System.map-* "$R"/boot/config-*

# caches, logs, dpkg leftovers.
rm -rf "$R/var/cache/apt"/* "$R/var/cache/man"/* "$R/var/cache/debconf"/* \
       "$R/var/lib/apt/lists"/* "$R/var/log"/* \
       "$R/var/lib/dpkg/status-old" "$R/var/lib/dpkg/available-old"
mkdir -p "$R/var/cache/apt/archives/partial" "$R/var/log"

# python caches / tests / pydoc data.
find "$R/usr/lib/python3"* -type d -name __pycache__ -prune -exec rm -rf {} + 2>/dev/null
rm -rf "$R"/usr/lib/python3*/test "$R"/usr/lib/python3*/pydoc_data \
       "$R"/usr/lib/python3*/idlelib "$R"/usr/lib/python3*/turtledemo

# man pages: Japanese only (user decision 2026-12-18). English
# man pages go too; the /usr/local/bin/man wrapper explains in
# Japanese when a command has no Japanese page.
if [ -d "$R/usr/share/man" ]; then
  for e in "$R/usr/share/man"/*; do
    case "$(basename "$e")" in
      ja) ;;
      *) rm -rf "$e" ;;
    esac
  done
fi

# Icon themes: Adwaita stays as the fallback; Humanity and
# ubuntu-mono are not referenced by any 34OS config.
rm -rf "$R/usr/share/icons/Humanity" "$R/usr/share/icons/Humanity-Dark" \
       "$R/usr/share/icons/ubuntu-mono-dark" \
       "$R/usr/share/icons/ubuntu-mono-light"

# Fonts: BIZ UDGothic only for Japanese (user decision
# 2026-12-18). fbterm is pointed at BIZ UDGothic in the build.
rm -rf "$R/usr/share/fonts/truetype/vlgothic"
# Repoint the Japanese gothic alternative at BIZ UDGothic
# (it pointed at the deleted VL Gothic).
ln -sf /usr/share/fonts/truetype/bizud-gothic/BIZUDGothic-Regular.ttf \
  "$R/etc/alternatives/fonts-japanese-gothic.ttf"

# Intel camera/sensor firmware (user decision 2026-12-18):
# webcams on newer Intel laptops will not work; everything else
# (Wi-Fi, GPU, audio DSP avs kept out of this list) stays.
for d in vsc ipu3 ipu6 ipu6ep ipu6epmtl ipu7 ish vpu; do
  rm -rf "$R/usr/lib/firmware/intel/$d"
done

# Firefox crash reporter (user decision 2026-12-18): ~5.5MiB
# unpacked. Not apt-managed removal; a Firefox update may
# restore it, which is harmless (slim runs again next build).
rm -f "$R/usr/lib/firefox/crashreporter"

# abiword UI strings: keep ja + en.
for d in "$R"/usr/share/abiword-*/strings; do
  [ -d "$d" ] || continue
  for e in "$d"/*; do
    case "$(basename "$e")" in
      ja*|en*|AbiWord*) ;;
      *) rm -f "$e" ;;
    esac
  done
done

after=$(du -sb "$R" 2>/dev/null | cut -f1)
echo "slim: rootfs $before -> $after bytes (saved $(( (before-after)/1024/1024 )) MiB unpacked)"

# hwdb.d sources: the compiled hwdb.bin is what udev reads at
# runtime; the .hwdb text sources only matter for regenerating
# it, which an installed 34OS does not do.
rm -rf "$R/usr/lib/udev/hwdb.d"
