-- The reading side: hints above words, the line under the page, the look-up pop-up
-- and the sleep screen. Each works without the others.
local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
local function load(name)
    local ok, module = pcall(function()
        local m = package.loaded["inkleaf_"..name] or dofile(home.."/"..name..".lua")
        m.install()
        return m
    end)
    if not ok then print("InkLeaf "..name.." unavailable:", module) end
    return ok and module
end
local hints = load("hints")
if hints and package.loaded.inkleaf_learn then
    local learn = package.loaded.inkleaf_learn
    learn.root = function(word) return hints.base(word, hints.load()) end
    learn.class, learn.verb = hints.class, hints.isVerb
end
package.loaded.inkleaf_hintlib = hints or nil
load("page")
package.loaded.inkleaf_lookup = load("lookup")
load("sleep")
if hints and package.loaded.inkleaf_lookup and package.loaded.inkleaf_learn then package.loaded.inkleaf_chapter = load("chapter") or nil end
