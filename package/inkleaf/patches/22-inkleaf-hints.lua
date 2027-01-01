-- Vietnamese hints above difficult words; see hints.lua.
local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
local ok, err = pcall(function() (package.loaded.inkleaf_hints or dofile(home.."/hints.lua")).install() end)
if not ok then print("InkLeaf hints unavailable:", err) end
