-- rex-agent-resume: Restore AI coding agent sessions exactly as you left them across Rex restarts.
--
-- Supports 9 coding agents out of the box:
--   - Full multi-restart & permission-tiered rules: agy, codex, pi
--   - Proxy & custom env preservation for Rex built-ins: claude, gemini, opencode, copilot, crush, vibe
--
-- Default zero-config usage in ~/.config/rex/init.lua:
--
--   require("rex-agent-resume").setup{}
--
-- Optional configuration:
--
--   require("rex-agent-resume").setup{
--     agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
--     preserve_permissions = true, -- Restore --yolo / --full-auto / --dangerously-skip-permissions / --approve as-is
--     keep_proxy_env = true,       -- Keep http_proxy / https_proxy / all_proxy / no_proxy on resumed agents
--     proxy = "auto",              -- "auto" (read env) | "http://127.0.0.1:7890" | { http=..., https=..., all=..., no_proxy=... } | false
--     codex_inherit_env = true,    -- Pass `-c shell_environment_policy.inherit=all` when resuming codex in yolo mode
--     extra_env = {},              -- Additional env var names to keep, e.g. { "ANTHROPIC_BASE_URL" }
--   }

local M = {}

local BUILTIN_AGENTS = {
  claude = true,
  copilot = true,
  crush = true,
  gemini = true,
  opencode = true,
  vibe = true,
}

local PROXY_ENV_KEYS = {
  "https_proxy",
  "http_proxy",
  "all_proxy",
  "no_proxy",
  "HTTPS_PROXY",
  "HTTP_PROXY",
  "ALL_PROXY",
  "NO_PROXY",
}

local defaults = {
  agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
  preserve_permissions = true,
  keep_proxy_env = true,
  proxy = "auto",
  codex_inherit_env = true,
  extra_env = {},
}

local function to_set(list)
  local s = {}
  if type(list) == "table" then
    for _, v in ipairs(list) do s[v] = true end
  end
  return s
end

local function resolve_detected_proxy_args(proxy_opt)
  if not proxy_opt then return nil end

  local https_p, http_p, all_p, no_p
  if proxy_opt == "auto" then
    https_p = os.getenv("https_proxy") or os.getenv("HTTPS_PROXY")
    http_p = os.getenv("http_proxy") or os.getenv("HTTP_PROXY")
    all_p = os.getenv("all_proxy") or os.getenv("ALL_PROXY")
    no_p = os.getenv("no_proxy") or os.getenv("NO_PROXY")
  elseif type(proxy_opt) == "string" and proxy_opt ~= "" then
    https_p = proxy_opt
    http_p = proxy_opt
    local host_port = proxy_opt:match("^https?://(.+)$")
    if host_port then
      all_p = "socks5://" .. host_port
    end
  elseif type(proxy_opt) == "table" then
    https_p = proxy_opt.https or proxy_opt.https_proxy
    http_p = proxy_opt.http or proxy_opt.http_proxy
    all_p = proxy_opt.all or proxy_opt.all_proxy
    no_p = proxy_opt.no_proxy or proxy_opt.no
  end

  local env_args = {}
  if https_p and https_p ~= "" then table.insert(env_args, "https_proxy=" .. https_p) end
  if http_p and http_p ~= "" then table.insert(env_args, "http_proxy=" .. http_p) end
  if all_p and all_p ~= "" then table.insert(env_args, "all_proxy=" .. all_p) end
  if no_p and no_p ~= "" then table.insert(env_args, "no_proxy=" .. no_p) end

  if #env_args == 0 then return nil end
  table.insert(env_args, 1, "/usr/bin/env")
  return env_args
end

local function wrap_env(env_prefix, cmd)
  if not env_prefix then return cmd end
  local out = {}
  for _, v in ipairs(env_prefix) do table.insert(out, v) end
  for _, v in ipairs(cmd) do table.insert(out, v) end
  return out
end

local function copy_flags(src)
  local out = {}
  for k, v in pairs(src) do
    if type(v) == "table" then
      local t = {}
      for tk, tv in pairs(v) do t[tk] = tv end
      out[k] = t
    else
      out[k] = v
    end
  end
  return out
end

local function make_drop_flags(base_flags, refuse_keys, extra_drop)
  local out = {}
  for k, v in pairs(base_flags) do
    if type(v) == "table" then
      out[k] = { "drop", values = v.values }
    else
      out[k] = "drop"
    end
  end
  for _, k in ipairs(extra_drop or {}) do
    out[k] = "drop"
  end
  for _, k in ipairs(refuse_keys or {}) do
    out[k] = "refuse"
  end
  return out
end

local function setup_agy(make_env, preserve_permissions)
  local flags = {
    ["--dangerously-skip-permissions"] = preserve_permissions and "keep" or "drop",
    ["--add-dir"] = { "keep", values = 1 },
    ["--agent"] = { "keep", values = 1 },
    ["--disable-slash-commands"] = "keep",
    ["--effort"] = { "keep", values = 1 },
    ["--log-file"] = { "keep", values = 1 },
    ["--mode"] = { "keep", values = 1 },
    ["--model"] = { "keep", values = 1 },
    ["--no-server"] = "keep",
    ["--project"] = { "keep", values = 1 },
    ["--remote-agent"] = "keep",
    ["--remote-control"] = "keep",
    ["--sandbox"] = "keep",
    ["--server"] = "keep",
    ["--settings"] = { "keep", values = 1 },
    ["-c"] = "drop",
    ["--continue"] = "drop",
    ["-r"] = { "drop", values = 1 },
    ["--resume"] = { "drop", values = 1 },
    ["--conversation"] = { "drop", values = 1 },
    ["-i"] = { "drop", values = 1 },
    ["--prompt-interactive"] = { "drop", values = 1 },
    ["--hub"] = "drop",
    ["--hub-port"] = { "drop", values = 1 },
    ["--new-project"] = "drop",
  }

  rex.set("resume.trust.agy", {
    command = { "agy", "--resume", rex.match.uuid },
    except = {
      "acp", "agent", "agents", "agentview", "changelog", "conversations",
      "help", "install", "login", "logout", "mcp", "mic-serve",
      "models", "plugin", "plugins", "remote-control", "server", "update", "usage",
    },
    flags = flags,
    env = make_env(),
    detect = true,
  })
end

local function setup_codex(make_env, env_prefix, preserve_permissions, inherit_env)
  local codex_env = make_env({ CODEX_HOME = "keep" })

  local keep_flags = {
    ["-c"] = { "keep", values = 1 },
    ["--config"] = { "keep", values = 1 },
    ["--enable"] = { "keep", values = 1 },
    ["--disable"] = { "keep", values = 1 },
    ["-i"] = { "drop", values = "many" },
    ["--image"] = { "drop", values = "many" },
    ["-m"] = { "keep", values = 1 },
    ["--model"] = { "keep", values = 1 },
    ["--oss"] = "keep",
    ["--local-provider"] = { "keep", values = 1 },
    ["-p"] = { "keep", values = 1 },
    ["--profile"] = { "keep", values = 1 },
    ["-s"] = { "keep", values = 1 },
    ["--sandbox"] = { "keep", values = 1 },
    ["-a"] = { "keep", values = 1 },
    ["--ask-for-approval"] = { "keep", values = 1 },
    ["-C"] = { "drop", values = 1 },
    ["--cd"] = { "drop", values = 1 },
    ["--add-dir"] = { "keep", values = 1 },
    ["--worktree"] = "drop",
    ["--approve-for-me"] = preserve_permissions and "keep" or "drop",
    ["--full-auto"] = preserve_permissions and "keep" or "drop",
    ["--dangerously-bypass-approvals-and-sandbox"] = preserve_permissions and "keep" or "drop",
    ["--yolo"] = preserve_permissions and "keep" or "drop",
    ["--dangerously-bypass-hook-trust"] = preserve_permissions and "keep" or "drop",
    ["--search"] = "keep",
    ["--no-alt-screen"] = "keep",
    ["--no-daemon"] = "keep",
    ["--include-non-interactive"] = "keep",
    ["--remote"] = { "keep", values = 1 },
    ["--remote-auth-token-env"] = { "keep", values = 1 },
    ["--strict-config"] = "keep",
    ["--cloud"] = "keep",
    ["--env"] = { "keep", values = 1 },
    ["--last"] = "drop",
    ["--all"] = "drop",
  }

  local base_drop = copy_flags(keep_flags)
  base_drop["--last"] = nil
  base_drop["--all"] = nil

  local plain_run = wrap_env(env_prefix, { "codex", "resume", "--last" })
  local full_run = preserve_permissions
    and wrap_env(env_prefix, { "codex", "resume", "--last", "--full-auto" })
    or plain_run
  local yolo_cmd = { "codex", "resume", "--last", "--dangerously-bypass-approvals-and-sandbox" }
  if inherit_env then
    table.insert(yolo_cmd, "-c")
    table.insert(yolo_cmd, "shell_environment_policy.inherit=all")
  end
  local yolo_run = preserve_permissions and wrap_env(env_prefix, yolo_cmd) or plain_run

  -- Exact UUID resume (OSC 7577 or manual `codex resume <uuid>`)
  rex.set("resume.trust.codex", {
    command = { "codex", "resume", rex.match.uuid },
    flags = keep_flags,
    env = codex_env,
    detect = true,
  })

  -- Already-resumed states (`codex resume --last ...`) for lossless N-th restarts
  rex.set("resume.trust.codex_resumed_yolo", {
    command = { "codex", "resume", "--last", "--dangerously-bypass-approvals-and-sandbox" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo" }, { "--last", "--all" }),
    env = codex_env,
    run = yolo_run,
    detect = true,
  })
  rex.set("resume.trust.codex_resumed_full", {
    command = { "codex", "resume", "--last", "--full-auto" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo", "--full-auto" }, { "--last", "--all" }),
    env = codex_env,
    run = full_run,
    detect = true,
  })
  rex.set("resume.trust.codex_resumed", {
    command = { "codex", "resume", "--last" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo", "--full-auto" }, { "--last", "--all" }),
    env = codex_env,
    run = plain_run,
    detect = true,
  })

  -- Fresh launch states (`codex ...`), tiered strictly so normal sessions never escalate
  rex.set("resume.trust.codex_auto_yolo", {
    command = { "codex", "--dangerously-bypass-approvals-and-sandbox" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo" }),
    env = codex_env,
    run = yolo_run,
    detect = true,
  })
  rex.set("resume.trust.codex_auto_yolo_alias", {
    command = { "codex", "--yolo" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo" }),
    env = codex_env,
    run = yolo_run,
    detect = true,
  })
  rex.set("resume.trust.codex_auto_full", {
    command = { "codex", "--full-auto" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo", "--full-auto" }),
    env = codex_env,
    run = full_run,
    detect = true,
  })
  rex.set("resume.trust.codex_auto", {
    command = { "codex" },
    flags = make_drop_flags(base_drop, { "--dangerously-bypass-approvals-and-sandbox", "--yolo", "--full-auto" }),
    env = codex_env,
    run = plain_run,
    detect = true,
  })
end

local function setup_pi(make_env, env_prefix, preserve_permissions)
  local pi_env = make_env({
    PI_CODING_AGENT_DIR = "keep",
    PI_CODING_AGENT_SESSION_DIR = "keep",
  })

  local keep_flags = {
    ["-c"] = "drop",
    ["--continue"] = "drop",
    ["-r"] = "drop",
    ["--resume"] = "drop",
    ["--provider"] = { "keep", values = 1 },
    ["--model"] = { "keep", values = 1 },
    ["--models"] = { "keep", values = 1 },
    ["--thinking"] = { "keep", values = 1 },
    ["--session"] = { "drop", values = 1 },
    ["--session-id"] = { "drop", values = 1 },
    ["--fork"] = { "drop", values = 1 },
    ["--session-dir"] = { "keep", values = 1 },
    ["--agent-dir"] = { "keep", values = 1 },
    ["-n"] = { "keep", values = 1 },
    ["--name"] = { "keep", values = 1 },
    ["--mode"] = { "keep", values = 1 },
    ["--tui-mode"] = { "keep", values = 1 },
    ["--preset"] = { "keep", values = 1 },
    ["-e"] = { "keep", values = 1 },
    ["--extension"] = { "keep", values = 1 },
    ["-t"] = { "keep", values = 1 },
    ["--tools"] = { "keep", values = 1 },
    ["-xt"] = { "keep", values = 1 },
    ["--exclude-tools"] = { "keep", values = 1 },
    ["--skill"] = { "keep", values = 1 },
    ["--theme"] = { "keep", values = 1 },
    ["--use-theme"] = { "keep", values = 1 },
    ["-a"] = preserve_permissions and "keep" or "drop",
    ["--approve"] = preserve_permissions and "keep" or "drop",
    ["-na"] = "keep",
    ["--no-approve"] = "keep",
    ["--offline"] = "keep",
    ["--verbose"] = "keep",
    ["--no-mcp"] = "keep",
    ["--no-lens"] = "keep",
    ["--no-lsp"] = "keep",
    ["--no-autoformat"] = "keep",
    ["--immediate-format"] = "keep",
    ["-ne"] = "keep",
    ["--no-extensions"] = "keep",
    ["-ns"] = "keep",
    ["--no-skills"] = "keep",
    ["-nt"] = "keep",
    ["--no-tools"] = "keep",
    ["-nbt"] = "keep",
    ["--no-builtin-tools"] = "keep",
    ["-nc"] = "keep",
    ["--no-context-files"] = "keep",
    ["--no-themes"] = "keep",
  }

  local plain_run = wrap_env(env_prefix, { "pi", "--continue" })
  local approve_run = preserve_permissions
    and wrap_env(env_prefix, { "pi", "--continue", "--approve" })
    or plain_run

  rex.set("resume.trust.pi", {
    command = { "pi", "--session", rex.match.uuid },
    flags = keep_flags,
    env = pi_env,
    detect = true,
  })
  rex.set("resume.trust.pi_resumed_approve", {
    command = { "pi", "--continue", "--approve" },
    flags = make_drop_flags(keep_flags, { "--approve", "-a" }),
    env = pi_env,
    run = approve_run,
    detect = true,
  })
  rex.set("resume.trust.pi_resumed", {
    command = { "pi", "--continue" },
    flags = make_drop_flags(keep_flags, { "--approve", "-a" }),
    env = pi_env,
    run = plain_run,
    detect = true,
  })
  rex.set("resume.trust.pi_auto_approve", {
    command = { "pi", "--approve" },
    flags = make_drop_flags(keep_flags, { "--continue", "-c", "--approve", "-a" }),
    env = pi_env,
    run = approve_run,
    detect = true,
  })
  rex.set("resume.trust.pi_auto_approve_short", {
    command = { "pi", "-a" },
    flags = make_drop_flags(keep_flags, { "--continue", "-c", "--approve", "-a" }),
    env = pi_env,
    run = approve_run,
    detect = true,
  })
  rex.set("resume.trust.pi_auto", {
    command = { "pi" },
    flags = make_drop_flags(keep_flags, { "--continue", "-c", "--approve", "-a" }),
    env = pi_env,
    run = plain_run,
    detect = true,
  })
end

function M.setup(opts)
  local cfg = {}
  for k, v in pairs(defaults) do cfg[k] = v end
  if type(opts) == "table" then
    for k, v in pairs(opts) do cfg[k] = v end
  end

  local enabled = to_set(cfg.agents)
  local keep_env_keys = {}
  if cfg.keep_proxy_env then
    for _, k in ipairs(PROXY_ENV_KEYS) do table.insert(keep_env_keys, k) end
  end
  if type(cfg.extra_env) == "table" then
    for _, k in ipairs(cfg.extra_env) do
      if type(k) == "string" and k ~= "" then table.insert(keep_env_keys, k) end
    end
  end

  local function make_env(extra)
    local env = {}
    for _, k in ipairs(keep_env_keys) do env[k] = "keep" end
    if type(extra) == "table" then
      for k, v in pairs(extra) do env[k] = v end
    end
    return env
  end

  local env_prefix = resolve_detected_proxy_args(cfg.proxy)

  -- Built-in Rex agents: append proxy & custom env keys
  for agent, _ in pairs(BUILTIN_AGENTS) do
    if enabled[agent] then
      for _, k in ipairs(keep_env_keys) do
        rex.set("resume.trust." .. agent .. ".env." .. k, "keep")
      end
    end
  end

  if enabled.agy then
    setup_agy(make_env, cfg.preserve_permissions)
  end
  if enabled.codex then
    setup_codex(make_env, env_prefix, cfg.preserve_permissions, cfg.codex_inherit_env)
  end
  if enabled.pi then
    setup_pi(make_env, env_prefix, cfg.preserve_permissions)
  end
end

return M
