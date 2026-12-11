# 0001. Use one Lua picker implementation

- Status: accepted
- Date: 2026-12-11
- Deciders: project owner

## Context

The native palette delegates listing and selection to a Bash helper, while the
floating fzf picker also uses that helper for interactive filtering and reloads.
This adds process launches, JSON/TSV conversions, and a second language to the
picker's implementation. Both UIs and remote-host behavior are useful.

## Decision

Implement the picker logic once in `sesh.lua`, usable both as a Rex configuration
module and as a `rex do` script. Run fzf from script mode and use that same
script to reload its views. Use Rex's Lua APIs where they preserve the correct
server and client context; keep external commands where needed for terminal UI,
directory discovery, bounded parallel remote requests, or state compatibility.
Preserve existing directory-session and last-session state.

## Considered options

### Native palette only

Simpler and needs no fzf executable, but removes the local default UI and its
view shortcuts.

### Lua core with a Bash fzf launcher

Keeps a small conventional shell entry point, but adds an installed file and a
boundary to maintain. It remains a fallback if the dual-mode script cannot
provide reliable terminal interaction.

### Dual-mode Lua module (chosen)

Shares one implementation and installs one file while retaining both UIs. It
requires Rex's CLI in the fzf pane and careful handling of script/config contexts,
terminal interaction, remote hosts, and arguments passed to reload commands.

## Consequences

The test suite must exercise both Lua contexts and fzf interaction. Direct API
calls are not assumed to be faster or equivalent until measured and verified,
particularly for offline hosts and actions focused on a remote server.
