#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script="$repo_dir/sesh-pick"

pass=0
fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}
assert_eq() {
  local got=$1 want=$2 msg=$3
  if [[ $got != "$want" ]]; then
    printf 'FAIL: %s\n  got:  %q\n  want: %q\n' "$msg" "$got" "$want" >&2
    exit 1
  fi
  pass=$((pass + 1))
}
assert_contains() {
  local haystack=$1 needle=$2 msg=$3
  if [[ $haystack != *"$needle"* ]]; then
    printf 'FAIL: %s\n  missing: %q\n  in:\n%s\n' "$msg" "$needle" "$haystack" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

echo "==> Syntax and lint"
bash -n "$script"
pass=$((pass + 1))
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "$script"
  pass=$((pass + 1))
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin" "$tmp/state" "$tmp/cfgs/nvim" "$tmp/cfgs/tmux" "$tmp/home/src/a/foo" "$tmp/home/src/b/foo"

cat >"$tmp/bin/rex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "rex $*" >>"$MOCK_LOG"

server=""
prev=""
for a in "$@"; do
  [[ $prev == -S ]] && server=$a
  prev=$a
done

case $server in
  "") scope=loc; host_id=local-host-id ;;
  "${MOCK_REMOTE_LABEL:-kidoni}") scope=rem; host_id=kidoni-id ;;
  *) exit 1 ;;
esac
state="$MOCK_SESSION_STATE.$scope"

case " $* " in
  *" whoami --json "*)
    printf '{"host_id":"%s"}\n' "$host_id"
    ;;
  *" hosts --json "*)
    echo '{"hosts":[{"host":{"label":"kidoni","host_id":"kidoni-id"}},{"host":{"label":"deadbox","host_id":"dead-id"}}]}'
    ;;
  *" client ls --json "*)
    if [[ $scope == rem ]]; then
      echo '{"clients":[{"client_id":"client:kidoni-app","info":{"kind":"app","label":"rays-mac-mini"}}]}'
    else
      echo '{"clients":[{"client_id":"client:local-app","info":{"kind":"app","label":"rays-mac-mini"}}]}'
    fi
    ;;
  *" api call "*" session.new_block "*)
    echo '{"block_id":"block:tmp-dirs-1"}'
    ;;
  *" wait "*)
    echo '{"exit_code":0}'
    ;;
  *" capture "*)
    printf 'H:/home/ray\nD:/home/ray/src/project-x\nD:/home/ray/.config/rex\n'
    ;;
  *" block close "*)
    ;;
  *" new "*)
    while [[ $1 != new ]]; do shift; done
    n=0
    if [[ -f $state.counter ]]; then n=$(<"$state.counter"); fi
    n=$((n + 1))
    id="session:$scope-new-$n"
    printf '%s\n' "$n" >"$state.counter"
    printf '%s\t%s\n' "$id" "$2" >>"$state"
    printf '{"session_id":"%s"}\n' "$id"
    ;;
  *" ls --json "*)
    {
      if [[ $scope == rem ]]; then
        printf '%s\n' $'session:rem-1\tarid-willow'
      else
        printf '%s\n' $'session:loc-1\tmisc' $'session:loc-2\tnvim'
      fi
      if [[ -f $state ]]; then cat "$state"; fi
    } | jq -Rn '{sessions: [inputs | split("\t") | {session_id: .[0], label: .[1]}]}'
    ;;
esac
EOF
chmod +x "$tmp/bin/rex"

cat >"$tmp/bin/fzf" <<'EOF'
#!/usr/bin/env bash
cat >"$MOCK_FZF_IN"
grep -E "$MOCK_PICK" "$MOCK_FZF_IN" | head -n 1
EOF
chmod +x "$tmp/bin/fzf"

cat >"$tmp/bin/zoxide" <<EOF
#!/usr/bin/env bash
printf '%s\n' "$tmp/home/src/a/foo" "$tmp/home/src/b/foo"
EOF
chmod +x "$tmp/bin/zoxide"

export PATH="$tmp/bin:$PATH"
export XDG_STATE_HOME="$tmp/state"
export MOCK_LOG="$tmp/rex.log"
export MOCK_FZF_IN="$tmp/fzf.in"
export MOCK_SESSION_STATE="$tmp/sessions"

echo "==> Test 1: list sessions (local + online remote + offline host + sesh-last priority)"
mkdir -p "$tmp/state/rex"
printf 'kidoni\tsession:rem-1\n' >"$tmp/state/rex/sesh-last"
out=$(PICK_CURRENT="session:loc-1" "$script" --list sessions)
first_line=$(printf '%s\n' "$out" | head -n 1)
assert_contains "$first_line" "arid-willow (kidoni)" "last session sorted first"
assert_contains "$out" "● nvim" "local session included"
assert_contains "$out" "○ (deadbox - offline)" "offline host row included"
if [[ $out == *"● misc"* ]]; then
  fail "current session should be excluded"
fi
pass=$((pass + 1))

echo "==> Test 2: local switch via fzf"
: >"$MOCK_LOG"
MOCK_PICK='● nvim' "$script" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" 'rex -C client:local-app do session.select session_id=session:loc-2' "local session.select"
assert_eq "$(cat "$tmp/state/rex/sesh-last")" $'\tsession:loc-1' "sesh-last records local origin"

echo "==> Test 3: remote switch via fzf"
: >"$MOCK_LOG"
MOCK_PICK='arid-willow \(kidoni\)' "$script" "client:local-app" "session:loc-2"
log=$(cat "$MOCK_LOG")
assert_contains "$log" 'rex --timeout 3s -S kidoni -C rays-mac-mini do session.select session_id=session:rem-1' "remote session.select"
assert_eq "$(cat "$tmp/state/rex/sesh-last")" $'\tsession:loc-2' "sesh-last records prior local session"

echo "==> Test 4: picking offline host exits cleanly without session.select"
: >"$MOCK_LOG"
MOCK_PICK='deadbox - offline' "$script" "client:local-app" "session:loc-1"
if grep -q 'session.select' "$MOCK_LOG"; then
  fail "offline host should not trigger session.select"
fi
assert_eq "$(cat "$tmp/state/rex/sesh-last")" $'\tsession:loc-2' "offline pick preserves sesh-last"

echo "==> Test 5: same basename on one host opens distinct sessions"
: >"$MOCK_LOG"
row_a=$'d\t  ~/src/a/foo\t'"$tmp/home/src/a/foo"$'\t'
"$script" --apply "$row_a" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex new foo -c $tmp/home/src/a/foo --json" "first foo creates session"
assert_contains "$log" "rex -C client:local-app do session.select session_id=session:loc-new-1" "switches to new foo session"

: >"$MOCK_LOG"
row_b=$'d\t  ~/src/b/foo\t'"$tmp/home/src/b/foo"$'\t'
"$script" --apply "$row_b" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex new foo [b] -c $tmp/home/src/b/foo --json" "second foo gets a different label"
assert_contains "$log" "rex -C client:local-app do session.select session_id=session:loc-new-2" "switches to the second foo session"

: >"$MOCK_LOG"
printf '%s\n' $'session:loc-new-1\trenamed foo' $'session:loc-new-2\tfoo [b]' >"$MOCK_SESSION_STATE.loc"
"$script" --apply "$row_a" "client:local-app" "session:loc-1"
"$script" --apply "$row_b" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "do session.select session_id=session:loc-new-1" "reuses the first session after a rename"
assert_contains "$log" "do session.select session_id=session:loc-new-2" "reuses the second session"
if [[ $log == *"rex new "* ]]; then fail "mapped sessions should not be recreated"; fi

: >"$MOCK_LOG"
printf '%s\n' $'session:loc-new-2\tfoo [b]' $'session:unmapped\tfoo' >"$MOCK_SESSION_STATE.loc"
"$script" --apply "$row_a" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex new foo [a] -c $tmp/home/src/a/foo --json" "recreates closed session instead of adopting unrelated foo"
assert_contains "$log" "do session.select session_id=session:loc-new-3" "selects the replacement session"

: >"$MOCK_LOG"
"$script" --apply "$row_a" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "do session.select session_id=session:loc-new-3" "reuses the replacement session"
if [[ $log == *"rex new "* ]]; then fail "replacement session should be remembered"; fi

echo "==> Test 6: remote directory discovery creates and cleans up temporary block"
: >"$MOCK_LOG"
rdirs=$(PICK_HOST=kidoni PICK_CURRENT="session:rem-1" "$script" --list zoxide)
log=$(cat "$MOCK_LOG")
assert_contains "$rdirs" $'d\t  ~/src/project-x\t/home/ray/src/project-x\tkidoni' "remote home shortened to ~"
assert_contains "$log" "session.new_block" "creates detached block on remote"
assert_contains "$log" "rex --timeout 3s -S kidoni block close block:tmp-dirs-1" "closes temporary remote block"

echo "==> Test 7: remote directory selection creates session on remote host"
: >"$MOCK_LOG"
rrow=$'d\t  ~/src/project-x\t/home/ray/src/project-x\tkidoni'
PICK_HOST=kidoni "$script" --apply "$rrow" "client:local-app" "session:rem-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex --timeout 3s -S kidoni new project-x -c /home/ray/src/project-x --json" "creates session on kidoni"
assert_contains "$log" "rex --timeout 3s -S kidoni -C rays-mac-mini do session.select session_id=session:rem-new-1" "switches app to kidoni session"
assert_eq "$(cat "$tmp/state/rex/sesh-last")" $'kidoni\tsession:rem-1' "sesh-last records remote origin"

echo "==> Test 8: --last toggles back to previous session"
: >"$MOCK_LOG"
"$script" --last "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex --timeout 3s -S kidoni -C rays-mac-mini do session.select session_id=session:rem-1" "--last selects previous remote session"
assert_eq "$(cat "$tmp/state/rex/sesh-last")" $'\tsession:loc-1' "--last updates sesh-last"

echo "==> Test 9: same absolute path on two hosts is independent"
: >"$MOCK_LOG"
"$script" --apply "${row_a}kidoni" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "rex --timeout 3s -S kidoni new foo -c $tmp/home/src/a/foo --json" "remote foo keeps the basename and creates its own session"
assert_contains "$log" "-S kidoni -C rays-mac-mini do session.select session_id=session:rem-new-2" "selects the remote foo"

: >"$MOCK_LOG"
MOCK_REMOTE_LABEL=renamed-host "$script" --apply "${row_a}renamed-host" "client:local-app" "session:loc-1"
"$script" --apply "$row_a" "client:local-app" "session:loc-1"
log=$(cat "$MOCK_LOG")
assert_contains "$log" "-S renamed-host -C rays-mac-mini do session.select session_id=session:rem-new-2" "reuses remote foo after the host label changes"
assert_contains "$log" "-C client:local-app do session.select session_id=session:loc-new-3" "remote foo does not overwrite the local mapping"
if [[ $log == *" new "* ]]; then fail "mapped local and remote sessions should both be reused"; fi

echo "==> Test 10: custom configs_dir"
cfgs=$(REX_SESH_CONFIGS_DIR="$tmp/cfgs" "$script" --list configs)
assert_contains "$cfgs" "$tmp/cfgs/nvim" "configs_dir respected"
assert_contains "$cfgs" "$tmp/cfgs/tmux" "configs_dir respected"

lua_bin=""
if command -v luajit >/dev/null 2>&1; then
  lua_bin=luajit
elif command -v lua >/dev/null 2>&1; then
  lua_bin=lua
fi
if [[ -n $lua_bin ]]; then
  echo "==> Test 11: sesh.lua setup smoke test ($lua_bin)"
  "$lua_bin" -e "
    package.path = '$repo_dir/?.lua;' .. package.path
    local actions, binds = {}, {}
    _G.rex = {
      action = function(a) actions[a.name] = a end,
      bind = function(k, a) binds[k] = a end,
      exec = function() return { ok = true, stdout = '' } end,
      call = function() return {} end,
      session = { new_layer = function() return {} end },
      layout = { block = function(t) return t end },
      ui = { pick = function() return nil end },
    }
    require('sesh').setup({ key = 'ctrl+a>s', last_key = 'ctrl+a>tab' })
    assert(actions.sesh and actions.sesh_last, 'actions registered')
    assert(binds['ctrl+a>s'] == 'sesh', 'picker key bound')
    assert(binds['ctrl+a>tab'] == 'sesh_last', 'last key bound')
  "
  pass=$((pass + 1))
fi

echo "All $pass checks passed."
