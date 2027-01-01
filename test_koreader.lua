-- Installed as patches/29-test.lua by test_koreader.sh: drives the real KOReader.
local UI = require("ui/uimanager")
local Screen = require("device").screen
local out = os.getenv("KO_HOME").."/"
local function shelf()
    for i = #UI._window_stack, 1, -1 do
        local w = UI._window_stack[i].widget
        if w.onShelfTap then return w end
    end
end
local function tap(x, y)
    local s = assert(shelf(), "shelf is not showing")
    s:onShelfTap(nil, {pos = {x = x * s.dimen.w / 1000, y = y * s.dimen.h / 1000}})
end
local function reader() return require("apps/reader/readerui").instance end
local function shot(name) UI:forceRePaint(); Screen.bb:writePNG(out..name..".png") end
local first = io.open(out.."catalog"):read("*a"):match("^[^%z]+")
local steps = {
    {6, function() assert(reader() and reader().document.file == first, "first book is not open"); shot("1-book") end},
    {1, function() reader():handleEvent(require("ui/event"):new("GotoViewRel", 1)) end},
    {2, function() local r = reader(); r:onClose(); r:showFileManager() end},
    {4, function() assert(not reader()); shot("2-home") end},
    {1, function() tap(370, 950); shot("3-library") end},
    {1, function() tap(620, 950); shot("4-stats") end},
    {1, function() tap(870, 950); for i = 0, 4 do tap(700, 170 + 114 * i) end; shot("5-settings"); for i = 0, 4 do tap(700, 170 + 114 * i) end end},
    {1, function() tap(120, 950) end},
    {1, function() tap(150, 650) end},
    {7, function() assert(reader() and reader().document.file ~= first, "second book is not open"); shot("6-second") end},
    {1, function() local r = reader(); r:onClose(); r:showFileManager() end},
    {3, function() print("TEST PASSED"); tap(890, 40) end},
}
if os.getenv("MODE") == "dies" then
    steps = {{3, function() assert(shelf() and not reader()); print("SHELF SHOWN"); tap(890, 40) end}}
end
local function run(i)
    if not steps[i] then return end
    UI:scheduleIn(steps[i][1], function()
        local ok, err = pcall(steps[i][2])
        print("TEST step", i, ok and "ok" or err)
        if ok then run(i + 1) else shot("failed"); UI:quit(9) end
    end)
end
run(1)
