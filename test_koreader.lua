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
    {6, function() assert(reader() and reader().document.file == first, "first book is not open")
        -- KOReader's own notice about colour screens would cover every screenshot.
        for i = #UI._window_stack, 1, -1 do local w = UI._window_stack[i].widget; if w.text and w.icon then UI:close(w) end end
        shot("1-book") end},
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
        tap(890, 40); tap(117, 763); shot("3a-search"); assert(shelf().state.count > 0, "search")  -- "a"
        tap(890, 40); tap(880, 120); shot("3b-shelves"); tap(300, 250); shot("3d-shelf"); tap(750, 200); shot("3e-progress")
        assert(shelf().state.view == 10); tap(890, 40); tap(100, 115)
        tap(620, 950); tap(500, 855); shot("3c-goal"); assert(shelf().state.view == 7); tap(890, 40); tap(370, 950)
    end},
    {1, function()
        tap(620, 950); shot("4-learn")
        local s, learn, names = shelf(), package.loaded.inkleaf_learn, {}
        for _, c in ipairs(learn.cards) do names[c.word] = c end
        assert(names.abundant and names.reluctant and names.drill and not names.The and not names.the, "saved words")
        assert(s.state.saved == 3 and s.state.due == 1, "only the imported word is due")
        assert(names.drill.sentence == "He bought two \1drills\2 yesterday.", names.drill.sentence)
        if os.getenv("HAS_DICT") then assert(names.reluctant.vi:find("miễn cưỡng") and names.drill.en ~= "", "meanings") end
        tap(500, 260); shot("4a-front"); tap(500, 900); shot("4b-back"); tap(800, 900); shot("4c-done")
        assert(s.state.view == 3 and names.drill.streak == 1)
        tap(500, 900); tap(620, 950); tap(500, 515); shot("4f-stats"); tap(890, 40); tap(500, 430); shot("4d-words"); tap(500, 220); shot("4e-word"); tap(890, 40); tap(890, 40)
        -- Typing, with the keys on the screen.
        learn.setPractice(2); names.reluctant.due = 1
        tap(370, 950); tap(620, 950); tap(500, 260); tap(200, 585); tap(260, 678); shot("4g-type"); assert(s.state.view == 11)
        tap(500, 930); shot("4h-wrong"); assert(s.state.result == 2); tap(500, 900)
        learn.setPractice(0); tap(890, 40)
    end},
    {1, function() tap(870, 950); shot("5-settings")
        local rows = {264, 348, 348, 348, 432, 654, 738}
        for _, y in ipairs(rows) do tap(700, y) end; shot("5a-changed"); tap(700, 654)
        for _, y in ipairs(rows) do tap(700, y) end end},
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
        reader():handleEvent(Event:new("SetFontSize", 22))
        -- The switch under the page hides the hints without a new layout.
        local footer, Geom = reader().view.footer, require("ui/geometry")
        footer:TapFooter{pos = Geom:new{x = 1000, y = 1420, w = 0, h = 0}}; shot("1d-switch"); assert(not h:visible() and config.line_spacing == 145)
        footer:TapFooter{pos = Geom:new{x = 1000, y = 1420, w = 0, h = 0}}; assert(h:visible() and config.line_spacing == 145)
    end},
    {1, function()
        -- Hold a word, as a reader would.
        local r, Geom = reader(), require("ui/geometry")
        local lookup, learn = package.loaded.inkleaf_lookup, package.loaded.inkleaf_learn
        assert(lookup, "pop-up is missing")
        local found
        for _, at in ipairs{{300, 500}, {500, 500}, {700, 500}, {400, 620}, {600, 620}, {300, 740}, {500, 860}, {650, 1290}} do
            local pos = Geom:new{x = at[1], y = at[2], w = 0, h = 0}
            lookup.last = nil
            r.highlight:onHold(nil, {ges = "hold", pos = pos, time = 0}); r.highlight:onHoldRelease(nil, {ges = "hold_release", pos = pos, time = 0})
            local pop = lookup.last
            if os.getenv("HAS_DICT") and pop then
                print("LOOKUP", pop.word, pop.entry.form, pop.entry.vi, pop.sentence)
                found = (found or 0) + 1
                shot("7-lookup"..found)
                local word, common = pop.word, learn.isCommon(pop.word)
                local name = word:find("^%u") and not learn.known(word)
                assert(pop.saved == not (common or name) and learn.has(word) == pop.saved, "auto-save")
                if found == 1 then
                    pop:show("en"); shot("7a-english"); pop:show("origin"); shot("7b-origin"); pop:show("origin")
                    pop:save(); assert(learn.has(word) == common); pop:save(); assert(learn.has(word) == not common)
                    pop:translate(); shot("7c-ask"); assert(not G_reader_settings:isTrue("inkleaf_translate") and not pop.translation)
                    pop:backToWord()
                    pop.translation = "Mai không muốn rời căn bếp ấm áp, dù chuyến tàu cuối cùng đã đợi sẵn."; pop:translate(); shot("7d-sentence"); pop:backToWord()
                end
                pop:onPopTap(nil, {pos = Geom:new{x = 2, y = 2}}); assert(pop.closed and not r.highlight.selected_text, "closed")
            else
                for i = #UI._window_stack, 1, -1 do local w = UI._window_stack[i].widget; if w ~= r.dialog and w.name ~= "ReaderUI" then UI:close(w) end end
            end
        end
        assert(found or not os.getenv("HAS_DICT"), "no pop-up")
        if os.getenv("HAS_DICT") then
            local e = learn.describe({"swallow", "throat", "tried", "must", "found", "moustache", "reluctantly"},
                {"Paul tried to \1swallow\2 in", "a dry \1throat\2.", "Paul \1tried\2 to", "son \1must\2 know", "He \1found\2 it", "", ""})
            for w, v in pairs(e) do print("ENTRY", w, v.form, v.kind, v.vi, v.en, v.origin) end
            assert(e.swallow.vi:find("^nuốt") and e.throat.en:find("neck") and e.tried.form == "try" and e.must.vi:find("^phải") or error("meanings"))
            assert(#e.moustache.origin > 40 and e.found.form == "find")
            assert(e.tried.vi:find("^cố gắng") and e.throat.level == "B2" and e.tried.list[2])
        end
    end},
    {1, function()
        if os.getenv("HAS_DICT") then
            local lookup = package.loaded.inkleaf_lookup
            lookup.last = nil
            reader().dictionary:onLookupWord("reluctantly", true); assert(lookup.last, "typed word")
            if os.getenv("ONLINE") then
                G_reader_settings:saveSetting("inkleaf_translate", true)
                lookup.last.sentence = "The book is on the table."
                lookup.last:translate()
            end
        end
    end},
    {os.getenv("ONLINE") and 8 or 1, function()
        if os.getenv("HAS_DICT") then
            local pop = package.loaded.inkleaf_lookup.last
            if os.getenv("ONLINE") then shot("7f-online"); print("TRANSLATION", pop.translation, pop.message); assert(pop.translation, "no translation") end
            pop:full(); UI:forceRePaint()
        end
    end},
    {3, function()
        if os.getenv("HAS_DICT") then
            local full = UI:getTopmostVisibleWidget(); shot("7e-full"); assert(full.results, "full dictionary window"); full:onClose()
        end
        package.loaded.inkleaf_learn.refresh()
        local Saver = require("ui/screensaver")
        Saver:setup(); Saver:show(); shot("8-sleep"); assert(Saver.screensaver_widget); Saver:close_widget(); assert(not Saver.screensaver_widget)
    end},
    {1, function() reader().view.footer:TapFooter{pos = require("ui/geometry"):new{x = 50, y = 1420, w = 0, h = 0}} end},
    {3, function() assert(shelf() and not reader(), "Home under the page"); shot("9-home"); assert(io.open(out.."reading.tsv")); print("TEST PASSED"); tap(890, 40) end},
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
