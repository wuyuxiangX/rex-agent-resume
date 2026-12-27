<div align="center">

<img src="docs/icon.png" width="88" height="88" alt="rex-agent-resume icon" />

# rex-agent-resume

**Restore AI coding agent sessions in [Rex](https://www.superlogical.com/rex) exactly as you left them — with composable `before_resume` / `env` / `wrap` / `after_resume` lifecycle slots.**

[中文说明](README.zh-CN.md) · [How It Works](docs/how-it-works.svg) · [Agent CLI Guide](AGENTS.md)

</div>

<br />

<img src="docs/how-it-works.svg" alt="How rex-agent-resume restores coding agent sessions across Rex restarts." />

## Why rex-agent-resume

Rex ships with a built-in Program Resume protocol (`resume.trust` + `OSC 7577`), but running multiple coding agents across frequent Rex restarts or machine reboots hits four real-world gaps:

- **Covers 9 coding agent CLIs** — Adds complete resume trust rules for **Codex** (`codex`), **Pi** (`pi`), and **Antigravity CLI** (`agy`), while enhancing all 6 built-in Rex agents (`claude`, `gemini`, `opencode`, `copilot`, `crush`, `vibe`) with custom env preservation and lifecycle hooks.
- **Exact permission tiering (never silently escalates)** — A plain `codex` or `pi` resumes normally; a session launched with `--yolo`, `--dangerously-bypass-approvals-and-sandbox`, `--full-auto`, `--dangerously-skip-permissions`, or `--approve` resumes with the exact same permission tier and model flags.
- **Survives back-to-back restarts & skips subagents** — Matches both fresh launches and already-resumed states (`codex resume --last`, `pi --continue`, `agy --resume <uuid>`) with `detect = true`. The `agy` OSC 7577 hook automatically ignores background subagents / swarm workers so tabs always restore your root conversation.
- **Composable Lifecycle Slots (`before_resume` / `env` / `wrap` / `after_resume`)** — Instead of hardcoding one environment (like a proxy), plug in whatever your workflow needs before, around, or after resuming an agent: wait for a proxy or local Ollama server, activate `direnv` / `.venv` / `fnm`, wrap with `caffeinate -i`, inject API base URLs, or run cleanup/notifications on exit. Zero overhead on normal shells, and zero wrapper process when `after_resume` is empty.
- **Rex 1.0 & 1.1+ ready** — Works out of the box on Rex 1.0.x and automatically adopts Rex 1.1+ `rex.fs`, `rex.json.array`, and `rex.log` when available; pairs cleanly with Rex 1.1+'s native `rex skill setup --agent agy`, instant resumed terminal theme colors, and long-command Claude Code `/restart` resume.

## Install

Requires `python3` and [Rex](https://www.superlogical.com/rex/docs/installation).

```sh
curl -fsSL https://raw.githubusercontent.com/wuyuxiangX/rex-agent-resume/main/install.sh | sh
```

*(Update anytime with `rex-resume update` or `rex-resume update --check`; uninstall anytime with `~/.local/share/rex-agent-resume/uninstall.sh`.)*

## Usage

### Zero-config default

```lua
require("rex-agent-resume").setup{}
```

### Lifecycle Slots Model

When Rex resumes an agent pane, `rex-agent-resume` runs your configured slots in order:

1. **`env`** — Injects static environment variables (without clobbering vars already captured from that specific pane).
2. **`before_resume`** — Runs in the resuming shell *before* `exec` (so `source .venv/bin/activate`, `direnv`, `fnm use`, or `export ...` directly apply to the resumed agent). Accepts built-in presets (`"proxy_wait"`, `"direnv"`) or any shell command, plus executable scripts in `~/.config/rex/resume-hooks.d/before/`.
3. **`wrap`** — Prepends a command wrapper onto the resumed argv (e.g. `{ "caffeinate", "-i" }`, `{ "nice", "-n", "10" }`).
4. **`after_resume`** — Runs *after* the resumed agent exits, with `REX_RESUME_AGENT`, `REX_RESUME_EXIT_CODE`, and `REX_RESUME_CWD` set (also runs scripts in `~/.config/rex/resume-hooks.d/after/`). When empty, Rex still runs a direct zero-overhead `exec`.

All four slots support **global config** and **`per_agent`** overrides.

## Recipes

### 1. Local Proxy + Boot Readiness Wait (Clash / Mihomo / Surge)

Wait until your local proxy and upstream HTTPS actually respond after reboot (preventing cold-boot `EOF` errors) while injecting proxy vars for LaunchServices setups:

```lua
require("rex-agent-resume").setup{
  -- Shorthand: sets http_proxy / https_proxy / all_proxy AND enables the built-in "proxy_wait" pre-slot
  proxy = "http://127.0.0.1:7890",
}
```

Or configure it explicitly with custom timeout/probe URL:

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

### 2. Project Toolchains (`direnv` / Python `.venv` / Node `fnm` / `mise`)

Restore project-local environments in the resuming shell before the agent starts:

```lua
require("rex-agent-resume").setup{
  before_resume = {
    "direnv",                                         -- built-in preset: eval "$(direnv export zsh)"
    "[ -f .venv/bin/activate ] && source .venv/bin/activate || true",
    "command -v fnm >/dev/null && fnm use --silent-if-unchanged 2>/dev/null || true",
  },
}
```

### 3. Keep Your Mac Awake During Long Agent Runs (`caffeinate`)

```lua
require("rex-agent-resume").setup{
  wrap = { "caffeinate", "-i" },
}
```

### 4. Wait for Local LLM / Docker Daemon (Ollama, vLLM, OrbStack)

```lua
require("rex-agent-resume").setup{
  env = { OLLAMA_HOST = "http://127.0.0.1:11434" },
  before_resume = {
    'until curl -sf http://127.0.0.1:11434/api/tags >/dev/null; do sleep 1; done',
  },
}
```

### 5. Custom API Gateway + Per-Agent Overrides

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
      before_resume = false, -- skip global before_resume hooks for pi
    },
  },
}
```

### 6. Post-Exit Notification or Audit Log (`after_resume`)

```lua
require("rex-agent-resume").setup{
  after_resume = {
    [[printf '%s agent=%s exit=%s cwd=%s\n' "$(date +%FT%T)" "$REX_RESUME_AGENT" "$REX_RESUME_EXIT_CODE" "$REX_RESUME_CWD" >> ~/.local/state/rex-agent-exits.log]],
  },
}
```

### 7. Drop-in Hook Scripts (`resume-hooks.d/`, Zero Lua Required)

Drop executable scripts into standard directories (executed in sorted order; `*.source.sh` files are sourced directly into the resuming shell):

```text
~/.config/rex/resume-hooks.d/
├── before/
│   ├── 10-check-vpn.sh          # runs before every resumed agent
│   ├── 20-load-env.source.sh    # sourced in-shell before every resumed agent
│   └── agy/
│       └── 10-agy-only.sh       # runs only before agy
└── after/
    └── 10-notify.sh             # runs after any resumed agent exits ($REX_RESUME_EXIT_CODE)
```

## Full Options Reference

```lua
require("rex-agent-resume").setup{
  agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
  preserve_permissions = true, -- set false to drop --yolo / --full-auto / --approve on resume
  keep_proxy_env = true,       -- preserve proxy env vars captured from the pane
  proxy = "auto",              -- shorthand: "auto" | "http://host:port" | { http=..., https=..., all=..., no_proxy=... } | false
  env = {},                    -- static env vars injected on resume
  extra_env = {},              -- additional env var names to keep from the original pane
  before_resume = nil,         -- list of presets ("proxy_wait", "direnv") or shell commands (or false)
  wrap = {},                   -- command wrapper argv prepended to resumed agent (or false)
  after_resume = {},           -- shell commands run after agent exits (or false; zero overhead when empty)
  per_agent = {},              -- per-agent overrides/additions
  proxy_wait_timeout = 60,     -- timeout seconds for built-in "proxy_wait" preset
  proxy_wait_url = nil,        -- custom probe URL string or { agy = "https://...", ... }
  codex_inherit_env = true,    -- pass `-c shell_environment_policy.inherit=all` for codex yolo resumes
}
```

## Diagnostics

```sh
rex-resume doctor             # verify trust rules, lifecycle hooks, agents, agy hook & proxy probe
rex-resume hooks              # inspect global & per-agent before/env/wrap/after pipeline
rex-resume hooks --agent agy  # inspect resolved pipeline for one agent
rex-resume update             # update to the latest version (--check to inspect)
rex config check              # inspect every resume rule loaded by Rex
```

## Rex Plugin Suite

- **[RexStage](https://github.com/wuyuxiangX/rexstage)** — Native rich-media preview workspace beside Rex (Web, HTML, offline Markdown/Mermaid/KaTeX, Image Diff, Video 206, PDF, Remote Hub)
- **[rex-worktree](https://github.com/wuyuxiangX/rex-worktree)** — Native Git worktree workflow (`1 Repo = 1 Session, 1 Worktree = 1 Tab`)
- **[rex-agent-resume](https://github.com/wuyuxiangX/rex-agent-resume)** — Restore AI coding agent sessions across Rex restarts with composable lifecycle slots

## License

MIT © [wuyuxiangX](https://github.com/wuyuxiangX)
