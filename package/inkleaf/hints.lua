-- Short Vietnamese hints above difficult English words, drawn over the page.
-- The book file is never changed. Levels and most meanings come from levels.tsv;
-- the installed English-Vietnamese dictionary adds the rest, once, in the background.
local M = {}
local home = os.getenv("KO_HOME")
local cacheFile = home.."/cache/hints10.tsv"
M.cacheFile = cacheFile
M.names = {[0] = "Off", "B1 and up", "B2 and up", "C1 and up"}
M.SPACING = 145  -- percent; leaves room above each line

-- Irregular forms whose own spelling is another word, or that no rule can undo.
local irregular = {}
for form, base in ([[found=find saw=see felt=feel bore=bear borne=bear lay=lie laid=lay rose=rise risen=rise stole=steal stolen=steal
    fell=fall spoke=speak led=lead lit=light left=leave thought=think bent=bend bound=bind bred=breed clung=cling crept=creep dealt=deal
    dove=dive dug=dig fled=flee flung=fling forbade=forbid forbidden=forbid forgave=forgive forgiven=forgive froze=freeze frozen=freeze
    ground=grind hid=hide hidden=hide knelt=kneel leapt=leap mistook=mistake mistaken=mistake overcame=overcome sank=sink sunk=sink
    shook=shake shaken=shake shone=shine shrank=shrink shrunk=shrink slid=slide slung=sling sought=seek spun=spin sprang=spring
    sprung=spring stuck=stick stung=sting strode=stride struck=strike stricken=strike strove=strive striven=strive swore=swear
    sworn=swear swept=sweep swung=swing tore=tear torn=tear undertook=undertake undertaken=undertake underwent=undergo
    undergone=undergo upheld=uphold withdrew=withdraw withdrawn=withdraw withheld=withhold withstood=withstand woke=wake woken=wake
    wove=weave woven=weave wept=weep wrung=wring arose=arise arisen=arise foresaw=foresee outgrew=outgrow overthrew=overthrow
    sped=speed spat=spit spilt=spill burnt=burn learnt=learn dwelt=dwell ground=ground wound=wound bit=bit
    sat=sit went=go gone=go took=take taken=take gave=give given=given came=come made=make said=say told=tell got=get gotten=get ran=run began=begin begun=begin
    broke=break broken=break brought=bring built=build bought=buy caught=catch chose=choose chosen=choose drew=draw drawn=draw drank=drink drunk=drink
    drove=drive driven=drive ate=eat eaten=eat fought=fight flew=fly flown=fly forgot=forget forgotten=forget grew=grow grown=grow heard=hear held=hold
    kept=keep knew=know lent=lend lost=lose meant=mean met=meet paid=pay rode=ride ridden=ride rang=ring sang=sing sung=sing sent=send shot=shoot
    slept=sleep sold=sell spent=spend stood=stand swam=swim swum=swim taught=teach threw=throw thrown=throw understood=understand wore=wear worn=wear
    won=win wrote=write blew=blow blown=blow bitten=bite beaten=beat became=become fed=feed hung=hang lain=lie shown=show]]):gmatch("(%a+)=(%a+)") do
    irregular[form] = base
end
local plurals = {children = "child", men = "man", women = "woman", feet = "foot", teeth = "tooth", geese = "goose", mice = "mouse"}
-- { ending, replacement, is a verb form, only after an adjective }
local rules = {{"ies$", "y"}, {"ied$", "y", true}, {"ves$", "f"}, {"ves$", "fe"}, {"s$", ""}, {"es$", ""}, {"ed$", "", true}, {"ed$", "e", true},
    {"ing$", "", true}, {"ing$", "e", true}, {"ily$", "y"}, {"ly$", ""}, {"ably$", "able"}, {"ibly$", "ible"}, {"er$", "", false, true}, {"er$", "e", false, true},
    {"est$", "", false, true}, {"est$", "e", false, true}}
-- Dictionary form of a word, looked up in `known`; second result: a verb form.
function M.base(w, known)
    if irregular[w] then return irregular[w], irregular[w] ~= w end
    if plurals[w] then return plurals[w], false end
    if known[w] then return w end
    for _, rule in ipairs(rules) do
        local v, n = w:gsub(rule[1], rule[2])
        if n > 0 and #v > 2 then
            if rule[2] == "" and not known[v] and v:find("(%a)%1$") then v = v:sub(1, -2) end
            if known[v] and (not rule[4] or known[v].kind == "a") then return v, rule[3] end
        end
    end
end

local function chars(s) return select(2, s:gsub("[^\128-\191]", "")) end
M.chars = chars
-- The first meaning that is short enough to sit above a word.
function M.short(meaning)
    local first
    for part in (meaning or ""):gmatch("[^,;/]+") do
        part = part:gsub("%b()", ""):gsub("[%(%)]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub("[ %.]+$", "")
            :gsub("^sự ", ""):gsub("^tính chất ", ""):gsub("^tính ", ""):gsub("^một cách ", "")
        if part ~= "" and not part:find("^xem ") and not part:find("^như ") and not part:find("[=+~&]") and not part:find("^%-") then
            if chars(part) <= 16 then return part end
            first = first or part
        end
    end
    if not first then return "" end
    local out = ""
    for w in first:gmatch("%S+") do
        if chars(out) + 1 + chars(w) > 20 then break end
        out = out == "" and w or out.." "..w
    end
    return out
end
-- First short meaning of each part of speech in an "@word / * kind / - meaning" entry.
function M.parse(text)
    local found, kind, heads = {}, nil, 0
    for line in (text or ""):gmatch("[^\n]+") do
        local mark = line:sub(1, 1)
        if mark == "@" then
            heads = heads + 1
            if heads > 1 then break end
        elseif mark == "*" then
            kind = line:find("phó từ", 1, true) and "r" or line:find("động từ", 1, true) and "v" or line:find("danh từ", 1, true) and "n"
                or line:find("tính từ", 1, true) and "a" or "-"
        elseif mark == "-" then
            -- Meanings marked with a subject, as in "(y học)", are used only when nothing else is left.
            local k, special = kind or "-", line:find("^%-%s*%(")
            if not found[k] or found[k].special and not special then
                local s = M.short(line:sub(2))
                if s ~= "" then found[k] = {text = s, special = special} end
            end
            if not found.first and found[k] then found.first = found[k] end
        end
    end
    local out = {}
    for k, v in pairs(found) do out[k] = v.text end
    return out
end

-- word -> {level, kind, main, n, v, a}. Without a meaning there is no hint.
local known
function M.load(again)
    if known and not again then return known end
    known = {}
    for line in io.lines(home.."/levels.tsv") do
        local w, level, kind, rest = line:match("^(%a+)\t(%d)\t(.)(.*)$")
        if w then
            local e = {level = tonumber(level), kind = kind}
            if rest ~= "" then
                local main, n, v, a = (rest.."\t\t\t"):match("^\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)")
                e.main, e.n, e.v, e.a = main, n ~= "" and n or nil, v ~= "" and v or nil, a ~= "" and a or nil
            end
            known[w] = e
        end
    end
    local f = io.open(cacheFile, "rb")
    if f then
        for line in f:lines() do
            local w, main, n, v = line:match("^(%a+)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
            local e = known[w]
            if e and not e.main then e.main, e.n, e.v = main, n ~= "" and n or nil, v ~= "" and v or nil end
        end
        f:close()
    end
    return known
end
-- Look up the words that have no meaning yet. Slow on a Kindle, so this runs in its own process.
function M.build()
    local list = {}
    os.remove(cacheFile)
    os.remove(home.."/cache/hints.tsv")  -- before version 0.10
    for w, e in pairs(M.load(true)) do if e.level > 0 and not e.main then list[#list + 1] = {w, e} end end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    local json = require("json")
    local out, words = {}, 0
    -- InkLeaf's dictionary first; only the rest needs the slow way.
    local ours = {}
    local file = io.open(home.."/words.tsv", "rb")
    if file then
        for line in file:lines() do
            local w, kind, vi = line:match("^(%a+)\t(%a)\t%d?\t[^\t]*\t([^\t]+)\t")
            if w then
                local m = ours[w] or {}
                ours[w], m[kind] = m, M.short(vi)
                m.first = m.first or m[kind]
            end
        end
        file:close()
    end
    for i = #list, 1, -1 do
        local w, m = list[i][1], ours[list[i][1]]
        local main = m and (m[list[i][2].kind] or m.first) or ""
        if main ~= "" then
            words = words + 1
            out[#out + 1] = table.concat({w, main, m.n or "", m.v or ""}, "\t")
            table.remove(list, i)
        end
    end
    local function save()
        local f = assert(io.open(cacheFile..".new", "wb"))
        f:write(table.concat(out, "\n"), "\n")
        f:close()
        assert(os.rename(cacheFile..".new", cacheFile))
        return words
    end
    local data = "'"..(os.getenv("STARDICT_DATA_DIR") or "data/dict"):gsub("'", "'\\''").."'"
    -- Find the Vietnamese dictionary by what it says about a common word.
    local function lookup(from, to, name)
        local cmd = {"./sdcv --utf8-input --utf8-output -nj -e --data-dir", data}
        if name then cmd[#cmd + 1] = "-u '"..name:gsub("'", "'\\''").."'" end
        cmd[#cmd + 1] = "--"
        for i = from, to do cmd[#cmd + 1] = type(i) == "number" and list[i][1] or i end
        return io.popen(table.concat(cmd, " ").." 2>/dev/null", "r")
    end
    local pipe, name = io.popen("./sdcv --utf8-input --utf8-output -nj -e --data-dir "..data.." -- water 2>/dev/null", "r"), nil
    local ok, results = pcall(json.decode, pipe:read("*a"))
    pipe:close()
    for _, r in ipairs(ok and results or {}) do
        if not name and tostring(r.definition):find("^%s*@") then name = r.dict end
    end
    if not name then return save() end
    for from = 1, #list, 400 do
        local to, i = math.min(#list, from + 399), from
        pipe = lookup(from, to, name)
        for line in pipe:lines() do
            local w, e = list[i][1], list[i][2]
            i = i + 1
            ok, results = pcall(json.decode, line)
            local m = ok and results[1] and M.parse(results[1].definition) or {}
            local main = m[e.kind] or m.first or ""
            if main ~= "" then
                words = words + 1
                out[#out + 1] = table.concat({w, main, m.n or "", m.v or ""}, "\t")
            end
            if i > to then break end
        end
        pipe:close()
    end
    return save()
end

-- Words being learned always get a hint and learned ones never do.
local function saved()
    local words = {}
    local f = io.open(home.."/cards.tsv", "rb")
    if f then
        for line in f:lines() do
            local c = {}
            for v in (line.."\t"):gmatch("([^\t]*)\t") do c[#c + 1] = v end
            if c[1] and c[9] then words[c[1]:lower()] = {learned = (tonumber(c[3]) or 0) >= 6, meaning = M.short(c[9])} end
        end
        f:close()
    end
    f = io.open(home.."/known.txt", "rb")  -- crossed out before a chapter
    if f then for w in f:lines() do words[w] = words[w] or {learned = true} end; f:close() end
    return words
end

local function set(text) local t = {}; for w in text:gmatch("%S+") do t[w] = true end; return t end
local beforeNoun = set("a an the this that these those my your his her its our their no some any each every another")
local beforeVerb = set("to i you we they he she it who can could will would shall should may might must not cannot let did do does don't didn't")
local small = set([[a an the and or but if so as at by for from in into of off on out over to up with than that this these those which who whom when where while
    is am are was were be been being do does did has have had will would can could may might must shall should not no because between through during
    before after about against under among i you he she it we they him her them me us my your his its our their there here too very then]])
-- Pick the meaning from the words on both sides.
function M.choose(e, verbForm, before, after)
    if verbForm then return e.v or e.main end
    if before and beforeVerb[before] then return e.v or e.main end
    if before and beforeNoun[before] then
        -- "the complex system": not the noun itself.
        if after and not small[after] then return e.a or e.main end
        return e.n or e.main
    end
    return e.main
end
-- The same choice as n, v, a or r, for the dictionary pop-up. Unknown words give nothing.
-- `exact`: the word itself is meant, "left" and not "leave". Second result: the words around it say so.
function M.class(word, before, after, exact)
    local list = M.load()
    local root, verbForm = M.base(word, list)
    local e = root and list[root]
    if verbForm and not exact then return "v", true end
    if before and beforeVerb[before] then return "v", true end
    if before and beforeNoun[before] then return after and not small[after] and (exact or e and (e.kind == "a" or e.a)) and "a" or "n", true end
    return e and e.kind ~= "-" and e.kind or nil
end
function M.isVerb(word) local e = M.load()[word]; return e ~= nil and e.kind == "v" end
-- words: list of {text=, start=is it at a sentence start}. Returns {index, hint} pairs.
function M.select(words, level, cards)
    local list, out, done, foreign = M.load(), {}, {}, 0
    for _, w in ipairs(words) do if w.text:find("[\195-\198\225]") then foreign = foreign + 1 end end
    if foreign > 3 and foreign * 8 > #words then return out end  -- not an English page
    for i, w in ipairs(words) do
        local text = w.text
        local low = text:lower()
        if #text > 2 and text:find("^%a+$") and (text == low or w.start and text:sub(2) == low:sub(2)) then
            local root, verbForm = M.base(low, list)
            local e = root and list[root]
            local card = cards and (cards[low] or cards[root])
            local hint
            if card and not card.learned then hint = e and e.main and M.choose(e, verbForm) or card.meaning
            elseif not card and e and e.main and e.level >= level then
                -- A following word only counts when nothing separates the two.
                local before, after = words[i - 1], words[i + 1]
                hint = M.choose(e, verbForm, before and not w.start and before.text:lower(), after and not after.start and not after.apart and after.text:lower())
            end
            root = root or low
            if hint and hint ~= "" and hint ~= "-" and not done[root] then
                done[root] = true
                out[#out + 1] = {i, hint}
            end
        end
    end
    return out
end

-- Reader part --------------------------------------------------------------
local S = G_reader_settings
function M.level() return S:readSetting("inkleaf_hints") or 2 end

local inline = set("i b em strong span a small font u sup sub cite q")
local function block(xp)
    local path = xp:gsub("/text.*$", "")
    while inline[path:match("([^/%[]+)%[?%d*%]?$") or ""] do path = path:gsub("/[^/]*$", "") end
    return path
end
-- Every word of a page, with its positions in the document.
local function wordsOf(doc, page)
    local xp, stop = doc:getPageXPointer(page), page < doc:getPageCount() and doc:getPageXPointer(page + 1)
    local words, last = {}, nil
    while xp and #words < 900 do
        local s = doc:getNextVisibleWordStart(xp)
        if not s or stop and doc:compareXPointers(s, stop) ~= 1 then break end
        local e = doc:getNextVisibleWordEnd(s)
        if not e or e == xp then break end
        local w = {text = doc:getTextFromXPointers(s, e) or "", s = s, e = e}
        if not last then w.start, w.first = true, true
        elseif s:match("^(.*)%.%d+$") ~= last:match("^(.*)%.%d+$") then
            w.start = true
            -- Italics do not end a sentence, a new paragraph does.
            w.first = block(s) ~= block(last) or (doc:getTextFromXPointers(last, s) or ""):find("[%.!%?]") ~= nil
        else
            -- Same paragraph: more than one character between two words is punctuation.
            local from, to = tonumber(last:match("%.(%d+)$")), tonumber(s:match("%.(%d+)$"))
            if from and to and to - from ~= 1 then
                local between = doc:getTextFromXPointers(last, s) or ""
                w.first = between:find("[%.!%?]") ~= nil
                w.apart, w.start = true, between:find('[%.!%?:"]') ~= nil or between:find("“", 1, true) ~= nil or between:find("‘", 1, true) ~= nil
            end
        end
        words[#words + 1] = w
        last, xp = e, e
    end
    return words
end

-- Start and end of the sentence around a word, as far as it is on this page.
function M.sentence(doc, page, from)
    local words = wordsOf(doc, page)
    local at
    for i, w in ipairs(words) do
        local order = doc:compareXPointers(w.s, from)
        if order == 1 or order == 0 then at = i end  -- the last word that starts at or before it
    end
    if not at then return end
    local first, last = at, at
    while first > 1 and not words[first].first do first = first - 1 end
    while words[last + 1] and not words[last + 1].first do last = last + 1 end
    return words[first].s, words[last].e
end

local Reader = {}
Reader.__index = Reader
function Reader:handleEvent(event)
    local handler = self[event.handler]
    if handler then return handler(self, unpack(event.args, 1, event.args.n)) end
end
function Reader:resetLayout() end
function Reader:english()
    if self.isEnglish == nil then
        local ok, props = pcall(self.ui.document.getDocumentProps, self.ui.document)
        local lang = ok and props and tostring(props.language or ""):lower() or ""
        self.isEnglish = lang == "" or lang:find("^en") ~= nil or lang:find("^und") ~= nil
    end
    return self.isEnglish
end
function Reader:active() return M.level() > 0 and self:english() end
-- The switch under the page only hides them. The line spacing stays, so it is instant.
function Reader:visible() return self:active() and S:readSetting("inkleaf_hints_hidden") ~= true end
function Reader:toggle()
    S:saveSetting("inkleaf_hints_hidden", self:visible())
    if M.level() == 0 then return self:setLevel(2) end
    self:refresh()
end
-- Make room above the lines. The book's own setting is kept and comes back with hints off.
function Reader:space()
    local doc, config = self.ui.document, self.ui.document.configurable
    if self:active() then
        local wanted = self.ui.doc_settings:readSetting("inkleaf_hint_spacing") or M.SPACING
        if not self.own and config.line_spacing < wanted then
            self.own, self.applied = config.line_spacing, wanted
            config.line_spacing = wanted
            doc:setInterlineSpacePercent(wanted)
            return true
        end
    elseif self.own then
        config.line_spacing, self.own = self.own, nil
        doc:setInterlineSpacePercent(config.line_spacing)
        return true
    end
end
function Reader:onPreRenderDocument() self:space() end
function Reader:onSaveSettings()
    -- Settings are saved once more after the book has closed.
    if not self.own or not self.ui.document then return end
    local now = self.ui.document.configurable.line_spacing
    if now ~= self.applied then self.ui.doc_settings:saveSetting("inkleaf_hint_spacing", now) end
    self.ui.doc_settings:saveSetting("copt_line_spacing", self.own)
end
function Reader:clear()
    for _, h in ipairs(self.drawn or {}) do h.widget:free() end
    self.drawn, self.key = nil, nil
end
-- The slow half, for the page on screen or ahead of time for the next one.
function Reader:find(page)
    local doc = self.ui.document
    local key = doc:getPageXPointer(page).."|"..(page < doc:getPageCount() and doc:getPageXPointer(page + 1) or "")
    if not self.found[key] then
        local util = require("ffi/util")
        local s1, u1 = util.gettime()
        local words = wordsOf(doc, page)
        self.cards = self.cards or saved()
        local hints = {}
        for _, h in ipairs(M.select(words, M.level(), self.cards)) do
            hints[#hints + 1] = {s = words[h[1]].s, e = words[h[1]].e, text = h[2]}
        end
        self.count = (self.count or 0) + 1
        if #words > 30 then self.timed = (self.timed or 0) + 1 end
        if #words > 30 and self.timed <= 4 then
            local s2, u2 = util.gettime()
            print(string.format("InkLeaf hints: %d of %d words in %.0f ms", #hints, #words, tonumber(s2 - s1) * 1000 + tonumber(u2 - u1) / 1000))
        end
        if self.count > 12 then self.found, self.count = {}, 1 end
        self.found[key] = hints
    end
    return self.found[key], key
end
function Reader:layout(page, width)
    local hints, key = self:find(page)
    local doc = self.ui.document
    key = key.."|"..doc:getFontSize().."|"..width
    if self.key == key then return end
    self:clear()
    self.key, self.drawn = key, {}
    local Text, Font, Screen = require("ui/widget/textwidget"), require("ui/font"), require("device").screen
    local BB = require("ffi/blitbuffer")
    local right = {}
    for _, h in ipairs(hints) do
        local box = (doc:getScreenBoxesFromPositions(h.s, h.e, true) or {})[1]
        if box and box.w > 0 and box.h > 0 then
            -- Size follows the text; this is in real pixels, so undo the screen scaling.
            local pixels = math.max(15, math.min(34, box.h * M.SIZE))
            local face = Font:getFace("infofont", pixels * 100 / Screen:scaleBySize(100))
            local widget = Text:new{text = h.text, face = face, fgcolor = BB.COLOR_BLACK, padding = 0}
            local size = widget:getSize()
            local x = math.floor(box.x + (box.w - size.w) / 2)
            x = math.max(4, math.min(width - size.w - 4, x))
            local free = (right[box.y] or 0) + pixels * .5
            if x < free then x = free end
            -- Never drift away from its word.
            if x > box.x + box.w * .6 then widget:free()
            else
                right[box.y] = x + size.w
                self.drawn[#self.drawn + 1] = {widget = widget, x = math.floor(x), y = math.floor(box.y + box.h * M.TOP - size.h * .5)}
            end
        end
    end
end
M.SIZE, M.TOP = .30, .08
function Reader:paintTo(bb, x, y)
    if self.broken or not self:visible() or self.ui.view.view_mode ~= "page" then return end
    local ok, err = pcall(function()
        local page = self.ui.document:getCurrentPage()
        self:layout(page, bb:getWidth())
        for _, h in ipairs(self.drawn) do h.widget:paintTo(bb, x + h.x, y + h.y) end
        -- Look at the next page while this one is being read.
        if self.page ~= page then
            self.page = page
            local UI = require("ui/uimanager")
            UI:unschedule(self.ahead)
            UI:scheduleIn(.4, self.ahead)
        end
    end)
    if not ok then
        self.broken = true  -- reading goes on without hints
        print("InkLeaf hints stopped:", err)
    end
end
function Reader:onUpdatePos() self.key = nil end
function Reader:onDocumentRerendered() self.key = nil end
function Reader:onCloseDocument()
    local UI = require("ui/uimanager")
    UI:unschedule(self.ahead)
    UI:unschedule(self.wait)
    self:clear()
    self.broken = true
end
function Reader:refresh()
    self:clear()
    self.found, self.cards, self.page = {}, nil, nil
    require("ui/uimanager"):setDirty(self.ui.dialog, "ui")
end
function Reader:setLevel(level)
    S:saveSetting("inkleaf_hints", level)
    S:saveSetting("inkleaf_hints_hidden", false)
    self:prepare()
    if self:space() then self.ui:handleEvent(require("ui/event"):new("UpdatePos")) end
    self:refresh()
end
function Reader:addToMainMenu(items)
    local choices = {}
    for _, level in ipairs{0, 1, 2, 3} do
        choices[#choices + 1] = {text = M.names[level], radio = true,
            checked_func = function() return M.level() == level end, callback = function() self:setLevel(level) end}
    end
    items.inkleaf_hints = {text = "Vietnamese hints", sorting_hint = "typeset", sub_item_table = choices}
end
-- First use: collect the remaining meanings without blocking the reader.
function Reader:prepare()
    if M.level() == 0 or M.building then return end
    local f = io.open(cacheFile, "rb")
    if f then f:close(); return end
    M.building = true
    local UI, util = require("ui/uimanager"), require("ffi/util")
    local pid = util.runInSubProcess(function() M.build() end)
    if not pid then return end
    local tries = 0
    self.wait = function()
        tries = tries + 1
        if not util.isSubProcessDone(pid) then
            if tries < 100 then UI:scheduleIn(3, self.wait) end
            return
        end
        M.load(true)
        self:refresh()
    end
    UI:scheduleIn(3, self.wait)
end
function M.attach(ui)
    local self = setmetatable({ui = ui, found = {}, wait = function() end}, Reader)
    self.ahead = function()
        if self.broken then return end
        local page = self.ui.document:getCurrentPage() + 1
        if page <= self.ui.document:getPageCount() then pcall(self.find, self, page) end
    end
    ui:registerModule("inkleaf_hints", self)
    ui.view:registerViewModule("inkleaf_hints", self)
    ui.menu:registerToMainMenu(self)
    ui:registerPostInitCallback(function() self:prepare() end)
    return self
end
function M.install()
    local RUI = require("apps/reader/readerui")
    local register = RUI.registerModule
    RUI.registerModule = function(ui, name, module, ...)
        local result = register(ui, name, module, ...)
        -- "typeset" exists only for books whose text can flow, such as EPUB.
        if name == "typeset" then
            local ok, err = pcall(M.attach, ui)
            if not ok then print("InkLeaf hints unavailable:", err) end
        end
        return result
    end
end
return M
