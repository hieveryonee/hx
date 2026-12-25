#!/usr/bin/env bash
# hx installer — user-local, no root required.
set -euo pipefail

SRC=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN_DIR="$HOME/.local/bin"
DATA_DIR="$HOME/.local/share/hx"
MODIFY_RC=1

while [ "$#" -gt 0 ]; do
  case "$1" in
    --bin-dir) BIN_DIR=$2; shift 2 ;;
    --data-dir) DATA_DIR=$2; shift 2 ;;
    --no-modify-rc) MODIFY_RC=0; shift ;;
    -h|--help)
      cat <<'EOF'
用法: ./install.sh [--bin-dir DIR] [--data-dir DIR] [--no-modify-rc]

默认安装到：
  可执行脚本  ~/.local/bin/{hx-pick,hx-table,hx-desc,hx-desc-ollama}
  shell 函数  ~/.local/share/hx/hx.bash
  tmux 配置   ~/.local/share/hx/hx.tmux.conf
并在 ~/.bashrc 和 ~/.tmux.conf 里写入带标记的配置块（重复执行安全）。
EOF
      shift; exit 0 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

command -v python3 >/dev/null 2>&1 || { echo "需要 python3（hx-table 用它计算中文对齐宽度）" >&2; exit 1; }
if ! command -v tmux >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/tmux" ]; then
  echo "警告：没有找到 tmux。请先安装 tmux（系统包或静态二进制），否则 hx 无法运行。" >&2
fi

mkdir -p "$BIN_DIR" "$DATA_DIR"
install -m 755 "$SRC"/bin/hx-pick "$SRC"/bin/hx-table "$SRC"/bin/hx-desc "$SRC"/bin/hx-desc-ollama "$BIN_DIR/"
install -m 644 "$SRC"/shell/hx.bash "$DATA_DIR/hx.bash"
install -m 644 "$SRC"/tmux/hx.conf "$DATA_DIR/hx.tmux.conf"

if [ "$MODIFY_RC" -eq 1 ]; then
  python3 - "$BIN_DIR" "$DATA_DIR" <<'PY'
import pathlib, shutil, sys, time

bin_dir, data_dir = sys.argv[1], sys.argv[2]

def upsert(path_str, begin, end, content):
    path = pathlib.Path(path_str).expanduser()
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    block = f"{begin}\n{content}\n{end}"
    if begin in text and end in text:
        pre, rest = text.split(begin, 1)
        _, post = rest.split(end, 1)
        new = pre.rstrip() + "\n\n" + block + post
    else:
        sep = "\n\n" if text and not text.endswith("\n\n") else ""
        new = text + (sep if text else "") + block + "\n"
    new = new.lstrip("\n") if not path.exists() else new
    if new != text:
        if path.exists():
            backup = path.with_name(path.name + ".bak-hx-" + time.strftime("%Y%m%d%H%M%S"))
            shutil.copy2(path, backup)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(new, encoding="utf-8")
        print(f"已更新 {path}")

bash_block = (
    f'export HX_BIN_DIR="{bin_dir}"\n'
    f'[ -f "{data_dir}/hx.bash" ] && source "{data_dir}/hx.bash"'
)
upsert("~/.bashrc", "# >>> hx session persistence >>>", "# <<< hx session persistence <<<", bash_block)

tmux_block = f'source-file "{data_dir}/hx.tmux.conf"'
upsert("~/.tmux.conf", "# >>> hx session persistence >>>", "# <<< hx session persistence <<<", tmux_block)
PY
fi

printf '\nhx 已安装。\n'
printf '  生效 bash 配置：source ~/.bashrc（或重开终端）\n'
printf '  若已有 tmux server 在跑：tmux source-file ~/.tmux.conf\n'
command -v fzf >/dev/null 2>&1 || printf '提示：未检测到 fzf；hx 会降级成编号列表。装 fzf 后可获得完整交互界面。\n'
printf '会话简介默认调用本机 Ollama（qwen2.5:3b）；不需要时设 HX_DESC_OFF=1。\n'
