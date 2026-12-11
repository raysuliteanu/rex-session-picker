# Rex Session Picker

A sesh-style session and directory picker for [Rex](https://www.superlogical.com/rex). Press `<prefix>s` to fuzzy-find an open session or open a directory as a new session. For example, with `Ctrl+Space` as your prefix, press it and then `s`. Both the prefix and the `s` key are configurable. No `sesh` or tmux required.

## Features

- Search running sessions across configured Rex hosts. Remote sessions are labeled by host, and unreachable hosts appear as offline.
- Browse frequently used directories from `zoxide`. Selecting a directory reuses its session on that host, or creates one with its shell in that directory. Two folders named `foo` on the same host get separate sessions, labeled for example `foo` and `foo [scratch]`.
- Return to the previous session: the picker hides the current session and puts the last session you left **through this picker** first. An optional shortcut jumps back directly.
- Use a floating `fzf` picker in local sessions and Rex’s native palette in remote sessions. When opened from a remote session, the palette lists directories from that session’s host and opens them there.

## Install

On the machine running Rex for Mac, make sure `rex`, `fzf`, and `shasum` (included with macOS) are available. `zoxide` and `fd` are optional; the picker can fall back to `find`.

Clone the repository and install the Lua module:

```sh
git clone https://github.com/raysuliteanu/rex-session-picker /tmp/rex-session-picker
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/rex"
mkdir -p "$config_dir"
install -m 644 /tmp/rex-session-picker/sesh.lua "$config_dir/sesh.lua"
```

Tested on macOS 27.2.1 with Rex 1.0.1 (API revision 31) and Rex.app 1.0.0.

Add this to your existing `init.lua` in the same directory (or adapt the example `init.lua` in this repo):

```lua
require("sesh").setup()
```

Run `rex config check` and `rex config reload`, then press `<prefix>s`. Here and below, `<prefix>s` means your configured picker binding. Rex’s built-in **Cmd+K** picker still works, but switches made with it bypass this script and do not update its last-session history. The same applies to sidebar switches, so the saved last session may be out of date.

### Remote Control

Enable **Remote Control** in Rex’s settings so the picker can switch the session shown in the app, including when switching between local sessions. To opt out of remote control, turn off the same setting. That prevents picker-driven switching; it does not hide remote sessions from the picker.

### Remote hosts

The picker lists sessions from configured remote Rex hosts by default; there’s no opt-in step. For a local-only list, remove the remote hosts from your Rex configuration. The picker does not have a separate local-only setting.

In the default `auto` mode, install the picker only on the Mac. You don’t need to copy `init.lua` or `sesh.lua` to each remote host. The Mac opens the native palette and uses the Rex connection to discover directories and open sessions on the remote host. The remote needs a working Rex server and a shell with `zoxide` or `find`. Make sure both the app and the CLI can reach it; `rex -S <host> ls` is a quick CLI check.

## Picker keys

| Key | Floating `fzf` picker |
| --- | --- |
| Enter | Switch to the selected session or open the selected directory |
| Esc | Cancel |
| Ctrl+a | Sessions and recent directories |
| Ctrl+g | Directories immediately under the config directory |
| Ctrl+f | Find directories under your home directory, up to two levels deep by default |
| Tab / Shift+Tab | Move through results |

The native palette supports filtering and selection, but not the `fzf` view shortcuts.

## Directory sessions

The picker remembers a directory session by Rex host ID, absolute path, and session ID. It reuses the session after a session or host rename and creates a replacement if the session has closed. The same path on two hosts is independent, so both sessions can use the same label. Mappings are stored under `${XDG_STATE_HOME:-$HOME/.local/state}/rex/sesh-directories` on the machine running the picker (the Mac in `auto` mode).

Existing sessions without a mapping are still selectable by name, but directory picks do not adopt them by label alone. Different paths to the same directory (such as symlink aliases) are treated as separate picks.

## Configuration

All options are optional. For example:

```lua
require("sesh").setup({
    key = "ctrl+space>s",
    last_key = "ctrl+space>tab",
    picker = "auto",
    remote_timeout = "3s",
    configs_dir = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config"),
    find_dir = os.getenv("HOME"),
    find_depth = 2,
})
```

- `key`: the full picker sequence, written as `prefix>key` in Rex. `ctrl+space>s` is the default and an example; change either part to suit your preferences. Set it to `false` to register the action without a binding.
- `last_key`: optional binding for `sesh_last`; unbound by default.
- `picker`: `auto` (default), `native`, or `fzf`. Forcing `fzf` in a remote session means the floating pane runs on that host and needs `rex`, `fzf`, and the Lua script there; use `auto` for a Mac-only install.
- `configs_dir`, `find_dir`, `find_depth`: configure the two directory views in `fzf`.
- `remote_timeout`: Rex CLI timeout for remote requests (default `3s`; use a duration with units).
- `bounds`: floating pane bounds as `{ x, y, width, height }`, in fractions of the window (default `{ 0.15, 0.1, 0.7, 0.8 }`).
- `script`: override the path to `sesh.lua` used by the floating fzf pane. If upgrading from the Bash helper, remove any old `script` override or update it to the Lua module path.
- `local_label`: override the label used for the Mac’s sessions when viewed from the remote palette.

## Limitations

- **Remote directory discovery uses a temporary block:** when opened from a remote session in `auto` mode, the picker spawns a short-lived detached terminal block (`session.new_block`) on the remote host to query `zoxide` (or `find`), captures its output, and closes it.
- **Native palette views:** when `rex.ui.pick` is used (remote sessions in `auto` mode, or `picker = "native"`), `fzf`’s `Ctrl+A` / `Ctrl+G` / `Ctrl+F` view shortcuts are not available.
- **External switches:** switching sessions via `Cmd+K` or the sidebar bypasses the picker, so `sesh-last` is not updated.

## Development

Run the test suite with LuaJIT or Lua 5.1 (uses a mocked Rex API and commands, so your live Rex sessions are untouched):

```sh
bash test/run.sh
```

## License

[MIT](LICENSE)
