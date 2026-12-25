# Agent CLI Guide for `rex-agent-resume`

Quick reference for coding agents managing or troubleshooting `rex-agent-resume`.

## Commands

```sh
rex-resume doctor                  # Full health check (JSON with --json)
rex-resume hooks                   # Inspect resolved before/env/wrap/after lifecycle pipeline
rex-resume hooks --agent agy       # Inspect lifecycle plan for a single agent (--json supported)
rex-resume install-hooks           # Install/upgrade the lightweight ~/.zshrc or ~/.bashrc lifecycle hook
rex-resume uninstall-hooks         # Remove the lifecycle hook from shell rc
rex-resume install-hook agy        # Wire agy OSC 7577 hook into ~/.gemini/config/hooks.json
rex-resume uninstall-hook agy      # Remove agy OSC 7577 hook
rex-resume wait-ready --agent agy  # Built-in pre-hook preset: wait for network/proxy HTTPS readiness
rex-resume update [--check|--force] # Self-update from GitHub
rex config check                   # Verify all resume.trust.* rules loaded by Rex
```

## Lifecycle Slots (`~/.config/rex/init.lua`)

`require("rex-agent-resume").setup{ ... }` writes the resolved lifecycle manifest to `~/.config/rex/rex-agent-resume/lifecycle.json` whenever Rex loads `init.lua`:

- `env`: static env vars injected on resume (never clobbers vars explicitly present in `rex_vars`)
- `before_resume`: ordered list of presets (`"proxy_wait"`, `"direnv"`) or shell commands run in the resuming shell prior to `exec`
- `wrap`: command wrapper argv prepended to `rex_argv` (e.g. `{ "caffeinate", "-i" }`)
- `after_resume`: shell commands run after the resumed agent exits (receives `REX_RESUME_AGENT`, `REX_RESUME_EXIT_CODE`, `REX_RESUME_CWD`; zero wrapper overhead when empty)
- `per_agent`: per-agent overrides/additions (`before_resume = false` disables global pre-hooks for that agent)
- Drop-in directories: `~/.config/rex/resume-hooks.d/{before,after}/` and `<phase>/<agent>/` (`*.source.sh` sourced in-shell; executable files executed directly)
