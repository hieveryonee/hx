#!/usr/bin/env bash
# Remove hx files and rc blocks. Running tmux sessions are intentionally left untouched.
set -euo pipefail

BIN_DIR="$HOME/.local/bin"
DATA_DIR="$HOME/.local/share/hx"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --bin-dir) BIN_DIR=$2; shift 2 ;;
    --data-dir) DATA_DIR=$2; shift 2 ;;
    *) echo "未知参数: $1" >&2; exit 2 ;;
  esac
done

command -v python3 >/dev/null 2>&1 || { echo "需要 python3 来移除配置块" >&2; exit 1; }

python3 - "$HOME/.bashrc" "$HOME/.tmux.conf" <<'PY'
import pathlib, shutil, sys, time
begin = "# >>> hx session persistence >>>"
end = "# <<< hx session persistence <<<"
for p in sys.argv[1:]:
    path = pathlib.Path(p)
    if not path.exists():
        continue
    text = path.read_text(encoding="utf-8")
    if begin not in text or end not in text:
        continue
    while begin in text and end in text:
        pre, rest = text.split(begin, 1)
        _, post = rest.split(end, 1)
        text = pre.rstrip() + post.lstrip("\n")
    backup = path.with_name(path.name + ".bak-hx-" + time.strftime("%Y%m%d%H%M%S"))
    shutil.copy2(path, backup)
    path.write_text(text.strip() + "\n", encoding="utf-8")
    print(f"已清理 {path} 中的 hx 配置块")
PY

rm -f "$BIN_DIR/hx-pick" "$BIN_DIR/hx-table" "$BIN_DIR/hx-desc" "$BIN_DIR/hx-desc-ollama"
rm -f "$DATA_DIR/hx.bash" "$DATA_DIR/hx.tmux.conf"
rmdir "$DATA_DIR" 2>/dev/null || true

echo "hx 已卸载（后台 tmux 会话未杀，缓存目录 ~/.cache/hx 保留）。重开终端生效。"
