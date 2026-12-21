#!/bin/sh
set -eu

repo="${REX_AGENT_RESUME_REPO:-wuyuxiangX/rex-agent-resume}"
src_dir="${REX_AGENT_RESUME_SRC:-$HOME/.local/share/rex-agent-resume}"
config_file="${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}"
config="$(dirname "$config_file")"
bindir="${PREFIX:-$HOME/.local}/bin"

fail() { echo "rex-agent-resume: $*" >&2; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 is required."
command -v rex >/dev/null 2>&1 || fail "Rex and its rex command are required: https://www.superlogical.com/rex/docs/installation"

here=""
if [ -n "${0:-}" ] && [ -f "$0" ]; then
  cand="$(cd "$(dirname "$0")" && pwd -P)"
  [ -f "$cand/lua/init.lua" ] && [ -f "$cand/bin/rex-resume" ] && here="$cand"
fi

if [ -z "$here" ]; then
  command -v git >/dev/null 2>&1 || fail "git is required."
  if [ -d "$src_dir/.git" ]; then
    echo "updating source in $src_dir"
    (git -C "$src_dir" fetch --depth 1 origin HEAD >/dev/null 2>&1 &&
      git -C "$src_dir" reset --hard FETCH_HEAD >/dev/null 2>&1) ||
      fail "failed to update $src_dir. Check your network connection or remove $src_dir and retry."
  else
    echo "cloning $repo into $src_dir"
    tmp_clone="$(mktemp -d "${TMPDIR:-/tmp}/rex-agent-resume-clone.XXXXXX")"
    if ! git clone --depth 1 "https://github.com/$repo.git" "$tmp_clone/repo" >/dev/null; then
      rm -rf "$tmp_clone"
      fail "failed to clone https://github.com/$repo. Check your network connection."
    fi
    rm -rf "$src_dir"
    mkdir -p "$(dirname "$src_dir")"
    mv "$tmp_clone/repo" "$src_dir"
    rm -rf "$tmp_clone"
  fi
  here="$src_dir"
fi

mkdir -p "$bindir" "$config/rex-agent-resume"
cp "$here/bin/rex-resume" "$bindir/rex-resume"
cp "$here/hooks/rex-agy-resume-hook" "$bindir/rex-agy-resume-hook"
chmod +x "$bindir/rex-resume" "$bindir/rex-agy-resume-hook"
cp "$here/lua/init.lua" "$config/rex-agent-resume/init.lua"

if [ "$here" != "$src_dir" ]; then
  mkdir -p "$src_dir"
  cp "$here/uninstall.sh" "$src_dir/uninstall.sh"
  chmod +x "$src_dir/uninstall.sh"
fi

# Automatically wire the OSC 7577 hook for agy if Antigravity CLI is present on this machine.
if command -v agy >/dev/null 2>&1 || [ -d "$HOME/.gemini/config" ]; then
  "$bindir/rex-resume" install-hook agy --hook-bin "$bindir/rex-agy-resume-hook"
fi

# Install/update the boot-time proxy & upstream HTTPS readiness guard in the user's shell rc.
"$bindir/rex-resume" install-shell-wait || true

line='require("rex-agent-resume").setup{}'
mkdir -p "$config"
if ! grep -Eqs "require[[:space:]]*\(?[\"']rex-agent-resume[\"']" "$config_file" 2>/dev/null; then
  had_cfg=0
  if [ -f "$config_file" ]; then
    had_cfg=1
    cp "$config_file" "$config_file.before-rex-agent-resume"
  fi
  printf '\n%s\n' "$line" >> "$config_file"
  if rex config check "$config_file" >/dev/null 2>&1 || ! rex config check --help >/dev/null 2>&1; then
    echo "added $line to $config_file"
  else
    if [ "$had_cfg" -eq 1 ]; then
      cp "$config_file.before-rex-agent-resume" "$config_file"
    else
      rm -f "$config_file"
    fi
    fail "adding $line made $config_file invalid, so rex-agent-resume restored it. Add it manually, then run: rex config reload"
  fi
fi

rex config reload >/dev/null 2>&1 || echo "warning: rex config reload failed. Check with: rex config check" >&2

echo
"$bindir/rex-resume" doctor || true
echo
echo "rex-agent-resume is installed! Your coding agents will now resume as you left them across Rex restarts."
