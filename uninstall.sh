#!/bin/sh
set -eu

config_file="${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}"
config="$(dirname "$config_file")"
bindir="${PREFIX:-$HOME/.local}/bin"

if [ -x "$bindir/rex-resume" ]; then
  "$bindir/rex-resume" uninstall-hook agy >/dev/null 2>&1 || true
  "$bindir/rex-resume" uninstall-shell-wait >/dev/null 2>&1 || true
fi

rm -f "$bindir/rex-resume" "$bindir/rex-agy-resume-hook"
rm -rf "$config/rex-agent-resume"

if [ -f "$config_file" ] && grep -Eqs "require[[:space:]]*\(?[\"']rex-agent-resume[\"']" "$config_file"; then
  backup="$(mktemp)"
  cp "$config_file" "$backup"
  awk '
    BEGIN { skip = 0; depth = 0 }
    {
      if (!skip && $0 ~ /require[[:space:]]*\(?["'\'']rex-agent-resume["'\'']/) {
        line = $0
        opens = gsub(/\{/, "{", line)
        closes = gsub(/\}/, "}", line)
        if (opens > closes) {
          skip = 1
          depth = opens - closes
        }
        next
      }
      if (skip) {
        line = $0
        opens = gsub(/\{/, "{", line)
        closes = gsub(/\}/, "}", line)
        depth += opens - closes
        if (depth <= 0) skip = 0
        next
      }
      print
    }
  ' "$backup" > "$config_file"
  if command -v rex >/dev/null 2>&1 && rex config check --help >/dev/null 2>&1 && ! rex config check "$config_file" >/dev/null 2>&1; then
    cp "$backup" "$config_file"
    echo "warning: couldn't safely edit $config_file automatically; remove require(\"rex-agent-resume\") manually." >&2
  fi
  rm -f "$backup"
fi

rex config reload >/dev/null 2>&1 || true
echo "removed rex-agent-resume."
