<div align="center">

<img src="docs/icon.png" width="88" height="88" alt="rex-agent-resume 图标" />

# rex-agent-resume

**让 [Rex](https://www.superlogical.com/rex) 重启后把所有 AI Coding Agent 会话「原样恢复」，并提供可组合的 `before_resume` / `env` / `wrap` / `after_resume` 生命周期插槽。**

[English](README.md) · [原理图](docs/how-it-works.svg) · [Agent CLI 指南](AGENTS.md)

</div>

<br />

<img src="docs/how-it-works.svg" alt="rex-agent-resume 重启自动恢复与生命周期插槽原理图。" />

## 核心价值

Rex 自带 Program Resume 协议（`resume.trust` + `OSC 7577`），但并行跑多款 Coding Agent 时，重启常常会遇到 4 个痛点。`rex-agent-resume` 一次性把它们全填平：

- **补齐 9 款主流 Agent** — 原生补全 **Codex**（`codex`）、**Pi**（`pi`）、**Antigravity CLI**（`agy`）的完整恢复规则，同时为 Rex 内置的 6 款（`claude`、`gemini`、`opencode`、`copilot`、`crush`、`vibe`）统一注入自定义环境变量与生命周期钩子。
- **权限原样恢复、绝不误提权** — 普通启动的 Agent 重启后仍是普通模式；带 `--yolo` / `--dangerously-bypass-approvals-and-sandbox` / `--full-auto` / `--dangerously-skip-permissions` / `--approve` 启动的，重启后原样带着权限、模型和配置参数回来。
- **连续重启 N 次不断链、自动过滤子代理** — 同时覆盖首次启动态与已恢复态（`codex resume --last` / `pi --continue` / `agy --resume <uuid>`）+ `detect = true`；`agy` 的 OSC 7577 Hook 内置四层子代理/Swarm 过滤，重启后永远精准回到你的主对话。
- **可组合生命周期插槽（`before_resume` / `env` / `wrap` / `after_resume`）** — 不把特定环境（比如代理）写死在核心里，而是把「恢复前、环境变量、命令包装、退出后」全部开放成通用插槽：用户按需填自己的命令或脚本即可（等代理、等 Ollama/Docker、加载 `direnv` / `.venv` / `fnm`、`caffeinate` 防休眠、退出发通知等）。普通终端零开销，未配置 `after_resume` 时保持原生直连 `exec` 不多留任何包装进程。
- **全面兼容 Rex 1.0 / 1.1+** — 在 Rex 1.0.x 上开箱即用，检测到 Rex 1.1+ 时自动启用 `rex.fs`、`rex.json.array` 与 `rex.log`，并与 Rex 1.1+ 原生 `rex skill setup --agent agy`、恢复即带主题色及 Claude Code 长命令 `/restart` 恢复无缝配合。

## 一键安装

需要 `python3` 和 [Rex](https://www.superlogical.com/rex/docs/installation)。

```sh
curl -fsSL https://raw.githubusercontent.com/wuyuxiangX/rex-agent-resume/main/install.sh | sh
```

*（后续直接运行 `rex-resume update` 即可升级，或 `rex-resume update --check` 检查更新；卸载运行 `~/.local/share/rex-agent-resume/uninstall.sh`。）*

## 生命周期插槽模型

当 Rex 恢复任意受管 Agent 分屏时，按顺序穿过 4 个可自由组合的插槽：

1. **`env`（环境注入）** — 注入固定环境变量（若该分屏本身已显式捕获同名变量，则尊重原值不覆盖）。
2. **`before_resume`（前置插槽）** — 在 Agent 启动前的恢复 shell 内直接执行（因此 `source .venv/bin/activate`、`direnv`、`fnm use`、`export ...` 会直接生效并继承给 Agent）。支持内置预设（`"proxy_wait"`、`"direnv"`）、任意 shell 命令，以及 `~/.config/rex/resume-hooks.d/before/` 下的脚本。
3. **`wrap`（命令包装）** — 在恢复后的命令前追加包装前缀（例如 `{ "caffeinate", "-i" }`、`{ "nice", "-n", "10" }`）。
4. **`after_resume`（后置插槽）** — 在 Agent 退出后执行，并自动注入 `REX_RESUME_AGENT`、`REX_RESUME_EXIT_CODE`、`REX_RESUME_CWD`（同时支持 `~/.config/rex/resume-hooks.d/after/` 脚本）。**未配置时零包装进程，保持原生 `exec`。**

四个插槽均支持**全局配置**和 **`per_agent` 分 Agent 定制**。

## 实用配置案例（Recipes）

### 案例 1：默认零配置（只做原样恢复）

```lua
require("rex-agent-resume").setup{}
```

### 案例 2：本地代理 + 开机就绪护航（Clash / Mihomo / Surge）

如果本地代理只写在 `.zshrc` 里，或者电脑重启时 Rex 比代理客户端先拉起 Agent 导致鉴权报 `EOF`，一行语法糖即可搞定（同时注入代理变量 + 自动启用内置 `"proxy_wait"` 前置插槽）：

```lua
require("rex-agent-resume").setup{
  proxy = "http://127.0.0.1:7890",
}
```

也可以完全显式地通过通用插槽来写（并自定义超时和探测 URL）：

```lua
require("rex-agent-resume").setup{
  env = {
    https_proxy = "http://127.0.0.1:7890",
    http_proxy  = "http://127.0.0.1:7890",
    all_proxy   = "socks5://127.0.0.1:7890",
  },
  before_resume = { "proxy_wait" },
  proxy_wait_timeout = 90,
}
```

### 案例 3：恢复项目开发环境（`direnv` / Python `.venv` / Node `fnm`）

```lua
require("rex-agent-resume").setup{
  before_resume = {
    "direnv",                                         -- 内置预设：自动加载当前目录 direnv
    "[ -f .venv/bin/activate ] && source .venv/bin/activate || true",
    "command -v fnm >/dev/null && fnm use --silent-if-unchanged 2>/dev/null || true",
  },
}
```

### 案例 4：长任务防休眠（`caffeinate` 包装）

```lua
require("rex-agent-resume").setup{
  wrap = { "caffeinate", "-i" },
}
```

### 案例 5：等待本地模型 / Docker 服务就绪（Ollama / vLLM / OrbStack）

```lua
require("rex-agent-resume").setup{
  env = { OLLAMA_HOST = "http://127.0.0.1:11434" },
  before_resume = {
    'until curl -sf http://127.0.0.1:11434/api/tags >/dev/null; do sleep 1; done',
  },
}
```

### 案例 6：自定义 API 网关 + 分 Agent 差异化配置（`per_agent`）

```lua
require("rex-agent-resume").setup{
  extra_env = { "ANTHROPIC_BASE_URL", "OPENAI_BASE_URL" },
  before_resume = { "direnv" },
  per_agent = {
    claude = {
      env = { ANTHROPIC_BASE_URL = "https://gateway.example.com/anthropic" },
    },
    codex = {
      wrap = { "caffeinate", "-i" },
    },
    pi = {
      before_resume = false, -- 单独为 pi 关闭全局前置插槽
    },
  },
}
```

### 案例 7：Agent 退出后自动记日志 / 发通知（`after_resume`）

```lua
require("rex-agent-resume").setup{
  after_resume = {
    [[printf '%s agent=%s exit=%s cwd=%s\n' "$(date +%FT%T)" "$REX_RESUME_AGENT" "$REX_RESUME_EXIT_CODE" "$REX_RESUME_CWD" >> ~/.local/state/rex-agent-exits.log]],
  },
}
```

### 案例 8：免改 Lua 的目录脚本插槽（`resume-hooks.d/`）

把可执行脚本放进标准目录即可按字母序自动执行（以 `.source.sh` 结尾的文件会直接在当前恢复 shell 里 `source`，用于注入环境变量）：

```text
~/.config/rex/resume-hooks.d/
├── before/
│   ├── 10-check-vpn.sh          # 所有 Agent 恢复前执行
│   ├── 20-load-env.source.sh    # 所有 Agent 恢复前 source 到当前环境
│   └── agy/
│       └── 10-agy-only.sh       # 仅 agy 恢复前执行
└── after/
    └── 10-notify.sh             # 任意 Agent 退出后执行（可读取 $REX_RESUME_EXIT_CODE）
```

## 完整配置项速查

```lua
require("rex-agent-resume").setup{
  agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
  preserve_permissions = true, -- 设为 false 可在重启恢复时去掉 --yolo / --full-auto / --approve
  keep_proxy_env = true,       -- 保留代理环境变量
  proxy = "auto",              -- 便捷语法糖："auto" | "http://host:port" | { http=..., https=..., all=..., no_proxy=... } | false
  env = {},                    -- 恢复时注入的固定环境变量
  extra_env = {},              -- 额外需要从原分屏透传保留的环境变量名
  before_resume = nil,         -- 前置插槽：内置预设（"proxy_wait", "direnv"）或任意 shell 命令列表（或 false）
  wrap = {},                   -- 命令包装前缀，如 { "caffeinate", "-i" }（或 false）
  after_resume = {},           -- 退出后置插槽（或 false；为空时零包装进程开销）
  per_agent = {},              -- 按 Agent 单独覆盖/追加插槽
  proxy_wait_timeout = 60,     -- 内置 "proxy_wait" 预设最大等待秒数
  proxy_wait_url = nil,        -- 自定义探测 URL 字符串或 { agy = "https://...", ... }
  codex_inherit_env = true,    -- codex yolo 恢复时自动带 -c shell_environment_policy.inherit=all
}
```

## 自检与排查命令

```sh
rex-resume doctor             # 检查生效规则数、生命周期插槽、已安装 Agent、agy Hook 与代理
rex-resume hooks              # 查看全局与分 Agent 生效的 before / env / wrap / after 流水线
rex-resume hooks --agent agy  # 查看单个 Agent 的完整恢复流水线
rex-resume update             # 一键更新到最新版本（加 --check 仅检查）
rex config check              # 查看 Rex 解析到的全部恢复规则明细
```

## Rex 插件三件套

- **[RexStage](https://github.com/wuyuxiangX/rexstage)** — 终端旁原生富媒体预览舞台（Web / HTML / 离线 Markdown / 图片 Diff / 视频 206 / PDF / 手机远程看）
- **[rex-worktree](https://github.com/wuyuxiangX/rex-worktree)** — 原生 Git Worktree 工作流（1 项目 = 1 Session，1 Worktree = 1 Tab）
- **[rex-agent-resume](https://github.com/wuyuxiangX/rex-agent-resume)** — Rex 重启后 AI Coding Agent 原样恢复 + 可组合生命周期插槽

## 协议

MIT © [wuyuxiangX](https://github.com/wuyuxiangX)
