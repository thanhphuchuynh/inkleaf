-- The pop-up for a looked-up word: Vietnamese first, then English, origin, the
-- sentence and saving. KOReader's own window opens when our dictionaries have no answer.
local M = {}
local UI, Device, Event = require("ui/uimanager"), require("device"), require("ui/event")
local Geom, Range, Font = require("ui/geometry"), require("ui/gesturerange"), require("ui/font")
local BB, Text, Box = require("ffi/blitbuffer"), require("ui/widget/textwidget"), require("ui/widget/textboxwidget")
local Screen, S = Device.screen, G_reader_settings
local learn = package.loaded.inkleaf_learn
local BLACK, WHITE = BB.COLOR_BLACK, BB.COLOR_WHITE

local function vietnameseFirst() return S:readSetting("inkleaf_english_first") ~= true end

local Pop = require("ui/widget/container/inputcontainer"):extend{name = "InkLeafLookup"}
function Pop:init()
    self.dimen = Geom:new{x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight()}
    self.ges_events = {
        PopTap = {Range:new{ges = "tap", range = self.dimen}},
        PopSwipe = {Range:new{ges = "swipe", range = self.dimen}},
    }
    -- The mockup's unit: 536 units across the screen.
    self.unit = math.min(self.dimen.w, self.dimen.h) / 536
    self.mode = not (vietnameseFirst() and self.entry.vi ~= "") and self.entry.en ~= "" and "en" or nil
    self:build()
end
function Pop:px(n) return math.floor(n * self.unit + .5) end
function Pop:face(n, bold) return Font:getFace(bold and "tfont" or "cfont", self:px(n) * 100 / Screen:scaleBySize(100)) end
function Pop:free()
    for _, i in ipairs(self.items or {}) do i.widget:free() end
    self.items = {}
end
function Pop:text(text, x, y, w, h, size, bold, center, color, right)
    local t = Text:new{text = text, face = self:face(size, bold), max_width = w, fgcolor = color or BLACK, padding = 0}
    local s = t:getSize()
    self.items[#self.items + 1] = {widget = t, x = math.floor(x + (center and (w - s.w) / 2 or right and w - s.w or 0)), y = y + math.floor((h - s.h) / 2)}
    return s.w
end
-- Wrapped text of at most `lines` lines; returns the y below it.
function Pop:wrap(text, x, y, w, size, bold, lines)
    if text == "" then return y end
    local face = self:face(size, bold)
    local t = Box:new{text = text, face = face, width = w, line_height = .25, height = math.floor(self:px(size) * 1.7 * lines),
        height_adjust = true, height_overflow_show_ellipsis = true}
    self.items[#self.items + 1] = {widget = t, x = x, y = y}
    return y + t:getSize().h
end
function Pop:hit(x, y, w, h, action) self.hits[#self.hits + 1] = {x = x, y = y, w = w, h = h, action = action} end
function Pop:buttons(list, x, y, w)
    local gap, h = self:px(8), self:px(56)
    local each = math.floor((w - gap * (#list - 1)) / #list)
    for i, b in ipairs(list) do
        local at = x + (i - 1) * (each + gap)
        self.boxes_[#self.boxes_ + 1] = {x = at, y = y, w = each, h = h, full = b.full}
        self:text(b.text, at + self:px(3), y, each - self:px(6), h, 15, true, true, b.full and WHITE or BLACK)
        self:hit(at, y, each, h, b.action)
    end
    return y + h
end
-- Lay everything out from y = 0, then move it to the bottom of the screen, or to the top
-- when it would hide the word.
function Pop:build()
    self:free()
    self.hits, self.boxes_, self.lines = {}, {}, {}
    local e, px = self.entry, function(n) return self:px(n) end
    local left, width = px(12), self.dimen.w - 2 * px(12)
    local x, w, y = left + px(20), width - 2 * px(20), px(10)
    local sentence = self.mode == "sentence"
    local taken = self:text(sentence and "Sentence" or self.shown or self.word, x, y, w - px(110), px(46), sentence and 18 or 25, true)
    if not sentence then
        if e.level ~= "" then  -- a small box, as in "B2"
            local at = x + taken + px(10)
            local wide = self:text(e.level, at + px(7), y + px(14), px(40), px(22), 13)
            self.boxes_[#self.boxes_ + 1] = {x = at, y = y + px(14), w = wide + px(14), h = px(22)}
        end
        local sound = (e.form:lower() ~= (self.shown or self.word):lower() and e.form.."   " or "")..e.ipa..(e.ipa ~= "" and "   " or "")..e.kind
        if sound ~= "" then self:text(sound, x, y + px(44), w - px(60), px(22), 14); y = y + px(18) end
    end
    self:text("×", x + w - px(40), px(10), px(54), px(54), 26, false, true)
    self:hit(left + width - px(84), 0, px(84), px(66), function() self:onClose() end)
    y = y + px(54)
    if sentence then
        y = self:wrap(self.message, x, y + px(4), w, self.small and 16 or 19, false, 8)
        if self.note then
            local back = "‹ "..self.word
            self:text(self.note, x, y + px(14), w / 2, px(30), 14)
            self:text(back, x + w / 2, y + px(14), w / 2, px(30), 14, true, false, nil, true)
            self:hit(x + w / 2, y, w / 2 + px(20), px(56), function() self:backToWord() end)
            y = y + px(42)
        end
        if self.choices then y = self:buttons(self.choices, x, y + px(14), w) end
    else
        local top = y
        if self.mode == "origin" then
            y = self:wrap(e.origin ~= "" and e.origin or "The origin dictionary does not have this word.", x, y + px(6), w, 17, false, 6)
        elseif self.mode == "en" then
            -- Up to three meanings; the card keeps the first one.
            for i = 1, math.min(3, #e.list) do
                y = self:wrap((#e.list > 1 and i..".  " or "")..e.list[i], x, y + px(6), w, 17, false, 4)
            end
            if not e.list[1] then y = self:wrap("The English dictionary does not have this word.", x, y + px(6), w, 18, false, 2) end
        else
            y = self:wrap(e.vi ~= "" and e.vi or e.en, x, y + px(4), w, e.vi ~= "" and 25 or 19, e.vi ~= "", 4)
            if e.vi ~= "" and e.en ~= "" then y = self:wrap(e.en, x, y + px(6), w, 17, false, 4) end
        end
        if self.mode == "en" then self:text("All dictionaries  ›", x, y + px(6), w, px(36), 15, true); y = y + px(42) end
        if self.mode == "en" then self:hit(left, y - px(46), width, px(56), function() self:full() end) end
        -- A tap on a line below the meaning changes the word, or the meaning that is kept.
        local function line(text, button, bold, height, action)
            y = y + px(height == 48 and 0 or 8)
            self.lines[#self.lines + 1] = {x = x, y = y, w = w}
            self:text(text, x, y, w - px(165), px(height), 17)
            self:text(button, x + w - px(160), y, px(160), px(height), bold and 17 or 14, bold, false, nil, true)
            self:hit(left, y, width, px(height), action)
            y = y + px(height)
        end
        if not self.mode then
            for i, s in ipairs(learn.others(e)) do
                if i == 1 then y = y + px(8) end
                line(s.vi, "Use this  ›", false, 48, function() self:use(s.vi) end)
            end
            if self.other then
                local phrase = self.other.phrase
                line(phrase and "Part of a phrase" or "Only the word", self.other.word.."  ›", true, 52, function() self:switch() end)
            end
        end
        local list = {
            {text = "English", full = self.mode == "en", action = function() self:show("en") end},
            {text = "Origin", full = self.mode == "origin", action = function() self:show("origin") end},
            {text = "Sentence", action = function() self:translate() end},
            {text = self.saved and "Saved ✓" or "Save", full = self.saved, action = function() self:save() end},
        }
        y = self:buttons(list, x, y + px(14), w)
    end
    local height = y + px(16)
    local top = self.dimen.h - px(12) - height
    for _, b in ipairs(self.boxes or {}) do
        if b.y + b.h > top and b.y > height + px(12) then top = px(12); break end
    end
    for _, list in ipairs{self.items, self.boxes_, self.hits, self.lines} do for _, i in ipairs(list) do i.y = i.y + top end end
    self.frame = Geom:new{x = left, y = top, w = width, h = height}
end
-- Where the sentence stands on the page, for the grey bars behind it.
function Pop:places()
    if self.marks then return self.marks end
    self.marks = {}
    local ok, err = pcall(function()
        local hints, doc = self.ui.inkleaf_hints and package.loaded.inkleaf_hintlib, self.ui.document
        if not hints or not self.at then return end
        local from, to = hints.sentence(doc, doc:getCurrentPage(), self.at)
        if from then self.marks = doc:getScreenBoxesFromPositions(from, to, true) or {} end
    end)
    if not ok then print("InkLeaf sentence:", err) end
    return self.marks
end
-- The other words of a phrase, darkened like the word that was held.
function Pop:phrasePlaces()
    if self.parts then return self.parts end
    self.parts = {}
    local ok, err = pcall(function()
        local doc, p = self.ui.document, self.phrase
        if not p or not self.at or not doc.getNextVisibleWordStart then return end
        local function walk(steps, want)
            local xp = self.at
            for _ = 1, math.abs(steps) do
                if steps > 0 then xp = doc:getNextVisibleWordStart(doc:getNextVisibleWordEnd(xp)) else xp = doc:getPrevVisibleWordStart(xp) end
                if not xp then return end
            end
            local stop = doc:getNextVisibleWordEnd(xp)
            if stop and (doc:getTextFromXPointers(xp, stop) or ""):lower():find(want, 1, true) == 1 then
                for _, b in ipairs(doc:getScreenBoxesFromPositions(xp, stop, true) or {}) do table.insert(self.parts, b) end
            end
        end
        for i = p.from, p.to do
            local inside = not p.split or i == p.from or i >= p.split
            if inside and (i < p.held or i > p.heldTo) then walk(i - p.held, p.words[i].low) end
        end
    end)
    if not ok then print("InkLeaf phrase:", err) end
    -- Reading text clears the selection on the page: select the word again.
    local word = self.ui.highlight and self.ui.highlight.selected_text
    if word and word.pos0 and word.pos1 then pcall(self.ui.document.getTextFromXPointers, self.ui.document, word.pos0, word.pos1, true) end
    return self.parts
end
function Pop:paintTo(bb, x, y)
    if self.shown and self.mode ~= "sentence" and self.ui.view.view_mode == "page" then
        for _, b in ipairs(self:phrasePlaces()) do bb:darkenRect(x + b.x, y + b.y, b.w, b.h, .3) end
    end
    if self.mode == "sentence" and self.ui.view.view_mode == "page" then
        for _, b in ipairs(self:places()) do bb:darkenRect(x + b.x, y + b.y, b.w, b.h, .18) end
    end
    local f, line, round = self.frame, self:px(1.5), self:px(5)
    bb:paintRoundedRect(x + f.x, y + f.y, f.w, f.h, WHITE, round)
    bb:paintBorder(x + f.x, y + f.y, f.w, f.h, 2 * line, BLACK, round)
    for _, b in ipairs(self.boxes_) do
        if b.full then bb:paintRoundedRect(x + b.x, y + b.y, b.w, b.h, BLACK, round)
        else bb:paintBorder(x + b.x, y + b.y, b.w, b.h, line, BLACK, round) end
    end
    for _, l in ipairs(self.lines) do bb:paintRect(x + l.x, y + l.y, l.w, math.max(1, math.floor(line / 2)), BB.COLOR_DARK_GRAY) end
    for _, i in ipairs(self.items) do i.widget:paintTo(bb, x + i.x, y + i.y) end
end
function Pop:redraw()
    if self.closed then return end
    local old, page = self.frame, self.marked
    self:build()
    self.marked = self.mode == "sentence"
    local area = (page or self.marked or self.page_changed) and self.dimen or old:combine(self.frame)
    self.page_changed = nil
    UI:setDirty("all", function() return "ui", area end)  -- the page shows where the pop-up got smaller
end
function Pop:show(mode)
    self.mode = self.mode ~= mode and mode or nil
    self:redraw()
end
-- Keep another meaning of this word.
function Pop:use(vi)
    learn.use(self.entry, vi)
    self.entry.list = {}
    for i, s in ipairs({{vi = vi, en = self.entry.en}, unpack(learn.others(self.entry, 9))}) do self.entry.list[i] = s.en end
    learn.choose(self.word, vi)
    self:redraw()
end
-- Between a phrase and the single word. What was saved by itself follows the choice.
function Pop:switch()
    local other = self.other
    if not other.entry then other.entry = learn.describe({other.word}, {self.marked_sentence})[other.word] end
    local was = {word = self.word, entry = self.entry, shown = self.shown, phrase = self.phrase, old = self.old}
    if self.saved and not self.old then learn.remove(self.word) end
    self.word, self.entry, self.shown, self.phrase, self.other, self.old = other.word, other.entry, other.shown, other.phrase, was, other.old
    if self.old == nil then self.old = learn.has(self.word) end
    learn.again = true  -- one look-up, not two
    self.ui:handleEvent(Event:new("WordLookedUp", self.word, self.title))
    learn.again = nil
    self.saved = learn.has(self.word)
    self.page_changed = true
    self:redraw()
end
function Pop:save()
    if self.saved then
        if learn.remove(self.word) then self.saved = false end
    else
        self.ui:handleEvent(Event:new("WordLookedUp", self.word, self.title, true))
        self.saved = learn.has(self.word)
    end
    self:redraw()
end
-- The same word in KOReader's own window, with every dictionary.
function Pop:full()
    self:onClose(true)
    local d = self.dictionary
    require("ui/trapper"):wrap(function()
        learn.quiet, M.stock = true, true
        local ok, err = pcall(d.stardictLookup, d, self.word, d.enabled_dict_names, not d.disable_fuzzy_search, self.boxes, self.link, self.close_callback)
        learn.quiet, M.stock = nil, nil
        if not ok then print("InkLeaf full dictionary:", err) end
    end)
end

-- Sentence translation. Nothing leaves the Kindle before the reader has agreed once.
function Pop:say(message, note, choices, small)
    self.mode, self.message, self.note, self.choices, self.small = "sentence", message, note, choices, small
    self:redraw()
end
function Pop:backToWord() self.mode = nil; self:redraw() end
function Pop:translate()
    local back = {text = "Look up a word", action = function() self:backToWord() end}
    if self.sentence == "" then return self:say("This book does not give the sentence around the word.", nil, {back}) end
    if self.translation then return self:say(self.translation, "Translated online") end
    if not S:isTrue("inkleaf_translate") then
        return self:say("Translating sends this sentence to Google Translate:\n"..self.sentence, nil, {
            {text = "Allow and translate", full = true, action = function() S:saveSetting("inkleaf_translate", true); self:translate() end}, back}, true)
    end
    local Net = require("ui/network/manager")
    if not (Net:isWifiOn() and Net:isConnected()) then
        return self:say("Sentence translation needs Wi-Fi.", nil, {
            {text = "Turn on Wi-Fi", full = true, action = function() Net:turnOnWifiAndWaitForConnection(function() if not self.closed then self:fetch(back) end end) end}, back})
    end
    self:fetch(back)
end
function Pop:fetch(back)
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local done, result = Trapper:dismissableRunInSubprocess(function()
            return require("ui/translator"):translate(self.sentence, "vi", "en") or ""
        end, "Translating…", true)
        if self.closed then return end
        if done and result and result ~= "" then
            self.translation = result
            self:say(result, "Translated online")
        else self:say(done and "The translation service did not answer." or "Translation stopped.", nil, {
            {text = "Try again", full = true, action = function() self:translate() end}, back}) end
    end)
end

function Pop:onPopTap(_, ges)
    local x, y = ges.pos.x, ges.pos.y
    local f = self.frame
    if x < f.x or x >= f.x + f.w or y < f.y or y >= f.y + f.h then return self:onClose() end
    for _, h in ipairs(self.hits) do
        if x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h then h.action(); break end
    end
    return true
end
function Pop:onPopSwipe() return self:onClose() end
function Pop:onClose(keep)
    if self.closed then return true end
    self.closed = true
    UI:close(self)
    if keep ~= true then
        if self.highlight then self.highlight:clear(self.highlight:getClearId()) end
        if self.close_callback then self.close_callback() end
    end
    return true
end
function Pop:onCloseWidget()
    self.closed = true
    self:free()
    local area = self.marked and self.dimen or self.frame
    UI:setDirty(nil, function() return "ui", area end)
end

-- True when the pop-up is showing.
function M.open(dictionary, word, boxes, link, close_callback)
    local ui = dictionary.ui
    local hints = ui.inkleaf_hints
    if select(2, word:gsub("%S+", "")) > 4 or hints and not hints:english() then return false end
    local util = require("ffi/util")
    local s1, u1 = util.gettime()
    local title = ui.doc_props and ui.doc_props.display_title or ""
    local sentence, at = "", nil
    if ui.highlight then
        at = ui.highlight.selected_text and ui.highlight.selected_text.pos0
        local ok, before, after = pcall(ui.highlight.getSelectedWordContext, ui.highlight, 40)
        if ok and before then
            -- Without the word itself the context says nothing.
            sentence = learn.sentence(before, ui.highlight.selected_text.text or word, after)
        end
    end
    -- A phrase around the word comes first; the word itself is one tap away.
    local marked = sentence ~= "" and sentence or "\1"..word.."\2"
    local t, from, to = learn.tokens(marked)
    local ok, phrase = pcall(learn.phrase, t, from, to)
    if not ok then print("InkLeaf phrase:", phrase); phrase = nil end
    local single, shown, other = word, nil, nil
    if phrase then
        phrase.held, phrase.heldTo, phrase.words = from, to, t
        local parts = {}
        for i = phrase.from, phrase.to do
            if not phrase.split or i == phrase.from or i >= phrase.split then parts[#parts + 1] = t[i].low
            elseif parts[#parts] ~= "…" then parts[#parts + 1] = "…" end
        end
        word, shown = phrase.word, table.concat(parts, " ")
        if from == to then other = {word = single} end
    end
    local entry = learn.describe({word}, {marked})[word]
    if entry.vi == "" and entry.en == "" then return false end
    sentence = sentence:gsub("[\1\2]", ""):gsub("^…\194\160", ""):gsub("\194\160…$", "")
    local old = learn.has(word)
    ui:handleEvent(Event:new("WordLookedUp", word, title))
    local pop = Pop:new{marked_sentence = marked, shown = shown, phrase = phrase, other = other, old = old,ui = ui, dictionary = dictionary, highlight = dictionary.highlight, word = word, entry = entry, title = title,
        boxes = boxes, link = link, close_callback = close_callback, sentence = sentence, at = at, saved = learn.has(word)}
    UI:show(pop, "ui", pop.frame)
    local s2, u2 = util.gettime()
    print(string.format("InkLeaf lookup: %.0f ms", tonumber(s2 - s1) * 1000 + tonumber(u2 - u1) / 1000))
    M.last = pop
    return true
end
M.Pop = Pop
function M.install()
    local RD = require("apps/reader/modules/readerdictionary")
    local stock = RD.stardictLookup
    RD.stardictLookup = function(self, word, names, fuzzy, boxes, link, close_callback)
        -- "fear.” is saved and looked up as "fear".
        local bare = word:gsub("^[%s%p]+", ""):gsub("[%s%p]+$", "")
        for _, mark in ipairs{"“", "”", "‘", "’", "…", "—", "–"} do
            if bare:sub(1, #mark) == mark then bare = bare:sub(#mark + 1) end
            if bare:sub(-#mark) == mark then bare = bare:sub(1, -#mark - 1) end
        end
        bare = bare:gsub("^[%s%p]+", ""):gsub("[%s%p]+$", "")
        if bare ~= "" then word = bare end
        if word ~= "" and not M.stock and self.ui.document and not self.is_wiki then
            local ok, shown = pcall(M.open, self, word, boxes, link, close_callback)
            if ok and shown then return end
            if not ok then print("InkLeaf lookup:", shown) end
        end
        return stock(self, word, names, fuzzy, boxes, link, close_callback)
    end
end
return M
