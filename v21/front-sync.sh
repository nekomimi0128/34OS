#!/bin/bash
# 34os-front-sync: expose newly apt-installed commands on the
# front stage (/usr/local/34os-front). Binaries that existed at
# build time are listed in the baseline and stay hidden unless
# they were already front commands; anything executable that
# appears later in the system bin dirs gets a front symlink.
# Run from apt's DPkg::Post-Invoke hook; safe to run anytime.
FRONT=/usr/local/34os-front
BASELINE=/usr/local/share/34os/front-baseline
mkdir -p "$FRONT" "$(dirname "$BASELINE")"
[ -f "$BASELINE" ] || : > "$BASELINE"
for d in /usr/bin /bin /usr/sbin /sbin; do
  [ -d "$d" ] || continue
  for f in "$d"/*; do
    [ -x "$f" ] || continue
    [ -d "$f" ] && continue
    name=${f##*/}
    if grep -qxF "$f" "$BASELINE"; then continue; fi
    if [ ! -e "$FRONT/$name" ]; then
      ln -s "$f" "$FRONT/$name" 2>/dev/null || true
    fi
  done
done
# Drop front symlinks whose target was uninstalled, but never
# touch links that point at baseline (build-time front) commands.
for l in "$FRONT"/*; do
  [ -L "$l" ] || continue
  target=$(readlink "$l")
  if [ ! -e "$target" ] && ! grep -qxF "$target" "$BASELINE"; then
    rm -f "$l"
  fi
done
exit 0
