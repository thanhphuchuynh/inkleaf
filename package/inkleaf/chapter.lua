-- Words from the open book: useful ones before a chapter, a short review after it, and
-- how much of the book you probably know. The words of a book are counted once, in the
-- background, into cache/books/. The book file is never changed.
local M = {MOST = 10, LONG = 33000, PART = 24000}  -- characters: six are about one word
local home = os.getenv("KO_HOME")
local learn, hints = package.loaded.inkleaf_learn, package.loaded.inkleaf_hintlib
local dir, knownFile = home.."/cache/books", home.."/known.txt"
local LEVELS = {[0] = "", "B1", "B2", "C1", "C2"}

local function escape(w) return (w:gsub(" ", "_")) end
-- Words crossed out as already known, one per line. Hints skip them too.
function M.known()
    local out, f = {}, io.open(knownFile, "rb")
    if f then for w in f:lines() do out[w] = true end; f:close() end
    return out
end
local function remember(words)
    local f = io.open(knownFile, "ab")
    if not f then return end
    for _, w in ipairs(words) do f:write(w, "\n") end
    f:close()
end

-- Counting -----------------------------------------------------------------
-- text: chapters separated by \f. Returns the lines of the result file:
-- levels: words of level 0-4, then words that are in no list
-- chapter: number, words, and every word above level 0 with its count
-- part: title and start of a chapter, or of a part of a long one (added by M.build)
-- word: chapter, word, level, count, a sentence with the word between \1 and \2
function M.count(text)
    local list, find = hints.load(), learn.find
    -- Phrases are looked up in memory here; the file search would be too slow.
    local phrases, starts = {}, {}
    for line in io.lines(home.."/words.tsv") do
        local w, kind, level = line:match("^(%a+ [^\t]+)\t([sk])\t(%d?)\t")
        if w then phrases[w] = {{class = kind, level = tonumber(level) or 0}}; starts[w:match("^%a+")] = true end
    end
    local none = {}
    learn.find = function(w) return phrases[w] or none end
    local levels, chapters, all, names, forms = {[0] = 0, 0, 0, 0, 0, 0}, {}, {}, {}, {}
    local ok, err = pcall(function()
        for chapter in (text.."\f"):gmatch("([^\f]*)\f") do
            local c = {n = 0, words = {}, where = {}}
            chapters[#chapters + 1] = c
            local function met(w, level, sentence, from, to)
                local e = c.words[w]
                if not e then e = {n = 0, level = level}; c.words[w] = e end
                e.n = e.n + 1
                all[w] = (all[w] or 0) + 1
                local good = #sentence > 30 and #sentence < 170
                if not e.sentence or good and not e.good then e.sentence, e.from, e.to, e.good = sentence, from, to, good end
            end
            -- Closing quotes belong to the sentence before them; \29 and \30 stand for them as single bytes.
            chapter = chapter:gsub("%s+", " "):gsub("”", "\29"):gsub("([.!?\29])’", "%1\30")
            for sentence in chapter:gmatch("[^.!?]+[.!?]*[\"')\29\30]*") do
                sentence = sentence:gsub("^[%s\29\30]+", ""):gsub("\29", "”"):gsub("\30", "’")
                local t = learn.tokens(sentence)
                c.n = c.n + #t
                for i, w in ipairs(t) do
                    local low = w.low
                    local f = forms[low]
                    if not f then
                        local root = hints.base(low, list)
                        f = {root = root, level = root and list[root] and list[root].level or (#low < 3 or low:find("'")) and 0 or 5, start = starts[low] or root and starts[root]}
                        -- "growing" is as easy as "grow".
                        local stem = low:match("^(%a%a+)ing$")
                        if f.level > 0 and f.level < 5 and stem and (list[stem] or list[stem.."e"] or {level = 9}).level == 0 then f.level = 0 end
                        if low == "is" or low == "are" or low == "was" or low == "were" or low == "been" then f.start = true end
                        forms[low] = f
                    end
                    local name = i > 1 and w.name
                    if name then names[low] = (names[low] or 0) + 1 end
                    levels[name and 0 or f.level] = levels[name and 0 or f.level] + 1
                    if f.level > 0 and f.level < 5 and not name then met(f.root, f.level, sentence, i, i) end
                    if f.start and not name then
                        local p = learn.phrase(t, i, i)
                        if p and p.from == i and p.entry.level > 0 then met(p.word, p.entry.level, sentence, i, p.split and i or p.to) end
                    end
                end
            end
        end
    end)
    learn.find = find
    assert(ok, err)
    local out = {"levels\t"..table.concat(levels, "\t", 0, 5)}
    for i, c in ipairs(chapters) do
        local counts, order = {}, {}
        for w, e in pairs(c.words) do
            if (names[w] or 0) < all[w] then
                counts[#counts + 1] = escape(w).."="..e.n
                e.word = w
                e.score = math.min(e.n, 6) * 2 + math.min(all[w], 12) * .25 + ({1, 2, 1, 0})[e.level] + (e.good and 1 or 0)
                order[#order + 1] = e
            end
        end
        table.sort(counts)
        table.sort(order, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.word < b.word end)
        out[#out + 1] = "chapter\t"..i.."\t"..c.n.."\t"..table.concat(counts, " ")
        local taken = {0, 0, 0, 0}
        for _, e in ipairs(order) do
            if taken[e.level] < 20 and learn.find(e.word)[1] then
                taken[e.level] = taken[e.level] + 1
                out[#out + 1] = table.concat({"word", i, e.word, e.level, e.n, M.mark(e.sentence, e.from, e.to)}, "\t")
            end
        end
    end
    return out
end
-- Put \1 and \2 around the words from..to, and shorten a long sentence around them.
function M.mark(sentence, from, to)
    local i, at = 0, 1
    local open, close
    while true do
        -- The same words as in learn.tokens.
        local a, b = sentence:find("%a[%a']*", at)
        if not a then break end
        while sentence:sub(b + 1, b + 3) == "’" and sentence:sub(b + 4, b + 4):find("%a") do b = select(2, sentence:find("%a[%a']*", b + 4)) end
        i = i + 1
        if i == from then open = a end
        if i == to then close = b; break end
        at = b + 1
    end
    if not close then return sentence end
    local before, word, after = sentence:sub(1, open - 1), sentence:sub(open, close), sentence:sub(close + 1)
    if #before > 120 then before = "…\194\160"..(before:sub(-110):match("%s(.*)$") or "") end
    if #after > 120 then after = (after:sub(1, 110):match("^(.*)%s") or "").."\194\160…" end
    return before.."\1"..word.."\2"..after
end
-- The result file as tables; nil when the book has not been counted.
function M.read(path)
    local f = io.open(path, "rb")
    if not f then return end
    local book = {levels = {}, chapters = {}, all = {}, parts = {}}
    for line in f:lines() do
        local kind, rest = line:match("^(%a+)\t(.*)$")
        if kind == "levels" then
            local i = 0
            for n in rest:gmatch("%d+") do book.levels[i] = tonumber(n); i = i + 1 end
        elseif kind == "part" then
            local title, more, xp = rest:match("^([^\t]*)\t(%d)\t(.*)$")
            if xp then table.insert(book.parts, {title = title, more = more == "1", xp = xp}) end
        elseif kind == "chapter" then
            local n, words, counts = rest:match("^(%d+)\t(%d+)\t(.*)$")
            book.chapters[tonumber(n)] = {n = tonumber(words), counts = counts, words = {}}
        elseif kind == "word" then
            local n, w, level, count, sentence = rest:match("^(%d+)\t([^\t]+)\t(%d)\t(%d+)\t(.*)$")
            if n then
                local e = {word = w, level = tonumber(level), n = tonumber(count), sentence = sentence}
                table.insert(book.chapters[tonumber(n)].words, e)
                local sum = book.all[w]
                if sum then sum.n = sum.n + e.n else book.all[w] = {word = w, level = e.level, n = e.n, sentence = sentence} end
            end
        end
    end
    f:close()
    return book.levels[5] and #book.parts <= #book.chapters and book or nil
end
-- Words from `list` worth learning: hard enough, not saved and not crossed out before.
-- Easier phrases count too, because their words give no clue.
function M.pick(list, level, saved, known, most)
    local out = {}
    for _, e in ipairs(list) do
        if #out < most and e.level >= (e.word:find(" ", 1, true) and math.max(1, level - 1) or level) and not saved[e.word] and not known[e.word] then out[#out + 1] = e end
    end
    return out
end
-- How many of 100 words are easier than the chosen level, and what level the book needs.
function M.share(levels, level)
    local total, sum, easy, need = 0, 0, 0, nil
    for i = 0, 5 do total = total + levels[i] end
    if total == 0 then return 0, "B1" end
    for i = 0, 4 do
        sum = sum + levels[i]
        if i < level then easy = easy + levels[i] end
        -- Words outside the lists are mostly names and made-up words.
        if not need and sum / math.max(1, total - levels[5]) >= .96 then need = math.max(1, i) end
    end
    -- Count the words outside the lists as half known.
    return math.floor((easy + levels[5] / 2) * 100 / total), LEVELS[need or 4]
end

-- Reader part --------------------------------------------------------------
local S = G_reader_settings
local UI, util, Event
local Reader = {}
Reader.__index = Reader
function M.enabled() return S:readSetting("inkleaf_chapter_words") ~= false end
function Reader:handleEvent(event)
    local handler = self[event.handler]
    if handler then return handler(self, unpack(event.args, 1, event.args.n)) end
end
function Reader:resetLayout() end
function Reader:english() return self.ui.inkleaf_hints and self.ui.inkleaf_hints:english() end
-- The chapters as they were counted; only their pages change with the text size.
function Reader:toc()
    if not self.list then
        self.list = self.book.parts
        local before = 1
        for _, p in ipairs(self.list) do
            p.page = math.max(before, self.ui.document:getPageFromXPointer(p.xp) or before)
            before = p.page
        end
    end
    return self.list
end
-- Before counting: the table of contents, or the whole book as one chapter.
function Reader:contents()
    self.ui.toc:fillToc()
    local list = {}
    for _, e in ipairs(self.ui.toc.toc or {}) do
        if e.xpointer and #list < 600 then list[#list + 1] = {title = tostring(e.title or ""):gsub("%c", " "), xp = e.xpointer, page = e.page} end
    end
    if #list < 2 then list = {{title = "", xp = self.ui.document:getPageXPointer(1), page = 1}} end
    return list
end
function Reader:onTocReset() self.list, self.offered = nil, nil end
function Reader:path()
    if not self.file then
        local name = self.ui.document.file
        self.file = dir.."/"..require("ffi/sha2").md5(name..":"..(require("libs/libkoreader-lfs").attributes(name, "size") or 0)..":1")..".tsv"
    end
    return self.file
end
-- Chapter at a page: number, starts here, ends here.
function Reader:at(page)
    local list, at = self:toc(), nil
    for i, c in ipairs(list) do if c.page <= page then at = i else break end end
    if not at then return end
    return at, list[at].page == page, (list[at + 1] and list[at + 1].page or self.ui.document:getPageCount() + 1) - 1 == page
end
function Reader:level() local n = hints.level(); return n == 0 and 2 or n end
function Reader:words(n)
    local c = self.book and self.book.chapters[n]
    if not c or c.n < 250 then return {} end
    return M.pick(c.words, self:level(), learn.words(), M.known(), M.MOST)
end
function Reader:useful()
    local list = {}
    for _, e in pairs(self.book.all) do list[#list + 1] = e end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end; return a.word < b.word end)
    return M.pick(list, self:level(), learn.words(), M.known(), 20)
end
-- Words being learned that this chapter used, and words looked up in it.
function Reader:met(n)
    local c, saved, counts, out = self.book and self.book.chapters[n], learn.words(), {}, {}
    if not c or c.n < 250 then return out end
    for w, k in c.counts:gmatch("(%S+)=(%d+)") do counts[w:gsub("_", " ")] = tonumber(k) end
    local list = hints.load()
    for w, streak in pairs(saved) do
        local low = w:lower()
        local times = counts[low] or counts[hints.base(low, list) or ""]
        local looked = learn.looked and learn.looked[w]
        if (times or looked) and streak < learn.LEARNED then out[#out + 1] = {word = w, n = times or 0, looked = looked} end
    end
    table.sort(out, function(a, b)
        if (a.looked or false) ~= (b.looked or false) then return a.looked or false end
        if a.n ~= b.n then return a.n > b.n end
        return a.word < b.word
    end)
    while #out > M.MOST do table.remove(out) end
    return out
end
-- What the line under this page offers: text and action, or nothing.
function Reader:offer(page)
    if not self.book or not M.enabled() then return end
    if not self.offered or self.offered.page ~= page then
        local o = {page = page}
        self.offered = o
        local ok, err = pcall(function()
            local n, starts, ends = self:at(page)
            if not n then return end
            if starts then
                local words = self:words(n)
                if #words >= 3 then o.text = #words.." words to know  ›"; o.open = function() self:before(n, words) end end
            end
            if ends and not o.text then
                local met = self:met(n)
                if #met >= 3 then o.text = "Review "..#met.." words  ›"; o.open = function() self:after(n, met) end end
            end
        end)
        if not ok then print("InkLeaf chapter:", err) end
    end
    return self.offered.text, self.offered.open
end
function Reader:onPageUpdate(page)
    if not self.book then return end
    local n = self:at(page)
    if n and self.chapter and n ~= self.chapter and page ~= self.last then
        -- The last page of the old chapter has been left: its look-ups are done.
        if page > (self.last or 0) then learn.looked = {} end
    end
    self.chapter, self.last = n, page
end

-- Counting in the background: the text one chapter at a time while nothing else happens,
-- then the slow part in its own process.
function Reader:prepare()
    if not M.enabled() or not self:english() or self.closed then return end
    self.book = M.read(self:path())
    if self.book then return self:ready() end
    local list, doc = self:contents(), self.ui.document
    local lfs = require("libs/libkoreader-lfs")
    lfs.mkdir(home.."/cache"); lfs.mkdir(dir)
    local parts, i, text = {}, 0, self:path()..".txt"
    self.step = function()
        if self.closed then return end
        -- Reading text would clear a word the reader is holding.
        if self.ui.highlight and self.ui.highlight.selected_text then return UI:scheduleIn(3, self.step) end
        i = i + 1
        if list[i] then
            local last = list[i + 1] and list[i + 1].xp or doc:getPageXPointer(doc:getPageCount())
            local ok, part = pcall(doc.getTextFromXPointers, doc, list[i].xp, last)
            part = ok and part or ""
            local first, stop = list[i].page, list[i + 1] and list[i + 1].page or doc:getPageCount()
            local n = math.min(math.ceil(#part / M.PART), math.floor((stop - first) / 2))
            if #part > M.LONG and n > 1 and not list[i].cut then
                -- A long chapter becomes parts of about twenty minutes each.
                list[i].cut = true
                for k = n - 1, 1, -1 do
                    local page = first + math.floor((stop - first) * k / n)
                    table.insert(list, i + 1, {title = list[i].title, more = true, cut = true, page = page, xp = doc:getPageXPointer(page)})
                end
                i = i - 1
            else parts[i] = part:gsub("\f", " ") end
            return UI:scheduleIn(.15, self.step)
        end
        local f = io.open(text, "wb")
        if not f then return end
        f:write(table.concat(parts, "\f"))
        f:close()
        parts = nil
        local pid = util.runInSubProcess(function() M.build(text, self:path(), list) end)
        if not pid then return end
        local tries = 0
        self.step = function()
            tries = tries + 1
            if not util.isSubProcessDone(pid) then if tries < 200 then UI:scheduleIn(3, self.step) end; return end
            if self.closed then return end
            self.book = M.read(self:path())
            if self.book then self:ready() end
        end
        UI:scheduleIn(3, self.step)
    end
    UI:scheduleIn(.5, self.step)
end
function M.build(text, out, parts)
    local ffi = require("ffi")
    pcall(ffi.cdef, "int nice(int);")
    pcall(function() ffi.C.nice(15) end)
    local started = os.time()
    local f = assert(io.open(text, "rb"))
    local data = f:read("*a")
    f:close()
    os.remove(text)
    local ok, lines = pcall(M.count, data)
    if not ok then print("InkLeaf book words:", lines); return end
    f = assert(io.open(out..".new", "wb"))
    for _, p in ipairs(parts) do f:write("part\t", p.title, "\t", p.more and 1 or 0, "\t", p.xp, "\n") end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    os.rename(out..".new", out)
    print("InkLeaf book words: "..#lines.." lines in "..(os.time() - started).." s")
end
function Reader:ready()
    self.offered = nil
    self:onPageUpdate(self.ui.document:getCurrentPage())
    if self:offer(self.ui.document:getCurrentPage()) then self:redrawLine() end
end
function Reader:redrawLine()
    self.offered = nil
    local footer = self.ui.view.footer
    if footer and footer.inkleaf then footer:_updateFooterText(true) end
end
function Reader:onCloseDocument()
    self.closed = true
    UI:unschedule(self.start)
    UI:unschedule(self.step)
    if self.file then os.remove(self.file..".txt") end
end
function Reader:addToMainMenu(items)
    items.inkleaf_words = {text = "Words in this book", sorting_hint = "typeset", enabled_func = function() return self.book ~= nil end, callback = function() self:overview() end}
end

-- Screens ------------------------------------------------------------------
local Screen
function Reader:show(title, back, build)
    local screen = Screen:new{ui = self.ui, title = title, back = back, draw = build}
    UI:show(screen, "ui")
    M.last = screen
    return screen
end
-- Ten words; a tap crosses out one that is already known.
function Reader:before(n, words, title)
    local sentences, names, off = {}, {}, {}
    for i, e in ipairs(words) do names[i], sentences[i] = e.word, e.sentence end
    local found = learn.describe(names, sentences, true)
    local page, pages = 1, math.ceil(#words / 10)
    local part = n and self:toc()[n] or {title = ""}
    local chapter = part.title
    return self:show(title or (part.more and "For the next pages" or chapter ~= "" and "Before "..chapter or "Before this chapter"), "‹  Book", function(s)
        s:wrap("Useful words you have not learned. Tap one you already know.", s:px(24), s:px(66), s:px(488), 16, false, 2)
        local left = 0
        for i, e in ipairs(words) do if not off[i] then left = left + 1 end end
        for row = 1, 10 do
            local i = (page - 1) * 10 + row
            local e = words[i]
            if e then
                local y = s:px(118 + (row - 1) * 50)
                local wide = s:text(e.word, s:px(24), y, s:px(168), s:px(50), 18, not off[i])
                if off[i] then s:line(s:px(24), y + s:px(26), wide, 2) end
                s:text(off[i] and "I know this" or found[e.word].vi ~= "" and found[e.word].vi or found[e.word].en, s:px(200), y, s:px(268), s:px(50), 17)
                s:text(LEVELS[e.level], s:px(472), y, s:px(40), s:px(50), 14, false, false, nil, true)
                s:line(s:px(24), y + s:px(49), s:px(488), 1, true)
                s:hit(0, y, s.dimen.w, s:px(50), function() off[i] = not off[i]; s:redraw() end)
            end
        end
        local function finish(save)
            local known, chosen = {}, {}
            for i, e in ipairs(words) do if off[i] then known[#known + 1] = e.word else chosen[#chosen + 1] = e end end
            remember(known)
            if save then
                local title = self.ui.doc_props and self.ui.doc_props.display_title or ""
                if not learn.add(chosen, title) then print("InkLeaf chapter: words not saved") end
            end
            if self.ui.inkleaf_hints and (#known > 0 or save) then self.ui.inkleaf_hints:refresh() end
            self:redrawLine()
            s:onClose()
        end
        local second = pages > 1 and {text = page == 1 and "More words" or "‹  Back", action = function() page = page % pages + 1; s:redraw() end}
            or {text = "Just read", action = function() finish(false) end}
        s:buttons({second, {text = left > 0 and "Learn "..left.." and read" or "Read", full = true, action = function() finish(left > 0) end}}, s:px(24), s:px(648), s:px(488))
    end)
end
function Reader:after(n, met)
    local chapter = self:toc()[n].title
    local cut = self:toc()[n].more or self:toc()[n + 1] and self:toc()[n + 1].more
    return self:show(cut and "The last pages" or chapter ~= "" and chapter.." finished" or "Chapter finished", "‹  Book", function(s)
        local wide = s:text(tostring(#met), s:px(24), s:px(74), s:px(150), s:px(70), 52, true)
        s:text(#met == 1 and "word you met" or "words you met", s:px(42) + wide, s:px(82), s:px(300), s:px(28), 19)
        s:text(cut and "in these pages" or "in this chapter", s:px(42) + wide, s:px(110), s:px(300), s:px(28), 19)
        for i = 1, math.min(7, #met) do
            local e, y = met[i], s:px(160 + (i - 1) * 52)
            s:text(e.word, s:px(24), y, s:px(280), s:px(52), 19, true)
            s:text(e.looked and "looked up" or e.n == 1 and "met once" or "met "..e.n.." times", s:px(310), y, s:px(202), s:px(52), 16, false, false, nil, true)
            s:line(s:px(24), y + s:px(51), s:px(488), 1, true)
        end
        if #met > 7 then s:text("and "..(#met - 7).." more", s:px(24), s:px(526), s:px(400), s:px(36), 16) end
        local words = {}
        for i, e in ipairs(met) do words[i] = e.word end
        s:buttons({{text = "Review "..#met.." words, about "..math.max(1, math.ceil(#met / 3)).." min", full = true, action = function()
            s:onClose()
            package.loaded.inkleaf_review(words, function() if not self.closed then self.ui.inkleaf_hints:refresh(); self:redrawLine() end end)
        end}}, s:px(24), s:px(576), s:px(488))
        s:text("Words in this book", s:px(24), s:px(644), s:px(240), s:px(60), 17, true)
        s:hit(0, s:px(640), s:px(268), s:px(80), function() s:onClose(); self:overview() end)
        s:text(cut and "Keep reading  ›" or "Next chapter  ›", s:px(272), s:px(644), s:px(240), s:px(60), 17, true, false, nil, true)
        s:hit(s:px(268), s:px(640), s:px(268), s:px(80), function() s:onClose(); self.ui:handleEvent(Event:new("GotoViewRel", 1)) end)
    end)
end
function Reader:overview()
    if not self.book then return end
    local doc = self.ui.document
    local title = self.ui.doc_props and self.ui.doc_props.display_title or "This book"
    local n = self:at(doc:getCurrentPage())
    local level = self:level()
    local share, need = M.share(self.book.levels, level)
    local chapter, useful, saved = n and self:words(n) or {}, self:useful(), learn.savedFrom(title)
    return self:show(title, "‹  Book", function(s)
        s:text("You know about "..share.." of 100 words", s:px(24), s:px(74), s:px(488), s:px(40), 19, true)
        s:frame_(s:px(24), s:px(120), s:px(488), s:px(14))
        s:line(s:px(24), s:px(120), math.floor(s:px(488) * share / 100), s:px(14))
        local y = 152
        local function row(name, value, action)
            s:text(name, s:px(24), s:px(y), s:px(380), s:px(64), 18, true)
            s:text(tostring(value)..(action and "   ›" or ""), s:px(400), s:px(y), s:px(112), s:px(64), 18, false, false, nil, true)
            s:line(s:px(24), s:px(y + 63), s:px(488), 1, true)
            if action then s:hit(0, s:px(y), s.dimen.w, s:px(64), function() s:onClose(); action() end) end
            y = y + 64
        end
        row("New words in this part", #chapter, #chapter > 0 and function() self:before(n, chapter) end)
        row("Most useful in this book", #useful, #useful > 0 and function() self:before(nil, useful, "Most useful words") end)
        row("Saved from this book", saved)
        s:wrap("Level: about "..need..". "..(share >= 97 and "Easy for you." or share >= 90 and "Good for learning while you read." or "Hard: expect many new words."), s:px(24), s:px(y + 22), s:px(488), 18, false, 3)
        s:wrap("An estimate from word lists and your “Words above difficult words” setting.", s:px(24), s:px(y + 62), s:px(488), 15, false, 3)
        s:buttons({{text = "Continue reading", full = true, action = function() s:onClose() end}}, s:px(24), s:px(640), s:px(488))
    end)
end

function M.attach(ui)
    local self = setmetatable({ui = ui, step = function() end}, Reader)
    self.start = function()
        local ok, err = pcall(self.prepare, self)
        if not ok then print("InkLeaf chapters:", err) end
    end
    ui:registerModule("inkleaf_chapters", self)
    ui.menu:registerToMainMenu(self)
    -- After the page is on the screen and its hints are drawn.
    ui:registerPostReaderReadyCallback(function() UI:scheduleIn(M.DELAY or 2, self.start) end)
end
function M.install()
    UI, util, Event = require("ui/uimanager"), require("ffi/util"), require("ui/event")
    local BB, Device = require("ffi/blitbuffer"), require("device")
    Screen = package.loaded.inkleaf_lookup.Pop:extend{name = "InkLeafWords", covers_fullscreen = true}
    function Screen:init()
        local Geom, Range = require("ui/geometry"), require("ui/gesturerange")
        self.dimen = Geom:new{x = 0, y = 0, w = Device.screen:getWidth(), h = Device.screen:getHeight()}
        self.ges_events = {PopTap = {Range:new{ges = "tap", range = self.dimen}}, PopSwipe = {Range:new{ges = "swipe", range = self.dimen}}}
        self.unit = math.min(self.dimen.w / 536, self.dimen.h / 724)
        self:build()
    end
    function Screen:line(x, y, w, h, grey) self.rects[#self.rects + 1] = {x = x, y = y, w = w, h = h, grey = grey} end
    function Screen:frame_(x, y, w, h) self.boxes_[#self.boxes_ + 1] = {x = x, y = y, w = w, h = h} end
    function Screen:build()
        self:free()
        self.hits, self.boxes_, self.rects, self.frame = {}, {}, {}, self.dimen
        local ok, capacity = pcall(function() return Device:getPowerDevice():getCapacity() end)
        self:text(self.title, self:px(24), self:px(4), self:px(286), self:px(52), 21, true)
        self:text(os.date("%H:%M")..(ok and tonumber(capacity) and "   "..capacity.."%" or ""), self:px(314), self:px(4), self:px(112), self:px(52), 14, false, true)
        self:text(self.back, self:px(426), self:px(4), self:px(96), self:px(52), 17, true, true)
        self:hit(self:px(420), 0, self.dimen.w, self:px(60), function() self:onClose() end)
        self:line(0, self:px(58), self.dimen.w, self:px(1.5))
        self.draw(self)
    end
    function Screen:paintTo(bb, x, y)
        bb:paintRect(x, y, self.dimen.w, self.dimen.h, BB.COLOR_WHITE)
        local round = self:px(5)
        for _, b in ipairs(self.boxes_) do
            if b.full then bb:paintRoundedRect(x + b.x, y + b.y, b.w, b.h, BB.COLOR_BLACK, round)
            else bb:paintBorder(x + b.x, y + b.y, b.w, b.h, self:px(1.5), BB.COLOR_BLACK, b.h > self:px(20) and round or 0) end
        end
        for _, l in ipairs(self.rects) do bb:paintRect(x + l.x, y + l.y, l.w, l.h, l.grey and BB.COLOR_DARK_GRAY or BB.COLOR_BLACK) end
        for _, i in ipairs(self.items) do i.widget:paintTo(bb, x + i.x, y + i.y) end
    end
    function Screen:redraw()
        if self.closed then return end
        self:build()
        UI:setDirty(self, "ui")
    end
    function Screen:onPopSwipe() return true end
    local RUI = require("apps/reader/readerui")
    local register = RUI.registerModule
    RUI.registerModule = function(ui, name, module, ...)
        local result = register(ui, name, module, ...)
        if name == "typeset" then
            local ok, err = pcall(M.attach, ui)
            if not ok then print("InkLeaf chapters unavailable:", err) end
        end
        return result
    end
end
return M
