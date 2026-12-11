local root = assert(os.getenv("TEST_ROOT"))
local project = assert(os.getenv("TEST_PROJECT"))
local encodings, next_encoding, calls = {}, 0, {}
local local_sessions = { { session_id = "local-1", label = "misc" }, { session_id = "local-2", label = "nvim" } }
local remote_sessions = { { session_id = "remote-1", label = "remote" } }
local remote_label = "kidoni"
local next_session, next_hash, next_tmp = 0, 0, 0
local hashes = {}
local selected, actions, bindings, picker, layer, fzf_pick = {}, {}, {}, nil, nil, nil
local function json_encode(value)
    next_encoding = next_encoding + 1
    local key = "json_" .. next_encoding
    encodings[key] = value
    return key
end
local function json_decode(value)
    return assert(encodings[value], "unexpected JSON: " .. tostring(value))
end
local function ok(out) return { ok = true, stdout = out or "", stderr = "" } end
local function fail() return { ok = false, stdout = "", stderr = "failed" } end
local function record(name, args) calls[#calls + 1] = { name = name, args = args } end
local function has_call(name, predicate)
    for _, c in ipairs(calls) do if c.name == name and (not predicate or predicate(c.args)) then return true end end
    return false
end
local function reset() calls = {} end
local function make_session(list, label, cwd)
    next_session = next_session + 1
    local id = "created-" .. next_session
    list[#list + 1] = { session_id = id, label = label }
    record("create", { id = id, label = label, cwd = cwd })
    return { session_id = id }
end
local function file(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local s = f:read("*a"); f:close(); return s
end
local function rex_exec(argv, opts)
    record("exec", argv)
    local cmd = argv[1]
    if cmd == "hostname" then return ok("mac\n") end
    if cmd == "mkdir" then
        assert(os.execute("mkdir -p '" .. argv[3] .. "'") == 0)
        return ok()
    end
    if cmd == "shasum" then
        local key = opts.stdin
        if not hashes[key] then next_hash = next_hash + 1; hashes[key] = string.format("%064x", next_hash) end
        return ok(hashes[key] .. "  -\n")
    end
    if cmd == "mktemp" then
        next_tmp = next_tmp + 1
        local name = argv[2]:gsub("XXXXXXXX", tostring(next_tmp))
        local f = assert(io.open(name, "w")); f:close()
        return ok(name .. "\n")
    end
    if cmd == "zoxide" then return ok(root .. "/a/foo\n" .. root .. "/b/foo\n") end
    if cmd == "fd" or cmd == "fdfind" or cmd == "find" then return ok(root .. "/configs/nvim\n") end
    if cmd == "fzf" then
        record("fzf", { argv = argv, stdin = opts.stdin })
        if not fzf_pick then return fail() end
        for line in opts.stdin:gmatch("[^\n]+") do if line:find(fzf_pick, 1, true) then return ok(line .. "\n") end end
        return fail()
    end
    assert(cmd == "rex", "unexpected command " .. tostring(cmd))
    local host, offset = "", 2
    if argv[2] == "--timeout" then host, offset = argv[5], 6 end
    local op = argv[offset]
    if op == "ls" then return ok(json_encode({ sessions = host == "" and local_sessions or remote_sessions })) end
    if op == "hosts" then return ok(json_encode({ hosts = { { host = { label = remote_label, host_id = "remote-host" } }, { host = { label = "deadbox", host_id = "dead-host" } } } })) end
    if op == "whoami" then return ok(json_encode({ host_id = host == "" and "local-host" or "remote-host" })) end
    if op == "client" then return ok(json_encode({ clients = { { client_id = host == "" and "client-local" or "client-remote", info = { label = "mac", kind = "app" } } } })) end
    if op == "new" then return ok(json_encode(make_session(host == "" and local_sessions or remote_sessions, argv[offset + 1], argv[offset + 3]))) end
    if op == "-C" then
        record("select", { host = host, client = argv[offset + 1], id = argv[offset + 4]:match("^session_id=(.*)$") })
        return ok()
    end
    if op == "api" then record("remote-block", argv); return ok(json_encode({ block_id = "block-1" })) end
    if op == "wait" then return ok() end
    if op == "capture" then return ok("H:/home/ray\nD:/home/ray/project\n") end
    if op == "block" then record("close-block", argv); return ok() end
    error("unexpected rex command " .. tostring(op))
end
local exec = setmetatable({ start = function(argv)
    record("start", argv)
    local host = argv[5]
    return { wait = function()
        if host == "deadbox" then return fail() end
        return ok(json_encode({ sessions = remote_sessions }))
    end }
end }, { __call = function(_, ...) return rex_exec(...) end })
_G.rex = {
    json = { encode = json_encode, decode = json_decode }, exec = exec,
    call = function(method, args)
        record("call", { method = method, args = args })
        if method == "session.list" then return { sessions = local_sessions } end
        if method == "hosts.list" then return { hosts = { { label = remote_label, host_id = "remote-host" }, { label = "deadbox", host_id = "dead-host" } } } end
        if method == "server.status" then return { host_id = "local-host" } end
        if method == "client.inspect" then return { client = { info = { label = "mac" } } } end
        if method == "client.perform" then record("select", { host = "", client = args.client_id, id = args.args.session_id }); return {} end
        if method == "session.create" then return make_session(local_sessions, args.label, args.initial_windows[1].layout.block.options.cwd) end
        error("unexpected API call " .. method)
    end,
    action = function(a) actions[a.name] = a end,
    bind = function(k, a) bindings[k] = a end,
    session = { new_layer = function(x) layer = x; return {} end },
    layout = { block = function(x) return x end },
    ui = { pick = function(x)
        picker = x
        if not selected.title then return nil end
        for _, item in ipairs(x.items) do
            if item.title == selected.title and (not selected.detail or item.detail == selected.detail) then return item.id end
        end
        error("missing picker item " .. selected.title .. " / " .. tostring(selected.detail))
    end },
}
-- Rex may load a module with only its filename as the debug source.
local source = assert(file(project .. "/sesh.lua"))
local relative_module = assert(loadstring(source, "@sesh.lua"))()
relative_module.setup()
actions.sesh.run({ client_id = "client-local", session_id = "local-1" })
local expected = (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/rex/sesh.lua"
assert(layer.layout.options.command[3] == expected, "relative module source resolves to Rex config directory")

local module = dofile(project .. "/sesh.lua")
module.setup({ last_key = "ctrl+space>tab" })
assert(actions.sesh and actions.sesh_last and bindings["ctrl+space>s"] == "sesh")
assert(bindings["ctrl+space>tab"] == "sesh_last")
local local_ctx = { client_id = "client-local", session_id = "local-1" }
local remote_ctx = { client_id = "client-local", session_id = "remote-1", server = "kidoni" }

actions.sesh.run(local_ctx)
assert(layer.layout.options.command[1] == "rex" and layer.layout.options.command[4] == "mode=fzf", "auto local uses fzf")
assert(layer.layout.options.env.PICK_CURRENT == "local-1")

selected = { title = "misc", detail = "mac" }
actions.sesh.run(remote_ctx)
assert(has_call("select", function(a) return a.host == "" and a.id == "local-1" end), "remote native switches to local")
assert(file(root .. "/state/rex/sesh-last") == "kidoni\tremote-1\n", "records remote origin")
assert(has_call("remote-block") and has_call("close-block"), "remote discovery cleans up block")

reset(); selected = { title = "(deadbox - offline)", detail = "offline" }
actions.sesh.run(remote_ctx)
assert(not has_call("select"), "offline host does not select")

module.setup({ picker = "native" })
selected = { title = "nvim", detail = "local" }; reset()
actions.sesh.run(local_ctx)
assert(has_call("select", function(a) return a.id == "local-2" end), "local direct selection")
assert(file(root .. "/state/rex/sesh-last") == "\tlocal-1\n", "records local origin")

selected = { title = root .. "/a/foo", detail = "local" }; reset()
actions.sesh.run(local_ctx)
assert(has_call("create", function(a) return a.label == "foo" and a.cwd == root .. "/a/foo" end), "create first directory")
local id1 = local_sessions[#local_sessions].session_id
selected.title = root .. "/b/foo"; reset()
actions.sesh.run(local_ctx)
assert(has_call("create", function(a) return a.label == "foo [b]" end), "deduplicate labels")
selected.title = root .. "/a/foo"; reset()
actions.sesh.run(local_ctx)
assert(not has_call("create") and has_call("select", function(a) return a.id == id1 end), "reuse mapped session")
for i, s in ipairs(local_sessions) do if s.session_id == id1 then table.remove(local_sessions, i); break end end
local_sessions[#local_sessions + 1] = { session_id = "unmapped", label = "foo" }
reset(); actions.sesh.run(local_ctx)
assert(has_call("create", function(a) return a.label == "foo [a]" end), "closed mapping creates replacement rather than adopting label")

selected = { title = "~/project", detail = "kidoni" }; reset()
actions.sesh.run(remote_ctx)
assert(has_call("create", function(a) return a.label == "project" and a.cwd == "/home/ray/project" end), "remote directory creation")
assert(has_call("select", function(a) return a.host == "kidoni" and a.client == "mac" end), "remote client label used")

reset(); actions.sesh_last.run(local_ctx)
assert(has_call("select", function(a) return a.host == "kidoni" and a.id == "remote-1" end), "last switches to remote")
assert(file(root .. "/state/rex/sesh-last") == "\tlocal-1\n", "last updates origin")

rex.args = { mode = "fzf", current = "local-1", client = "client-local" }
fzf_pick = "nvim"; reset(); dofile(project .. "/sesh.lua")
assert(has_call("fzf") and has_call("select", function(a) return a.id == "local-2" end), "script fzf selection")
assert(has_call("fzf", function(a) return table.concat(a.argv, " "):find("view='configs'", 1, true) ~= nil end), "fzf reload uses Lua script")
print("Lua picker tests passed")
