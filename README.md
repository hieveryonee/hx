# hx — 关掉终端 / SSH 断线后依然活着的持久 shell 会话

`hx` 是一个基于 **tmux** 的轻量会话管理器：重开终端或 SSH 断线后，后台任务继续运行，敲一下 `hx` 就能接回原来的 shell。带一个中文对齐的 `fzf` 交互列表、tmux 弹层选择器，以及可选的本地模型一句话简介。

## 为什么 SSH 断了任务不会死

SSH 断开或本地终端窗口被关掉时，系统会向终端的前台进程组发送 `SIGHUP`，直接跑在终端里的程序会随之中止。tmux 的 server 是独立守护进程，客户端只是它的“显示器”；关掉显示器，会话里的 shell 和任务仍然活着。

**边界**：`hx` 保护的是客户端断线、网络掉线、SSH 退出和本地窗口关闭；**机器重启、断电或 tmux server 被杀掉**时，会话一样会消失。`hx` 做的是会话常驻，不是磁盘级进程恢复。

## 功能特点

- **进去就是普通 shell**：不绑定任何 AI agent；`hermes`、`claude` 只是 shell 里的一条命令，退出 agent 不会连带关掉会话。
- **绝不偷偷新建**：`hx <名字>` 只接回，名字打错会报错并给相近名字；新建必须显式 `hx -n` 或在列表里选「新建会话」。
- **编号稳定**：按会话创建时间升序编号（1、2、3…），只往后追加，不按最近活动乱跳。
- **tmux 内不盖住任务**：在 tmux 里敲 `hx` / `hx -l` 或按 `Ctrl-b h`，选择器跑在 `display-popup` 弹层里，切走会话后弹层关闭。
- **中文对齐与宽度计算**：`hx-table` 按 Unicode East Asian Width 计算显示宽度，超宽内容截成 `…`，中文目录不会把后面的列顶歪。
- **fzf 细节调优**：列表从上往下排（`--layout=reverse`），用 ASCII `>` 指针、去掉默认 gutter 箭头，搜索框里的 `q` 不会误退出。
- **一句话简介可选且默认本地**：会话简介默认调用本机 Ollama（`qwen2.5:3b`），**只生成一次**后落盘缓存；列表秒开，后台并行预热，按 `O` 查看/收起。不想用模型时 `HX_DESC_OFF=1` 即可完全关闭。

## 依赖

| 依赖 | 必需性 | 用途 |
|---|---|---|
| `tmux` | 必需 | 持久会话本体 |
| `python3` | 必需 | 表格对齐渲染、简介 JSON 构造、安装器写配置块 |
| `bash` | 必需 | `hx` 命令函数与脚本 |
| `fzf` | 推荐 | 交互选择器；没有时会自动降级成编号文本列表 |
| `ollama` | 可选 | 本地生成会话简介；不配模型时会退回「目录 + 程序名」 |

依赖不会由安装脚本偷偷下载。Ubuntu/Debian 可用 `sudo apt install tmux fzf`；没有 sudo 时可使用官方静态二进制装到 `~/.local/bin`。

纯文本列表输出示例（`hx -l --plain --no-desc`）：

```text
 序号 | 状态 | 名字         | 目录                           | 程序    | 空闲
      | ──── | ──────────── | ────────────────────────────── | ─────── | ─────
    1 |      | quant        | …/work/quant-research          | bash    | 刚刚
    2 |      | llm-notes    | …/work/llm-curriculum          | bash    | 刚刚
      | ＋   | 新建会话     | ~/projects                     | shell   |
```

## 安装

```bash
git clone https://github.com/hieveryonee/hx.git
cd hx
chmod +x install.sh
./install.sh

source ~/.bashrc
# 如果机器上已经有 tmux server 在运行：
tmux source-file ~/.tmux.conf
```

安装脚本只做这些事：

1. 把 `hx-pick`、`hx-table`、`hx-desc`、`hx-desc-ollama` 安装到 `~/.local/bin/`（可用 `--bin-dir` 改）。
2. 把 `hx.bash` 和 `hx.tmux.conf` 放到 `~/.local/share/hx/`（可用 `--data-dir` 改）。
3. 在 `~/.bashrc` 和 `~/.tmux.conf` 的 `# >>> hx session persistence >>>` 标记块之间写入 source 配置；修改前自动备份原文件，重复执行不会叠加。

只想复制文件、不自动改 `~/.bashrc` / `~/.tmux.conf`：

```bash
./install.sh --no-modify-rc
```

## 命令速查

| 命令 | 行为 |
|---|---|
| `hx` | 没有会话时建 `main`；外面有会话时弹选择器；tmux 内弹选择器弹层 |
| `hx <名字>` | 只接回该会话；不存在就报错，不新建 |
| `hx <编号>` | 按列表编号接回；越界报错 |
| `hx -n [名字]` | 新建会话（默认取当前目录名） |
| `hx -l` | 交互列表（`O`/`o` 显示/收起简介，`Ctrl-N` 新建，`Ctrl-K` 关掉，`q` 退出） |
| `hx -l --plain` | 纯文本列表，供脚本使用 |
| `hx -l --refresh` | 强制重新生成所有简介 |
| `hx -p` / `Ctrl-b h` | 会话选择器（tmux 内走弹层） |
| `hx -r` | 接回最近活动的会话 |
| `hx -q` / `q` / `quit` / `exit` | 断开当前客户端，会话继续在后台跑（等同 `Ctrl-b d`） |
| `hx -k <名字\|编号>` | 关掉指定会话；拒绝关自己当前所在的会话 |
| `hx --desc [名字] "文本"` | 手动写死简介；不写名字时用当前会话 |
| `hx --desc-clear [名字]` | 删除简介缓存，下次重新生成 |

### 三种“退出”的区别

- 在 agent 里 `/exit`：只退出 agent，回到会话里的 shell。
- `Ctrl-b d` 或 `hx -q`：离开当前屏幕，会话与任务继续跑。
- 在 shell 里 `exit` 或按 `Ctrl-D`：shell 结束；如果这是会话最后一个 shell，会话结束。

**名字规则**：会话名不能是纯数字（避免和 `hx <编号>` 冲突）、不能以 `-` 开头，也不能叫 `q`、`quit`、`exit`（这些是离开命令）。

## 会话简介配置

`hx-desc` 会抓取会话最近最多 40 行画面，发送给一个 **OpenAI 兼容的 `/v1/chat/completions` 接口**：

| 环境变量 | 默认值 | 说明 |
|---|---|---|
| `HX_DESC_API` | `http://127.0.0.1:11434/v1` | 简介模型接口；默认本机 Ollama |
| `HX_DESC_MODEL` | `qwen2.5:3b` | 模型名；本地 router 的 `r-` 前缀模型会走兼容参数分支 |
| `HX_DESC_KEY` | `ollama` | Bearer token；Ollama 不需要真实 key |
| `HX_DESC_BIN` | `~/.local/bin/hx-desc` | 自定义简介脚本/包装器路径 |
| `HX_DESC_OFF` | `0` | 设为 `1` 时完全不调用模型、不写简介缓存 |

示例：换本地模型，或临时关闭简介：

```bash
HX_DESC_LOCAL_MODEL=qwen2.5:1.5b hx -l --refresh   # 使用 hx-desc-ollama 包装器时

export HX_DESC_API="https://your-openai-compatible-endpoint/v1"
export HX_DESC_MODEL="your-model"
export HX_DESC_KEY="your-api-key"                   # 只放环境变量或 secret 管理器，别写进仓库

HX_DESC_OFF=1 hx -l                                # 隐私模式，不生成简介
```

**隐私提醒**：简介功能会把对应会话终端里的最近几十行文本发给所配置的模型端点。默认走本机 Ollama 时文本不离开本机；如果改成云端接口，涉敏终端不要开简介，或直接 `HX_DESC_OFF=1`。

## 文件结构与原理

```text
shell/hx.bash          hx 命令函数、参数契约、Tab 补全、登录横幅
bin/hx-pick            fzf 选择器/列表、编号解析、弹层内切换客户端
bin/hx-table           表格渲染（East Asian Width、超宽省略号）
bin/hx-desc            简介生成与缓存（--set/--clear/--cached/--gen/--refresh）
bin/hx-desc-ollama     本机 Ollama 包装器
tmux/hx.conf           destroy-unattached off、回滚、状态栏、C-b h 弹层
install.sh             幂等用户级安装（自动备份 rc 文件）
uninstall.sh           卸载脚本（不会杀正在运行的 tmux 会话）
tests/test_hx.py       隔离 tmux server 上的集成测试（含真实 SIGHUP 断连测试）
```

在 tmux 外接回会话用 `tmux attach`；在 tmux 内则用 `tmux switch-client`，避免 nested tmux 报错。

## 与本地版本的关系（通用化改动）

本仓库来自个人机器上实际使用的 `hx` 配置，做了面向公开分发的通用化：

- 脚本优先使用同目录/环境变量定位，不硬编码个人目录，也不改全局 git 配置。
- 简介默认走本机 Ollama（`qwen2.5:3b`），API key 只从环境变量读取，仓库内不含任何密钥或内网地址。
- 修正一处边界：在 tmux 外 `tmux display -p` 会返回某个任意会话，原脚本因此可能把无关会话误标成「你在」、把 `hx --desc "文本"` 写到别的会话；现在 tmux 外不写「当前会话」，无目标时明确报错。
- 弹层参数使用 shell 转义，简介缓存文件名加校验和以避免不同中文名被替换下划线后冲突。

## 测试

测试会创建带随机 socket 名的**独立 tmux server** 和独立缓存目录，不会碰你正在用的会话：

```bash
python3 tests/test_hx.py
```

测试覆盖：

1. 命令契约（拼错名字不新建、编号接回、保留字/纯数字拦截、手动简介缓存）。
2. 中文表格对齐、超宽截断与列表编号映射。
3. 通过 `script` 伪终端建立真实附着客户端，向其进程组发 `SIGHUP` 模拟断线，断言会话仍在且前台任务的心跳持续增长。
4. 安装脚本幂等性与卸载清理。

## 卸载

```bash
./uninstall.sh
```

卸载会移除脚本和配置块（修改前自动备份），**不会**杀掉后台还在运行的 tmux 会话；简介缓存目录 `~/.cache/hx` 也会保留，确认不需要后可自行删除。

---

## Short English overview

`hx` is a small tmux wrapper that keeps interactive shells alive across SSH disconnects and closed terminal windows. Reopen a terminal and type `hx` to reattach. It provides a CJK-aligned fzf picker, a tmux popup selector (`C-b h`), explicit-only session creation (`hx -n`), stable creation-time numbering, and optional one-time cached session summaries via a local Ollama model (`HX_DESC_OFF=1` disables them). It survives client disconnects, **not** host reboots or power loss.

```bash
./install.sh && source ~/.bashrc
python3 tests/test_hx.py
./uninstall.sh
```

MIT License.
