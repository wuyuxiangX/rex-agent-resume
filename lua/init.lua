-- rex-agent-resume: Restore AI coding agent sessions in Rex exactly as you left them,
-- with composable before_resume / env / wrap / after_resume lifecycle slots.
--
-- Default zero-config usage in ~/.config/rex/init.lua:
--
--   require("rex-agent-resume").setup{}
--
-- Lifecycle slots & recipes (all optional):
--
--   require("rex-agent-resume").setup{
--     agents = { "agy", "codex", "pi", "claude", "gemini", "opencode", "copilot", "crush", "vibe" },
--     preserve_permissions = true,      -- Restore --yolo / --full-auto / --dangerously-skip-permissions / --approve as-is
--     keep_proxy_env = true,            -- Preserve proxy env vars captured by Rex
--     proxy = "auto",                   -- Shorthand: "auto" | "http://127.0.0.1:7890" | { http=..., https=..., all=..., no_proxy=... } | false
--     env = {},                         -- Static env vars injected on resume, e.g. { ANTHROPIC_BASE_URL = "https://..." }
--     extra_env = {},                   -- Additional env var names to keep from the original pane
--     before_resume = nil,              -- Pre-resume slot: list of presets ("proxy_wait", "direnv") or shell commands
--     wrap = {},                        -- Wrapper argv prepended to resumed agent, e.g. { "caffeinate", "-i" }
--     after_resume = {},                -- Post-exit slot: shell commands run after agent exits (zero overhead when empty)
--     per_agent = {},                   -- Per-agent overrides/additions: { agy = { before_resume = {...}, wrap = {...} } }
--     proxy_wait_timeout = 60,          -- Optional timeout (seconds) for the built-in "proxy_wait" preset
--     proxy_wait_url = nil,             -- Optional probe URL string or { agy = "https://...", ... }
--     codex_inherit_env = true,         -- Pass `-c shell_environment_policy.inherit=all` when resuming codex in yolo mode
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
  env = {},
  extra_env = {},
  before_resume = nil,
  wrap = {},
  after_resume = {},
  per_agent = {},
  proxy_wait_timeout = 60,
  proxy_wait_url = nil,
  codex_inherit_env = true,
}

local function to_set(list)
  local s = {}
  if type(list) == "table" then
    for _, v in ipairs(list) do s[v] = true end
  end
  return s
end

local function normalize_str_list(val)
  local out = {}
  if type(val) == "string" then
    if val ~= "" then table.insert(out, val) end
  elseif type(val) == "table" then
    for _, v in ipairs(val) do
      if type(v) == "string" and v ~= "" then
        table.insert(out, v)
      end
    end
  end
  return out
end

local function normalize_env_map(val)
  local out = {}
  if type(val) == "table" then
    for k, v in pairs(val) do
      if type(k) == "string" and k ~= "" and v ~= nil and tostring(v) ~= "" then
        out[k] = tostring(v)
      end
    end
  end
  return out
end

local function resolve_proxy_env_map(proxy_opt)
  if not proxy_opt then return {}, false end

  local https_p, http_p, all_p, no_p
  local explicit = false
  if proxy_opt == "auto" then
    https_p = os.getenv("https_proxy") or os.getenv("HTTPS_PROXY")
    http_p = os.getenv("http_proxy") or os.getenv("HTTP_PROXY")
    all_p = os.getenv("all_proxy") or os.getenv("ALL_PROXY")
    no_p = os.getenv("no_proxy") or os.getenv("NO_PROXY")
  elseif type(proxy_opt) == "string" and proxy_opt ~= "" then
    explicit = true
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
    if (https_p and https_p ~= "") or (http_p and http_p ~= "") or (all_p and all_p ~= "") then
      explicit = true
    end
  end

  local out = {}
  if https_p and https_p ~= "" then out.https_proxy = https_p end
  if http_p and http_p ~= "" then out.http_proxy = http_p end
  if all_p and all_p ~= "" then out.all_proxy = all_p end
  if no_p and no_p ~= "" then out.no_proxy = no_p end
  return out, explicit
end

local function env_map_to_prefix(env_map)
  local keys = {}
  for k, _ in pairs(env_map) do table.insert(keys, k) end
  table.sort(keys)
  if #keys == 0 then return nil end
  local args = { "/usr/bin/env" }
  for _, k in ipairs(keys) do
    table.insert(args, k .. "=" .. env_map[k])
  end
  return args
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

local function lifecycle_manifest_path()
  local cfg_file = os.getenv("REX_CONFIG")
  if cfg_file and cfg_file ~= "" then
    local dir = cfg_file:match("^(.*)/[^/]+$")
    if dir and dir ~= "" then
      return dir .. "/rex-agent-resume/lifecycle.json"
    end
  end
  local xdg = os.getenv("XDG_CONFIG_HOME")
  local base = (xdg and xdg ~= "") and xdg or ((os.getenv("HOME") or "") .. "/.config")
  return base .. "/rex/rex-agent-resume/lifecycle.json"
end

local function json_array(t)
  if type(t) ~= "table" then t = {} end
  local ok_fn, fn = pcall(function() return rex and rex.json and rex.json.array end)
  if ok_fn and type(fn) == "function" then
    local ok, arr = pcall(fn, t)
    if ok and arr ~= nil then return arr end
  end
  return t
end

local function server_log(level, msg)
  local ok_fn, fn = pcall(function() return rex and rex.log end)
  if ok_fn and type(fn) == "function" then
    pcall(fn, level or "info", "[rex-agent-resume] " .. tostring(msg))
  end
end

local function write_lifecycle_manifest(manifest)
  if type(rex) ~= "table" or type(rex.json) ~= "table" or type(rex.json.encode) ~= "function" then return end

  local ok_enc, encoded = pcall(rex.json.encode, manifest)
  if not ok_enc or type(encoded) ~= "string" or encoded == "" then
    server_log("warn", "failed to encode lifecycle manifest")
    return
  end

  local path = lifecycle_manifest_path()
  local parent = path:match("^(.*)/[^/]+$")

  -- Rex 1.1.0+ native rex.fs fast path (auto-creates parent directory safely)
  local ok_fs, fs = pcall(function() return rex.fs end)
  if ok_fs and type(fs) == "table" then
    local read_fn = (type(fs.read) == "function" and fs.read) or (type(fs.read_file) == "function" and fs.read_file)
    local write_fn = (type(fs.write) == "function" and fs.write) or (type(fs.write_file) == "function" and fs.write_file)
    if read_fn and write_fn then
      if parent and parent ~= "" and type(fs.mkdir) == "function" then
        pcall(fs.mkdir, parent, { parents = true })
        pcall(fs.mkdir, parent)
      end
      local ok_r, existing = pcall(read_fn, path)
      if ok_r and existing == encoded then return end
      local ok_w, wres = pcall(write_fn, path, encoded)
      if ok_w and wres ~= false and wres ~= nil then return end
    end
  end

  -- Rex 1.0.x fallback via standard io.open
  if type(io) ~= "table" or type(io.open) ~= "function" then return end
  local rf = io.open(path, "r")
  if rf then
    local existing = rf:read("*a")
    rf:close()
    if existing == encoded then return end
  end

  local wf, werr = io.open(path, "w")
  if wf then
    wf:write(encoded)
    wf:close()
  else
    server_log("warn", "could not write lifecycle manifest " .. tostring(path) .. ": " .. tostring(werr))
  end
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
  local explicit_before = false
  if type(opts) == "table" then
    if opts.before_resume ~= nil then explicit_before = true end
    for k, v in pairs(opts) do cfg[k] = v end
  end

  local enabled = to_set(cfg.agents)
  local proxy_env, proxy_explicit = resolve_proxy_env_map(cfg.proxy)
  local merged_env = {}
  for k, v in pairs(proxy_env) do merged_env[k] = v end
  for k, v in pairs(normalize_env_map(cfg.env)) do merged_env[k] = v end

  -- Resolve per-agent slot overrides/additions
  local per_agent_manifest = {}
  local per_agent_env_keys = {}
  if type(cfg.per_agent) == "table" then
    for agent, acfg in pairs(cfg.per_agent) do
      if type(agent) == "string" and agent ~= "" and type(acfg) == "table" then
        local aenv = normalize_env_map(acfg.env)
        for k, _ in pairs(aenv) do per_agent_env_keys[k] = true end
        local entry = {
          env = aenv,
          before_resume = json_array(normalize_str_list(acfg.before_resume)),
          wrap = json_array(normalize_str_list(acfg.wrap)),
          after_resume = json_array(normalize_str_list(acfg.after_resume)),
        }
        if acfg.before_resume == false then entry.disable_global_before = true end
        if acfg.after_resume == false then entry.disable_global_after = true end
        if acfg.wrap == false then entry.disable_global_wrap = true end
        per_agent_manifest[agent] = entry
      end
    end
  end

  -- Collect all env var names Rex should preserve on resume
  local keep_env_set = {}
  local keep_env_keys = {}
  local function add_keep_key(k)
    if type(k) == "string" and k ~= "" and not keep_env_set[k] then
      keep_env_set[k] = true
      table.insert(keep_env_keys, k)
    end
  end
  if cfg.keep_proxy_env then
    for _, k in ipairs(PROXY_ENV_KEYS) do add_keep_key(k) end
  end
  if type(cfg.extra_env) == "table" then
    for _, k in ipairs(cfg.extra_env) do add_keep_key(k) end
  end
  for k, _ in pairs(merged_env) do add_keep_key(k) end
  for k, _ in pairs(per_agent_env_keys) do add_keep_key(k) end

  local function make_env(extra)
    local env = {}
    for _, k in ipairs(keep_env_keys) do env[k] = "keep" end
    if type(extra) == "table" then
      for k, v in pairs(extra) do env[k] = v end
    end
    return env
  end

  -- Resolve global lifecycle slots
  local before_list
  if explicit_before then
    before_list = (cfg.before_resume == false) and {} or normalize_str_list(cfg.before_resume)
  elseif proxy_explicit then
    -- Backward-compatible default: explicit proxy enables the built-in proxy_wait preset.
    before_list = { "proxy_wait" }
  else
    before_list = {}
  end

  local wrap_list = (cfg.wrap == false) and {} or normalize_str_list(cfg.wrap)
  local after_list = (cfg.after_resume == false) and {} or normalize_str_list(cfg.after_resume)

  local enabled_list = {}
  if type(cfg.agents) == "table" then
    for _, a in ipairs(cfg.agents) do
      if type(a) == "string" and a ~= "" then table.insert(enabled_list, a) end
    end
  end

  local manifest = {
    version = 1,
    agents = json_array(enabled_list),
    env = merged_env,
    before_resume = json_array(before_list),
    wrap = json_array(wrap_list),
    after_resume = json_array(after_list),
    per_agent = per_agent_manifest,
    proxy_wait_timeout = tonumber(cfg.proxy_wait_timeout) or 60,
  }
  if type(cfg.proxy_wait_url) == "string" and cfg.proxy_wait_url ~= "" then
    manifest.proxy_wait_url = cfg.proxy_wait_url
  elseif type(cfg.proxy_wait_url) == "table" then
    manifest.proxy_wait_urls = normalize_env_map(cfg.proxy_wait_url)
  end
  pcall(write_lifecycle_manifest, manifest)

  -- Built-in Rex agents: append kept env keys
  for agent, _ in pairs(BUILTIN_AGENTS) do
    if enabled[agent] then
      for _, k in ipairs(keep_env_keys) do
        rex.set("resume.trust." .. agent .. ".env." .. k, "keep")
      end
    end
  end

  local env_prefix = env_map_to_prefix(merged_env)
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
