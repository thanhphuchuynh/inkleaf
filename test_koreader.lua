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
    {1, function()
        reader():handleEvent(require("ui/event"):new("GotoViewRel", 1))
        for _, w in ipairs{"abundant", "The", "abundant", "reluctant"} do
            reader():handleEvent(require("ui/event"):new("WordLookedUp", w, "Test Book"))
        end
        for _, w in ipairs(UI._window_stack) do
            assert(not (w.widget.word and w.widget.prev_context) and not w.widget.highlighted_word, "lookup of a saved word opened a dialog")
        end
    end},
    {2, function() local r = reader(); r:onClose(); r:showFileManager() end},
    {4, function() assert(not reader()); shot("2-home") end},
    {1, function() 
        tap(370, 950); shot("3-library")
        tap(850, 120); tap(117, 763); shot("3a-search"); assert(shelf().state.count > 0, "search")  -- "a"
        tap(890, 40); tap(200, 120); shot("3b-shelves"); tap(890, 40)
        tap(620, 950); tap(500, 650); shot("3c-goal"); assert(shelf().state.view == 7); tap(890, 40); tap(370, 950)
    end},
    {1, function()
        tap(620, 950); shot("4-learn")
        local s, learn, names = shelf(), package.loaded.inkleaf_learn, {}
        for _, c in ipairs(learn.cards) do names[c.word] = c end
        assert(names.abundant and names.reluctant and names.drill and not names.The and not names.the, "saved words")
        assert(s.state.saved == 3 and s.state.due == 1, "only the imported word is due")
        assert(names.drill.sentence == "He bought two \1drills\2 yesterday.", names.drill.sentence)
        if os.getenv("HAS_DICT") then assert(names.reluctant.vi:find("miễn cưỡng") and names.drill.en ~= "", "meanings") end
        tap(500, 320); shot("4a-front"); tap(500, 900); shot("4b-back"); tap(800, 900); shot("4c-done")
        assert(s.state.view == 3 and names.drill.streak == 1)
        tap(500, 900); tap(620, 950); tap(500, 450); shot("4d-words"); tap(500, 220); shot("4e-word"); tap(890, 40); tap(890, 40)
    end},
    {1, function() tap(870, 950); for i = 0, 5 do tap(700, 139 + 88 * i) end; shot("5-settings"); for i = 0, 5 do tap(700, 139 + 88 * i) end end},
    {1, function() tap(120, 950) end},
    {1, function() tap(150, 650) end},
    {7, function() assert(reader() and reader().document.file ~= first, "second book is not open"); shot("6-second") end},
    {1, function()
        -- Hints on and off: line spacing follows, and the book's own value is what gets saved.
        local h = reader().inkleaf_hints
        assert(h, "hints are missing")
        local config, Event, drawn = reader().document.configurable, require("ui/event"), 0
        assert(config.line_spacing == 145 and h.own == 100 and not h.broken)
        h:setLevel(1)
        for page = 4, 20 do reader():handleEvent(Event:new("GotoPage", page)); UI:forceRePaint(); drawn = drawn + #h.drawn end
        assert(drawn > 20 and not h.broken, "hints drawn: "..drawn); shot("1a-hints")
        reader():saveSettings(); assert(reader().doc_settings:readSetting("copt_line_spacing") == 100)
        h:setLevel(0); UI:forceRePaint(); assert(config.line_spacing == 100 and not h.drawn); shot("1b-off")
        h:setLevel(2); assert(config.line_spacing == 145)
        reader():handleEvent(Event:new("SetFontSize", 30)); UI:forceRePaint(); assert(not h.broken); shot("1c-large")
        reader():handleEvent(Event:new("SetViewMode", "scroll")); UI:forceRePaint(); reader():handleEvent(Event:new("SetViewMode", "page"))
        reader().menu:setUpdateItemTable(); assert(not h.broken)
    end},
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
