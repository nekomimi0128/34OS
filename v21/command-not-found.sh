# 34OS: Japanese message for commands that exist on the system but are
# not on the front stage (PATH is /usr/local/34os-front:/usr/local/bin),
# for commands that do not exist at all, and for syntax errors.
# Includes "did you mean" candidates from the front stage.
# Sourced from bash.bashrc. Final wording decided 2026-12-19:
# 「表舞台にはありません。sudoをつけると引っ張り出せます。」

_34os_candidates() {
  # $1 = typed command. Print up to 3 close front-stage commands.
  local cmd=$1 f name
  local -a hits=()
  for f in /usr/local/34os-front/* /usr/local/bin/*; do
    [ -e "$f" ] || continue
    name=${f##*/}
    case " ${hits[*]} " in *" $name "*) continue ;; esac
    case $name in
      "$cmd"*) hits+=("$name") ;;
      *"$cmd"*) hits+=("$name") ;;
    esac
    [ ${#hits[@]} -ge 3 ] && break
  done
  if [ ${#hits[@]} -eq 0 ]; then
    # one-character-off check (same length, one position differs,
    # or one insertion/deletion) against front-stage names
    for f in /usr/local/34os-front/* /usr/local/bin/*; do
      [ -e "$f" ] || continue
      name=${f##*/}
      case " ${hits[*]} " in *" $name "*) continue ;; esac
      if /usr/bin/awk -v a="$cmd" -v b="$name" 'BEGIN{
        la=length(a); lb=length(b);
        if (la-lb>1 || lb-la>1) exit 1;
        if (la==lb) { d=0; p=0; for(i=1;i<=la;i++) if(substr(a,i,1)!=substr(b,i,1)){d++; if(!p)p=i}
          if(d==1) exit 0;
          # adjacent transposition (hepl -> help)
          if(d==2 && substr(a,p,1)==substr(b,p+1,1) && substr(a,p+1,1)==substr(b,p,1)) exit 0;
          exit 1 }
        # insertion/deletion: walk both, allow one skip
        i=1; j=1; skip=0;
        while(i<=la && j<=lb){
          if(substr(a,i,1)==substr(b,j,1)){i++; j++}
          else if(!skip){skip=1; if(la>lb) i++; else j++}
          else exit 1
        }
        exit 0
      }'; then
        hits+=("$name")
        [ ${#hits[@]} -ge 3 ] && break
      fi
    done
  fi
  if [ ${#hits[@]} -gt 0 ]; then
    echo "もしかして: ${hits[*]}" >&2
  fi
}

command_not_found_handle() {
  local cmd=$1 d
  # Syntax error: characters that cannot appear in a command name.
  case $cmd in
    *[!A-Za-z0-9._+-]*|'')
      echo "エラー: 構文エラーです（$cmd）" >&2
      echo "表舞台のコマンドは help で見られます。" >&2
      return 127
      ;;
  esac
  for d in /usr/bin /bin /usr/sbin /sbin; do
    if [ -x "$d/$cmd" ]; then
      echo "エラー: そのコマンドは表舞台にはありません。sudoをつけると引っ張り出せます。（$cmd）" >&2
      _34os_candidates "$cmd"
      return 127
    fi
  done
  echo "エラー: そのコマンドはありません（$cmd）" >&2
  _34os_candidates "$cmd"
  echo "表舞台のコマンドは help で見られます。" >&2
  return 127
}

# --- All-Japanese error supplement (interactive shells only) ---
# GNU tools and bash already speak Japanese via LANG=ja_JP.UTF-8 when
# their ja translations are present. This covers the cases that stay
# in English or terse: permission denied (126), missing file given
# with a slash (127, handler above is not called for those), and cd.
export LANGUAGE="${LANGUAGE:-ja_JP:ja}"
case $- in
  *i*)
    _34os_err_trap() {
      local rc=$?
      case $rc in
        126) echo "エラー: 権限がありません。実行できませんでした。" >&2 ;;
        127) : ;; # command_not_found_handle already explained in Japanese
      esac
      return $rc
    }
    trap '_34os_err_trap' ERR
    cd() {
      if ! builtin cd "$@" 2>/dev/null; then
        echo "エラー: そのフォルダはありません（${1:-}）" >&2
        return 1
      fi
    }
    ;;
esac
