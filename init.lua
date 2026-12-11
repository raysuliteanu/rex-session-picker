local prefix = "ctrl+space"

-- <prefix>s: sesh-style picker over sessions and directories (see sesh.lua)
require("sesh").setup({
    key = prefix .. ">s",
})
