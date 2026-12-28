#!/bin/bash
# man wrapper: 34OS ships Japanese man pages only. When a
# command has no Japanese page, explain that in Japanese
# instead of man-db's English "No manual entry".
if /usr/bin/man "$@"; then
  exit 0
fi
rc=$?
# Only translate the common no-page case; other failures
# (bad options etc.) keep man-db's own message above.
for a in "$@"; do
  case "$a" in
    -*) ;;
    *)
      echo "「$a」の日本語マニュアルはありません。"
      echo "34OSのmanは日本語ページだけを収録しています。使い方の概要は help コマンドを見てください。"
      exit "$rc"
      ;;
  esac
done
exit "$rc"
