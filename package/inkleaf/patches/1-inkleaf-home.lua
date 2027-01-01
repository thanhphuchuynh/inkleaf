-- Show the native home screen before KOReader loads its interface.
-- On any failure, continue normally and let 2-inkleaf.lua draw the shelf.
local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
if not arg or arg[1] ~= "/mnt/us/documents" then return end
local function now()
    local s, us = require("ffi/util").gettime()
    return tonumber(s) * 1000 + tonumber(us) / 1000
end
local result = home.."/home.action"
os.remove(result)
io.stdout:flush()
local status = os.execute("'"..home.."/home' '"..home.."' fonts/noto")
if status ~= 0 and status ~= true then
    print("InkLeaf native home unavailable, status", status)
    return
end
local f = io.open(result, "rb")
if not f then return end
local action, path = f:read("*l"), f:read("*l")
f:close()
os.remove(result)
if action == "exit" then
    os.exit(0, true)
elseif action == "open" and path and path ~= "" then
    arg[1] = path
    package.loaded.inkleaf_timer = {start=now(), now=now}
elseif action == "settings" or action == "files" then
    package.loaded.inkleaf_start = action
end
