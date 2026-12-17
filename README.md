# rex-agent-resume

**Restore AI coding agent sessions in [Rex](https://www.superlogical.com/rex) exactly as you left them — zero config out of the box.**

[中文说明](README.zh-CN.md) · [Agent CLI Guide](AGENTS.md)

---

## Why rex-agent-resume

Rex ships with a built-in Program Resume protocol (`resume.trust` + `OSC 7577`), but running multiple coding agents across frequent Rex restarts hits four real-world gaps:

- **Covers agents Rex doesn't bundle yet** — adds complete resume trust rules for **Codex** (`codex`), **Pi** (`pi`), and **Antigravity CLI** (`agy`), while preserving proxy/env vars across all 6 built-in agents (`claude`, `gemini`, `opencode`, `copilot`, `crush`, `vibe`).
- **Exact permission tiering (never silently escalates)** — a normal `codex` or `pi` resumes normally; a session launched with `--yolo`, `--dangerously-bypass-approvals-and-sandbox`, `--full-auto`, `--dangerously-skip-permissions`, or `--approve` resumes with the exact same permission tier and model flags.
- **Survives back-to-back restarts** — matches both fresh launches and already-resumed states (`codex resume --last`, `pi --continue`, `agy --resume <uuid>`) with `detect = true`, so restarting Rex 2, 3, or 10 times in a row without sending a new prompt never drops your session.
- **Keeps proxy & custom env vars intact** — preserves `http_proxy`, `https_proxy`, `all_proxy`, `no_proxy` (plus agent home vars like `CODEX_HOME` and `PI_CODING_AGENT_DIR`), with optional 1-line proxy injection for LaunchServices setups where Rex Server doesn't inherit shell `.zshrc` env vars.
- **Automatic `agy` OSC 7577 hook** — installs a lightweight HMAC-signed PTY hook in `~/.gemini/config/hooks.json` (merging cleanly without overwriting your other hooks) so `agy` resumes the exact conversation UUID per tab.

## Install

Requires `python3` and [Rex](https://www.superlogical.com/rex/docs/installation).

```sh
curl -fsSL https://raw.githubusercontent.com/wuyuxiangX/rex-agent-resume/main/install.sh | sh
```

*(Or clone and run `./install.sh`; uninstall anytime with `~/.local/share/rex-agent-resume/uninstall.sh`.)*

## Usage

### Default (zero config — restore everything as-is)

```lua
require("rex-agent-resume").setup{}
```

### Optional: local proxy & custom options

If you use a local proxy defined only in `~/.zshrc` (so macOS LaunchServices doesn't pass it to Rex Server), add one line:

```lua
require("rex-agent-resume").setup{
  proxy = "http://127.0.0.1:7890", -- applies to http_proxy, https_proxy, and socks5 all_proxy
}
```

Full options (all optional):

```lua
require("rex-agent-resume").setup{
  agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
  preserve_permissions = true, -- set false to drop --yolo / --full-auto / --approve on resume
  keep_proxy_env = true,       -- keep http_proxy / https_proxy / all_proxy / no_proxy
  proxy = "auto",              -- "auto" | "http://host:port" | { http=..., https=..., all=..., no_proxy=... } | false
  codex_inherit_env = true,    -- pass `-c shell_environment_policy.inherit=all` for codex yolo resumes
  extra_env = {},              -- e.g. { "ANTHROPIC_BASE_URL", "OPENAI_BASE_URL" }
}
```

## Diagnostics

```sh
rex-resume doctor             # verify active trust rules, detected agents, agy hook, and proxy status
rex config check              # inspect every rule loaded by Rex
```

## License

MIT © [wuyuxiangX](https://github.com/wuyuxiangX)
