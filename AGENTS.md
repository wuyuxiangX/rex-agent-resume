# rex-agent-resume (`rex-resume` CLI) for coding agents

`rex-agent-resume` ensures coding agents (`agy`, `codex`, `pi`, `claude`, `gemini`,
`opencode`, `copilot`, `crush`, `vibe`) restore cleanly — with their exact session,
permission tier, flags, and proxy environment — whenever [Rex](https://www.superlogical.com/rex) restarts.

## CLI commands

```sh
rex-resume doctor [--json]               # verify active Rex resume rules, installed agents, and agy hook
rex-resume install-hook agy              # safely merge the OSC 7577 hook into ~/.gemini/config/hooks.json
rex-resume uninstall-hook agy            # remove only the rex-program-resume hook entry
```

## Notes

- Zero-config default: `require("rex-agent-resume").setup{}` restores everything as launched without escalating normal sessions.
- If the user relies on a local shell proxy that Rex Server (LaunchServices) does not inherit, set `proxy = "http://127.0.0.1:PORT"` in `setup{}`.
- Verify rules anytime with `rex config check`.
