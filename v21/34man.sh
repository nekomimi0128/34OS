#!/bin/bash
# 34man: 34OS original manual UI.
# Japanese pages only, charcoal (#343434) / gold (#D9A834) framing.
# Usage:
#   34man            list Japanese manual pages
#   34man <command>  show the Japanese page for <command>
#   34man -k <word>  search page names containing <word>
#   man is an alias of 34man (same file installed under both names).

GOLD=$'\033[38;5;178m'
CHAR=$'\033[48;5;236m'
WHITE=$'\033[38;5;255m'
RESET=$'\033[0m'
if [ ! -t 1 ]; then GOLD=""; CHAR=""; WHITE=""; RESET=""; fi

header() {
  printf '%s%s 34man %s 34OS 日本語マニュアル %s\n' "$CHAR" "$GOLD" "$WHITE" "$RESET"
  printf '%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$GOLD" "$RESET"
}
footer() {
  printf '%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$GOLD" "$RESET"
  printf '34man / 34OS TopNumber / バカ軽いOS。\n'
}

list_pages() {
  header
  echo "収録している日本語マニュアル:"
  local d f n count=0
  for d in /usr/share/man/ja/man1 /usr/share/man/ja/man8; do
    [ -d "$d" ] || continue
    for f in "$d"/*; do
      [ -e "$f" ] || continue
      n=${f##*/}; n=${n%.gz}; n=${n%.*}
      printf '  %s\n' "$n"
      count=$((count + 1))
    done
  done
  [ "$count" -eq 0 ] && echo "  （まだ収録がありません）"
  echo "見る: 34man <コマンド名> / 探す: 34man -k <言葉>"
  footer
}

case "${1:-}" in
  "")
    list_pages
    ;;
  -k|--search)
    header
    if [ -z "${2:-}" ]; then
      echo "エラー: 探す言葉を入れてください（例: 34man -k ls）" >&2
      footer
      exit 1
    fi
    found=0
    for d in /usr/share/man/ja/man1 /usr/share/man/ja/man8; do
      [ -d "$d" ] || continue
      for f in "$d"/*"$2"*; do
        [ -e "$f" ] || continue
        n=${f##*/}; n=${n%.gz}; n=${n%.*}
        printf '  %s\n' "$n"
        found=1
      done
    done
    [ "$found" -eq 0 ] && echo "「$2」を含む日本語マニュアルはありません。"
    footer
    ;;
  -h|--help|help)
    header
    cat <<'EOT'
使い方:
  34man            日本語マニュアルの一覧
  34man <コマンド>  そのコマンドの日本語マニュアル
  34man -k <言葉>   名前に言葉を含むページを探す
man コマンドも同じ画面になります。
EOT
    footer
    ;;
  -*)
    # Unknown options go to man-db, with a Japanese note on failure.
    if ! /usr/bin/man "$@"; then
      echo "エラー: その使い方は34manにはありません。34man --help を見てください。" >&2
      exit 1
    fi
    ;;
  *)
    page=$1
    if MANPAGER=cat /usr/bin/man "$page" >/tmp/.34man.$$ 2>/dev/null; then
      {
        header
        printf '%s の早見表\n' "$page"
        # One-line summary from the NAME section, if present.
        /usr/bin/awk '
          /^名前|^NAME/ { getline; sub(/^[ \t]+/,""); print "  " $0; exit }
        ' /tmp/.34man.$$
        echo "使い方:"
        /usr/bin/awk '
          /^書式|^SYNOPSIS/ { f=1; next }
          f && /^[^ \t]/ { exit }
          f && NF { sub(/^[ \t]+/,"  "); print; c++; if (c>=3) exit }
        ' /tmp/.34man.$$
        echo "オプション早見表:"
        # Option lines (-a, --all, -a, --all ...) with the first
        # description line, squeezed to one short line each.
        /usr/bin/awk '
          function clean(s){ gsub(/[ \t]+/," ",s); sub(/^ /,"",s); sub(/ $/,"",s); return s }
          /^[ \t]+-[A-Za-z0-9]/ {
            line=$0; sub(/^[ \t]+/,"",line)
            opt=clean(line)
            # description may be on the same line after 2+ spaces
            desc=""
            if (match(line, /  +[^ ]/)) {
              desc=clean(substr(line, RSTART))
              opt=clean(substr(line, 1, RSTART))
            }
            if (desc=="") {
              if ((getline line) > 0) desc=clean(line)
            }
            if (length(desc) > 42) desc=substr(desc,1,42) "…"
            if (!(opt in seen)) { seen[opt]=1; printf "  %-22s %s\n", opt, desc; n++ }
            if (n>=40) exit
          }
          END { if (n==0) print "  （オプションの記載が見つかりません）" }
        ' /tmp/.34man.$$
        echo "詳しくは裏のmanページ本文へ。ここは早見表だけです。"
        footer
      } | if [ -t 1 ] && command -v less >/dev/null 2>&1; then
            less -R
          else
            cat
          fi
      rm -f /tmp/.34man.$$
    else
      rm -f /tmp/.34man.$$
      header
      echo "「$page」の日本語マニュアルはありません。"
      echo "34OSの34manは日本語ページだけを収録しています。"
      echo "一覧は 34man、探すのは 34man -k <言葉>、概要は help を見てください。"
      footer
      exit 1
    fi
    ;;
esac
