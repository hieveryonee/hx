# hx.bash — source this file from an interactive bash session.
# Sessions live in tmux and survive SSH disconnects / closed terminal windows.

export HX_BIN_DIR="${HX_BIN_DIR:-$HOME/.local/bin}"
export HX_DESC_BIN="${HX_DESC_BIN:-$HX_BIN_DIR/hx-desc}"

_hx_tmux() {
  if [ -n "${HX_TMUX:-}" ]; then printf '%s' "$HX_TMUX"
  elif command -v tmux >/dev/null 2>&1; then command -v tmux
  else printf '%s' "$HOME/.local/bin/tmux"
  fi
}
_hx_pick() { "${HX_PICK_BIN:-$HX_BIN_DIR/hx-pick}" "$@"; }
_hx_desc() { "${HX_DESC_BIN:-$HX_BIN_DIR/hx-desc}" "$@"; }
_hx_cur() {
  if [ -n "${TMUX:-}" ]; then "$(_hx_tmux)" display -p '#{session_name}' 2>/dev/null; fi
}

_hx_popup_cmd() {
  local cmd arg qarg qargs=''
  printf -v cmd '%q' "${HX_PICK_BIN:-$HX_BIN_DIR/hx-pick}"
  for arg in "$@"; do printf -v qarg '%q' "$arg"; qargs+=" $qarg"; done
  printf '%s%s' "$cmd" "$qargs"
}

_hx_picker() {
  local t; t=$(_hx_tmux)
  if [ -n "${TMUX:-}" ]; then
    "$t" display-popup -E -w 92% -h 72% -T ' hx · 会话 ' "$(_hx_popup_cmd)"
  else
    _hx_pick
  fi
}

_hx_go() {
  local t; t=$(_hx_tmux)
  if [ -n "${TMUX:-}" ]; then "$t" switch-client -t "$1" 2>/dev/null || "$t" attach -t "$1"
  else "$t" attach -t "$1"; fi
}

_hx_new() {
  local t n d
  t=$(_hx_tmux); n=${1:-$(basename "$PWD")}; d=${2:-$PWD}
  case "$n" in
    ''|/) n=main ;;
    -*) echo "会话名不能以 - 开头"; return 1 ;;
    q|quit|exit) echo "\"$n\" 是保留字（等同 hx -q），换个名字"; return 1 ;;
    *[!0-9]*) ;;
    *) echo "会话名不能是纯数字（会和 hx <编号> 撞）"; return 1 ;;
  esac
  if "$t" has-session -t "$n" 2>/dev/null; then _hx_go "$n"; return; fi
  "$t" new-session -d -s "$n" -c "$d" -- "${SHELL:-/bin/bash}" || return 1
  _hx_go "$n"
}

_hx_resolve() {
  case "$1" in
    ''|*[!0-9]*) printf '%s' "$1"; return 0 ;;
    *) local nm; nm=$(_hx_pick --name "$1") || return 1; printf '%s' "$nm" ;;
  esac
}

_hx_quit() {
  if [ -n "${TMUX:-}" ]; then
    "$(_hx_tmux)" detach-client >/dev/null && echo "已离开会话（它还在后台跑，重连后 hx 接回）"
  else
    echo "你现在不在 tmux 会话里，没什么可离开的"
  fi
}

_hx_usage() {
  cat <<'EOF'
hx            接回会话；一个都没有时建 main（进去是普通 shell）
hx <名字>     接回该名字的会话（不存在会报错，不会偷偷新建）
hx <编号>     按 hx -l 里的编号接回，如 hx 2
hx -n [名字]  新建会话（默认用当前目录名；名字不能是纯数字）
hx -p         选择器：↑↓ 挑、Enter 接回、Ctrl-N 新建、Ctrl-K 关掉（tmux 内 Ctrl-b h 同效）
hx -l         交互列表：↑↓/输入筛选、Enter 进入、O 显示简介、Ctrl-N 新建、Ctrl-K 关掉、q 退出
hx -l --plain 纯文本列表（给脚本用，不会进交互）
hx -l --refresh 强制重新生成所有会话简介
hx --desc "文本"            手动改写当前会话的简介（只生成一次，不写就一直用）
hx --desc <名字> "文本"     改指定会话的简介
hx --desc-clear [名字]      删掉简介，下次会重新生成
hx -k <名字|编号>  关掉会话
hx -r         接回最近用过的那个会话（SSH 重连后最快）
hx -q         离开当前会话但让它继续在后台跑（等于 Ctrl-b d）
EOF
}

hx() {
  local t a nm
  t=$(_hx_tmux); command -v "$t" >/dev/null 2>&1 || { echo "tmux 没装"; return 1; }
  a="${1:-}"
  case "$a" in
    -h|--help) _hx_usage ;;
    -p|--pick) _hx_picker ;;
    -l|--list|ls)
      shift
      if [ -n "${TMUX:-}" ]; then
        case " $* " in
          *" --plain "*) _hx_pick --list "$@" ;;
          *) "$t" display-popup -E -w 92% -h 72% -T ' hx · 会话 ' "$(_hx_popup_cmd --list "$@")" ;;
        esac
      else
        _hx_pick --list "$@"
      fi ;;
    -q|--quit|--detach|q|quit|exit) _hx_quit ;;
    --desc|--set-desc)
      shift
      local dname dtext
      if [ "$#" -ge 2 ]; then dname=$1; dtext=$2
      elif [ "$#" -eq 1 ]; then dname=$(_hx_cur); dtext=$1; else _hx_usage; return 2; fi
      if [ -z "${dname:-}" ]; then echo "不在会话里，请写名字：hx --desc <名字> \"文本\""; return 1; fi
      _hx_desc --set "$dname" "$dtext" ;;
    --desc-clear)
      shift
      dname=${1:-$(_hx_cur)}
      [ -z "${dname:-}" ] && { echo "不在会话里，请写名字：hx --desc-clear <名字>"; return 1; }
      _hx_desc --clear "$dname" ;;
    -k|--kill)
      [ -z "${2:-}" ] && { echo "要写会话名或编号：hx -k <名字|编号>"; _hx_pick --plain; return 1; }
      nm=$(_hx_resolve "$2") || { echo "没有第 $2 个会话"; _hx_pick --plain; return 1; }
      if [ -n "${TMUX:-}" ] && [ "$nm" = "$("$t" display -p '#{session_name}' 2>/dev/null)" ]; then
        echo "$nm 是你当前所在的会话：先 hx -q 离开，再 hx -k $nm"; return 1
      fi
      "$t" kill-session -t "$nm" && echo "已关闭 $nm" ;;
    -n|--new) shift; _hx_new "${1:-}" ;;
    -r|--recent)
      nm=$("$t" list-sessions -F '#{session_activity} #{session_name}' 2>/dev/null | sort -k1,1nr | head -1 | cut -d' ' -f2)
      if [ -z "$nm" ]; then echo "当前没有会话，hx 直接建一个"; return 1; fi
      _hx_go "$nm" ;;
    -*) echo "未知参数：$a（支持的参数见 hx --help）"; return 2 ;;
    "")
      if [ -n "${TMUX:-}" ]; then _hx_picker
      elif [ -z "$("$t" ls 2>/dev/null)" ]; then _hx_new main
      else _hx_pick; fi ;;
    *)
      nm=$(_hx_resolve "$a") || {
        echo "没有第 $a 个会话（hx -l 看编号）；新建请用 hx -n，选择器用 hx"; return 1; }
      if "$t" has-session -t "$nm" 2>/dev/null; then _hx_go "$nm"; return; fi
      echo "没有名为 $nm 的会话"
      local near; near=$(_hx_pick --names 2>/dev/null | grep -i -- "$nm" | paste -sd' ' -)
      [ -n "$near" ] && echo "  相近的有：$near"
      echo "  新建：hx -n $nm      看全部：hx -l      选择器：hx"
      return 1 ;;
  esac
}

_hx_complete() {
  local cur=${COMP_WORDS[COMP_CWORD]}
  if [ "$COMP_CWORD" -eq 1 ]; then
    COMPREPLY=($(compgen -W "$(_hx_pick --names 2>/dev/null | paste -sd' ') -h -p -l -n -k -q -r" -- "$cur"))
  fi
}
complete -o default -F _hx_complete hx 2>/dev/null || true

# Remind at login that background sessions are still alive.
if [ -z "${TMUX:-}" ] && [ -n "${PS1:-}" ] && command -v tmux >/dev/null 2>&1; then
  _hxl=$(tmux ls 2>/dev/null | cut -d: -f1 | paste -sd' ' -)
  [ -n "$_hxl" ] && printf '\033[36m● 后台还有会话：%s → 敲 hx 选择，或 hx <名字> 直达\033[0m\n' "$_hxl"
  unset _hxl
fi
