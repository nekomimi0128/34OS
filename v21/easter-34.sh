#!/bin/sh
# 34OS easter egg: type "34" in a terminal and a locomotive runs.
# POSIX sh only (dash-safe). No external commands beyond sleep/printf.
# Non-tty (pipe/redirect): print the locomotive once, no animation.

loco() {
  # $1 = left padding (spaces)
  pad=$1
  printf '%s        ====        ________                ___________\n' "$pad"
  printf '%s   _D _|  |_______/        \\__I_I_____===__|_________| \n' "$pad"
  printf '%s    |(_)---  |   H\\________/ |   |        =|___ ___|   \n' "$pad"
  printf '%s    /     |  |   H  |  |     |   |         ||_| |_||   \n' "$pad"
  printf '%s   |      |  |   H  |__--------------------| [___] |   \n' "$pad"
  printf '%s   | ________|___H__/__|_____/[][]~\\_______|       |   \n' "$pad"
  printf '%s   |/ |   |-----------I_____I [][] []  D   |=======|__ \n' "$pad"
  printf '%s __/ =| o |=-~~\\  /~~\\  /~~\\  /~~\\ ____Y___________|__ \n' "$pad"
  printf '%s|/-=|___|=    ||    ||    ||    |_____/~\\___/        \n' "$pad"
  printf '%s \\_/      \\O=====O=====O=====O_/      \\_/            \n' "$pad"
  printf '%s   34OS  TopNumber  バカ軽いOS。\n' "$pad"
}

if [ ! -t 1 ]; then
  loco ""
  exit 0
fi

# Animate right-to-left like sl, then restore the prompt area.
cols=${COLUMNS:-80}
case $cols in *[!0-9]*|'') cols=80 ;; esac
[ "$cols" -gt 40 ] || cols=40
i=$cols
while [ "$i" -ge 0 ]; do
  pad=""
  n=$i
  while [ "$n" -gt 0 ]; do pad="$pad "; n=$((n - 4)); done
  printf '\033[H\033[2J'
  loco "$pad"
  /usr/bin/sleep 0.05 2>/dev/null || /usr/bin/sleep 1
  i=$((i - 4))
done
printf '\n'
