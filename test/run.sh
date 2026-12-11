#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
export TEST_ROOT="$tmp" TEST_PROJECT="$repo_dir" XDG_STATE_HOME="$tmp/state"

if command -v luajit >/dev/null 2>&1; then
  luajit "$repo_dir/test/sesh.lua"
elif command -v lua5.1 >/dev/null 2>&1; then
  lua5.1 "$repo_dir/test/sesh.lua"
else
  echo 'Tests require LuaJIT or Lua 5.1' >&2
  exit 1
fi
