<div align="center">

<img src="docs/icon.png" width="88" height="88" alt="rex-agent-resume 图标" />

# rex-agent-resume

**让 [Rex](https://www.superlogical.com/rex) 重启后把所有 AI Coding Agent 会话「原样恢复」—— 零配置开箱即用。**

[English](README.md) · [原理图](docs/how-it-works.svg) · [Agent CLI 指南](AGENTS.md)

</div>

<br />

<img src="docs/how-it-works.svg" alt="rex-agent-resume 重启自动恢复原理图。" />

## 核心价值

Rex 自带 Program Resume 协议（`resume.trust` + `OSC 7577`），但重度并行跑多款 Coding Agent 时，重启常常会遇到 4 个痛点。`rex-agent-resume` 一次性把它们全填平：

- **补齐 9 款主流 Agent** — 原生补全 **Codex**（`codex`）、**Pi**（`pi`）、**Antigravity CLI**（`agy`）的完整恢复规则，同时为 Rex 内置的 6 款（`claude`、`gemini`、`opencode`、`copilot`、`crush`、`vibe`）统一加固代理与环境变量透传。
- **权限原样恢复、绝不误提权** — 普通启动的 Agent 重启后仍是普通模式；带 `--yolo` / `--dangerously-bypass-approvals-and-sandbox` / `--full-auto` / `--dangerously-skip-permissions` / `--approve` 启动的，重启后原样带着权限、模型和配置参数回来。
- **连续重启 N 次不掉线** — 同时覆盖「首次启动态」与「已恢复态（`codex resume --last` / `pi --continue` / `agy --resume <uuid>`）」+ `detect = true`，即便重启后没发新消息、再重启多次也不丢对话。
- **代理与环境变量不丢失** — 自动保留 `http_proxy` / `https_proxy` / `all_proxy` / `no_proxy` 及各 Agent 配置目录变量；本地代理只写在 `.zshrc` 时，也只需补一行 `proxy = "http://127.0.0.1:7890"` 即可让后台探测恢复不断网。
- **开机代理与上游 HTTPS 就绪护航（防 `EOF`）** — 电脑重启时 Rex Server 往往比本地代理（Clash / Mihomo / Surge）上游节点更早拉起恢复进程，仅靠端口监听检测会误判导致启动鉴权/Eligibility Check 报 `EOF` 并被进程缓存。内置 `rex-resume wait-ready` 护航钩子（普通终端零开销）会确认真正打通上游 HTTPS 响应并错峰拉起，彻底告别冷启动 `EOF`。
- **`agy` 自动接入 OSC 7577 精确 UUID 上报** — 安装时自动往 `~/.gemini/config/hooks.json` 无损合并 HMAC 签名 PTY Hook（不覆盖原有 hooks），精准续上每个 Tab 原本的对话。

## 一键安装

需要 `python3` 和 [Rex](https://www.superlogical.com/rex/docs/installation)。

```sh
curl -fsSL https://raw.githubusercontent.com/wuyuxiangX/rex-agent-resume/main/install.sh | sh
```

*（后续直接运行 `rex-resume update` 即可升级，或 `rex-resume update --check` 检查更新；卸载运行 `~/.local/share/rex-agent-resume/uninstall.sh`。）*

## 使用方式

### 默认零配置（恢复原样）

```lua
require("rex-agent-resume").setup{}
```

### 如果你的本地代理只写在 `.zshrc` 里（常见于 Clash / Surge）

macOS 后台启动的 Rex Server 拿不到 shell 里的代理变量，只需多写这一行：

```lua
require("rex-agent-resume").setup{
  proxy = "http://127.0.0.1:7890", -- 自动应用到 http / https / socks5 代理
}
```

完整可选项（全部可选）：

```lua
require("rex-agent-resume").setup{
  agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
  preserve_permissions = true, -- 设为 false 可在重启恢复时去掉 --yolo / --full-auto / --approve
  keep_proxy_env = true,       -- 保留代理环境变量
  proxy = "auto",              -- "auto" | "http://host:port" | { http=..., https=..., all=..., no_proxy=... } | false
  codex_inherit_env = true,    -- codex yolo 恢复时自动带 -c shell_environment_policy.inherit=all
  extra_env = {},              -- 额外需要保留的环境变量名，如 { "ANTHROPIC_BASE_URL" }
}
```

## 自检命令

```sh
rex-resume doctor             # 检查生效规则数、已安装 Agent、agy Hook 与代理状态
rex-resume update             # 一键更新到最新版本（加 --check 仅检查）
rex config check              # 查看 Rex 解析到的全部恢复规则明细
```

## Rex 插件三件套

- **[RexStage](https://github.com/wuyuxiangX/rexstage)** — 终端旁原生富媒体预览舞台（Web / HTML / 离线 Markdown / 图片 Diff / 视频 206 / PDF / 手机远程看）
- **[rex-worktree](https://github.com/wuyuxiangX/rex-worktree)** — 原生 Git Worktree 工作流（1 项目 = 1 Session，1 Worktree = 1 Tab）
- **[rex-agent-resume](https://github.com/wuyuxiangX/rex-agent-resume)** — Rex 重启后 AI Coding Agent 会话原样恢复

## 协议

MIT © [wuyuxiangX](https://github.com/wuyuxiangX)
