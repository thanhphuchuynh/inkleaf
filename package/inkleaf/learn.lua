-- Saved words. KOReader's vocabulary database is the source of truth. This file
-- turns it into cards.tsv, which the native home screen also reads, and applies
-- reviews.tsv, which both screens append to. Intervals match KOReader's.
local M = {cards = {}}
local home = os.getenv("KO_HOME")
local cardsFile, reviewsFile, studyFile = home.."/cards.tsv", home.."/reviews.tsv", home.."/study.tsv"
local database = home.."/settings/vocabulary_builder.sqlite3"
local LEARNED, KNOWN, SESSION, TYPED = 6, 8, 10, 2
M.LEARNED = LEARNED
local intervals = {[0] = 5*60, 30*60, 12*3600, 24*3600, 48*3600, 96*3600, 7*86400, 15*86400}

local common = {}
for w in ([[a an the and or but if so as at by for from in into of off on out over to up with
    i me my you your he him his she her it its we us our they them their this that these those
    is am are was were be been being do does did has have had will would can could not no yes
    there here what who when where which how all any some]]):gmatch("%S+") do common[w] = true end
function M.isCommon(word) return common[word:lower()] == true end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return end
    local data = f:read("*a")
    f:close()
    return data
end
local function write(path, data)
    local f = assert(io.open(path..".new", "wb"))
    f:write(data)
    f:close()
    assert(os.rename(path..".new", path))
end
local function trim(s) return (s:gsub("^[%s,;:%-]+", ""):gsub("[%s,;:]+$", "")) end
local function clip(s, n)
    if #s <= n then return s end
    s = s:sub(1, n):gsub("[\192-\255][\128-\191]*$", "")
    return trim(s:match("^(.*)%s") or s).."…"
end
local function clean(s) return (tostring(s or ""):gsub("%c", " "):gsub("%s+", " ")) end

function M.interval(streak)
    return intervals[streak] or 30*86400*2^math.min(streak - 8, 6)
end
function M.apply(card, kind, time)
    if kind == "got" then card.streak = card.streak + 1
    elseif kind == "know" then card.streak = math.max(card.streak, KNOWN)
    else card.streak = 0 end
    card.reviews = math.max(0, card.reviews + (kind == "forgot" and -1 or 1))
    card.due, card.last = time + M.interval(card.streak), time
end

-- InkLeaf's own dictionary (see dictionary.py): sorted lines, so a binary search reads
-- a few hundred bytes. Returns a list of entries, the usual part of speech first.
local names = {n = "danh từ", v = "động từ", a = "tính từ", r = "trạng từ", p = "giới từ", c = "liên từ", o = "đại từ", i = "thán từ",
    d = "từ hạn định", m = "số từ", h = "", t = "trợ từ", s = "cụm động từ", k = "cụm từ"}
local CEFR = {[0] = "", "B1", "B2", "C1", "C2"}
local book, size
function M.find(word)
    local out = {}
    word = word:lower()
    if not book then
        book = io.open(home.."/words.tsv", "rb")
        if not book then return out end
        size = book:seek("end")
    end
    local low, high = 0, size  -- the first line for `word` starts in this range
    while high - low > 1 do
        local mid = math.floor((low + high) / 2)
        book:seek("set", mid)
        book:read("*l")
        local line = book:read("*l")
        if line and line:match("^[^\t]*") < word then low = mid else high = mid end
    end
    book:seek("set", low)
    if low > 0 then book:read("*l") end
    for line in book:lines() do
        local w, pos, level, ipa, vi, en = line:match("^([^\t]*)\t(%a)\t(%d?)\t([^\t]*)\t([^\t]*)\t(.*)$")
        if w == word then
            local e = {class = pos, kind = names[pos] or "", level = CEFR[tonumber(level)] or "", ipa = ipa, vi = vi, list = {}}
            for v in en:gmatch("[^|]+") do e.list[#e.list + 1] = v end
            out[#out + 1] = e
        elseif not w or w > word then break end
    end
    return out
end
-- The words of a sentence in lower case. `apart`: punctuation stands before the word.
-- Also returns the first and last word between \1 and \2.
function M.tokens(sentence)
    local out, from, to = {}, nil, nil
    for gap, w in sentence:gsub("’", "'"):gmatch("([^%a]*)(%a[%a']*)") do
        if gap:find("\1", 1, true) and not from then from = #out + 1 end
        if gap:find("\2", 1, true) and from and not to then to = #out end
        out[#out + 1] = {low = (w:lower():gsub("'+$", "")), name = w:find("^%u") ~= nil, apart = gap:gsub("[%s\1\2]", ""):gsub("\194\160", "") ~= ""}
    end
    if from and from > #out then from = nil end
    return out, from, from and math.max(from, to or #out)
end
local function set(text) local t = {}; for w in text:gmatch("%S+") do t[w] = true end; return t end
local auxiliary = {am = "be", is = "be", are = "be", was = "be", were = "be", been = "be", being = "be", has = "have", had = "have", having = "have",
    does = "do", did = "do", done = "do", doing = "do", ["i'm"] = "be", ["it's"] = "be", ["he's"] = "be", ["she's"] = "be", ["they're"] = "be", ["we're"] = "be", ["you're"] = "be"}
local function root(w) return auxiliary[w] or M.root and (M.root(w)) or w end
-- "make up my mind" is listed as "make up your mind".
local own = {my = "your", his = "your", her = "your", our = "your", their = "your", its = "your", myself = "yourself", himself = "yourself", herself = "yourself",
    itself = "yourself", themselves = "yourself", ourselves = "yourself"}
local object = set("it them him her me us you that this these those the a an my your his its our their some any all every everything something himself herself themselves myself yourself")
local follow = set("and but or to with when before after as while so for again then if because until from at in by of immediately quickly")
local noun = set("a an the his my your our its their")
-- The phrase that holds the words from..to of a sentence: {word, entry, from, to, split}.
-- Phrases from phrases.txt may have a short object in between, as in "put the lamp out".
function M.phrase(t, from, to)
    if not from then return end
    local function at(s, n)
        if s > 1 and not t[s].apart and noun[t[s - 1].low] then return end  -- "his hand in": not a verb
        for i = s + 1, s + n - 1 do if t[i].apart then return end end
        local tail = {}
        for i = s + 1, s + n - 1 do tail[#tail + 1] = own[t[i].low] or t[i].low end
        tail = table.concat(tail, " ")
        local first, base = t[s].low, root(t[s].low)
        for _, head in ipairs(base ~= first and {base, first} or {first}) do
            local name = head.." "..tail
            local e = M.find(name)[1]
            if e and (e.class == "s" or e.class == "k") then
                -- "was used to cut": not a habit.
                local after = t[s + n]
                local passive = (name == "be used to" or name == "used to" and s > 1 and auxiliary[t[s - 1].low] == "be") and after and not after.apart
                    and not after.low:find("ing$") and M.class and M.class(after.low, "to") == "v" and not object[after.low] and M.verb and M.verb(after.low)
                if not passive then return {word = name, entry = e, from = s, to = s + n - 1} end
            end
        end
    end
    for n = math.min(5, #t), math.max(2, to - from + 1), -1 do
        for s = math.max(1, to - n + 1), math.min(from, #t - n + 1) do
            local found = at(s, n)
            if found then return found end
        end
    end
    if from ~= to then return end
    local function split(verb, particle)
        if not object[t[verb + 1].low] then return end
        for i = verb + 1, particle do if t[i].apart then return end end
        for n = 2, 1, -1 do
            local after = t[particle + n]
            if t[particle + n - 1] and (not after or after.apart or follow[after.low]) then
                local tail = n == 2 and t[particle].low.." "..t[particle + 1].low or t[particle].low
                local name = root(t[verb].low).." "..tail
                local e = M.find(name)[1]
                if e and e.class == "s" then return {word = name, entry = e, from = verb, to = particle + n - 1, split = particle} end
            end
        end
    end
    for gap = 1, 3 do
        local found = t[from + gap + 1] and split(from, from + gap + 1) or from - gap - 1 >= 1 and split(from - gap - 1, from)
        if found then return found end
    end
end
-- Saved with a phrase, a sentence marks only the word that was held: mark the whole phrase.
function M.widen(sentence, word)
    if not word:find(" ", 1, true) then return sentence end
    local t, from, to = M.tokens(sentence)
    local p = M.phrase(t, from, to)
    if not p or p.word ~= word then return sentence end
    local i, out = 0, sentence:gsub("[\1\2]", "")
    return (out:gsub("%a[%a'’\128\153\226]*", function(w)
        -- Count words as M.tokens does.
        i = i + 1
        local open = i == p.from or p.split and i == p.split
        local close = i == p.to or p.split and i == p.from
        if open or close then
            local tail = w:match("[^%a]+$") or ""
            w = w:sub(1, #w - #tail)
            return (open and "\1" or "")..w..(close and "\2" or "")..tail
        end
    end))
end

-- Common words with several meanings (senses.txt), each with words that point to it.
local senses
local function loadSenses()
    senses = {}
    for line in (read(home.."/senses.txt") or ""):gmatch("[^\n]+") do
        local word, kind, vi, en, clues = line:match("^([%a']+) (%a) | (.-) | (.-) | (.*)$")
        if word then
            local s = {class = kind, kind = names[kind], vi = vi, en = en, near = {}, before = {}, after = {}}
            for c in clues:gmatch("%S+") do
                local w = c:gsub('"', "")
                -- Small words count on their own side only: "like to", but not "to like".
                if c == w then s.near[w] = true
                else
                    if c:sub(1, 1) == '"' or not common[w] then s.before[w] = true end
                    if c:sub(-1) == '"' or not common[w] then s.after[w] = true end
                end
            end
            senses[word] = senses[word] or {}
            table.insert(senses[word], s)
        end
    end
end
-- The meanings of a word, the one that fits the sentence best first.
function M.senses(word, t, at, want, sure)
    if not senses then loadSenses() end
    local list = senses[word]
    if not list then return end
    local best, top = 1, 0
    for i, s in ipairs(list) do
        local score = sure and s.class == want and 3 or 0
        if at then
            local b, a = t[at - 1], t[at + 1]
            if b and not t[at].apart and (s.before[b.low] or s.before[root(b.low)]) then score = score + 3 end
            if a and not a.apart and (s.after[a.low] or s.after[root(a.low)]) then score = score + 3 end
            for k = math.max(1, at - 8), math.min(#t, at + 8) do
                if k ~= at and (s.near[t[k].low] or s.near[root(t[k].low)]) then score = score + (math.abs(k - at) <= 4 and 2 or 1) end
            end
        end
        if score > top then best, top = i, score end
    end
    local out = {list[best]}
    for i = 1, #list - 1 do out[#out + 1] = list[(best + i - 1) % #list + 1] end
    return out
end

-- Is this a word we can explain? Names of people and places are not.
function M.known(word)
    for _, v in ipairs(M.forms(word)) do if M.find(v)[1] then return true end end
    return false
end

-- n, v, a or r (adverb) from a Vietnamese or English part of speech.
local function class(kind)
    return kind:find("phó từ", 1, true) and "r" or kind:find("động từ", 1, true) and "v" or kind:find("danh từ", 1, true) and "n"
        or kind:find("tính từ", 1, true) and "a" or kind:find("^adv") and "r" or kind:find("^v") and "v" or kind:find("^n") and "n" or kind:find("^ad?j?%.") and "a" or nil
end
-- "@word /ipa/", "* part of speech", "- meaning", "! idiom"; later "@" blocks are jargon.
-- The part of speech in `want` comes first. Also returns the class of the first meaning.
function M.parseVietnamese(text, want)
    local ipa, groups, heads, idiom = "", {}, 0, false
    for line in (text or ""):gmatch("[^\n]+") do
        local mark = line:sub(1, 1)
        if mark == "@" then
            heads = heads + 1
            if heads > 1 then break end
            ipa = line:match("(/.+/)") or ""
        elseif mark == "!" then idiom = true
        elseif mark == "*" then
            local kind = trim((line:sub(2):gsub("%b()", "")))
            kind, idiom = kind:match("^.-từ") or kind, false
            groups[#groups + 1] = {kind = kind, class = class(kind), place = #groups}
        elseif mark == "-" and not idiom then
            if #groups == 0 then groups[1] = {kind = "", place = 0} end
            local g = groups[#groups]
            local value = trim(line:sub(2):gsub("%b()", ""):gsub("%b<>", ""):gsub("%s+", " "):gsub(" ,", ","))
            local first, second = value:match("^([^;]+);%s*([^;]+)")
            if first then value = trim(first)..", "..trim(second) end
            if value ~= "" and not value:find("/$") and #g < 2 then g[#g + 1] = value end
        end
    end
    for i = #groups, 1, -1 do if #groups[i] == 0 then table.remove(groups, i) end end
    table.sort(groups, function(a, b)
        local x, y = want and a.class == want, want and b.class == want
        if x ~= y then return x end
        return a.place < b.place
    end)
    local meanings, names = {}, {}
    for i = 1, math.min(2, #groups) do
        local g = groups[i]
        meanings[i] = i == 1 and table.concat(g, "; ") or g[1]
        if g.kind ~= "" and g.kind ~= names[#names] then names[#names + 1] = g.kind end
    end
    return ipa, table.concat(names, " / "), clip(table.concat(meanings, " / "), 190), groups[1] and groups[1].class
end
-- First usable sense of an English HTML entry, if possible with the same part of speech.
function M.parseEnglish(html, word, want)
    local kind, other
    for p in (html or ""):gsub("\n", " "):gmatch("<p>(.-)</p>") do
        local head = p:match('^<b style="color: #00b">.-<i style="color: #a00">(.-)</i>')
        if head then kind = class(head) end
        if not p:find("Obs.", 1, true) and not p:find('^%s*<i style="color: #33f">') then
            p = p:gsub('<b style="color: #00b">.-</b>', ""):gsub('<i style="color: #a00">.-</i>', "")
                :gsub("<small>.-</small>", ""):gsub("<i>%(.-%)</i>", ""):gsub("<b>%d+%.</b>", "")
                :gsub("<[^>]*>", ""):gsub("%b[]", ""):gsub("&amp;", "&"):gsub("&[lg]t;", ""):gsub("&%w+;", " ")
                :gsub("%s+", " "):gsub("^[%s,.;:&]+", ""):gsub("^pl%. .-%s%.%s*", ""):gsub("^%b()%s*", ""):gsub("%s*“.-”%s*$", "")
            p = trim(p:gsub("[;,:] as,.*$", ""):gsub("%s%-%-.*$", ""))
            if #p > 11 and not p:find("^See ") and not p:find("^Same as") and not p:find("^from ") and not p:lower():find("^%a+ "..(word or "%z"):lower():gsub("%p", "%%%0")) then
                if not want or not kind or kind == want then return clip(p, 150), true end
                other = other or clip(p, 150)
            end
        end
    end
    return other or "", false
end
-- The first sentences of an etymology entry.
function M.parseOrigin(html)
    local text = (html or ""):gsub("<dt>.-</dt>", ""):gsub("<[^>]*>", ""):gsub("&amp;", "&"):gsub("&[lg]t;", ""):gsub("&%w+;", " "):gsub("%s+", " ")
    text = text:gsub("Related:.*$", ""):gsub("^ ", ""):gsub(" $", "")
    return clip(text, 210)
end
-- The sentence around a word; \1 and \2 mark the word itself.
function M.sentence(before, word, after)
    before, after, word = clean(before), clean(after), clean(word):gsub("^ ", ""):gsub(" $", "")
    -- A selection can carry punctuation: keep it, but outside the bold word.
    local core, tail = word:match("^([^%s%.,;:!%?\"]+)([%.,;:!%?\"].*)$")
    if core then
        local ending = tail:match("^[^.!?]*[.!?]+")
        word, after = core, ending and ending.." " or tail..(tail:find("“$") and "" or " ")..after
    end
    if before == "" and after == " " or before..after == "" then return "" end
    local start = before:match("^.*[.!?][\"'”’)]*%s+(.-)$")
    local stop = after:match("^(.-[.!?][\"'”’)]*)%s") or after:match("^(.-[.!?][\"'”’)]*)$")
    local function glue(a, b, c)
        if a ~= "" and not a:find("[%s(%-\"'“‘—]$") then a = a.." " end
        if c ~= "" and not c:find("^[%s%p]") and not c:find("^[”’…—]") then c = " "..c end
        return a.."\1"..b.."\2"..c
    end
    -- A no-break space keeps "…" on the line of the word next to it.
    return glue(start or (before ~= "" and "…\194\160"..trim(before) or ""), word, stop or (after ~= "" and after:gsub("%s+$", "").."\194\160…" or ""))
end

local function base(word)
    local out, w = {}, word:lower()
    local function add(v) if #v > 1 and v ~= word then out[#out + 1] = v end end
    add(w)
    for _, rule in ipairs{{"ies$", "y"}, {"ied$", "y"}, {"es$", ""}, {"s$", ""}, {"ed$", ""}, {"ed$", "e"},
        {"ing$", ""}, {"ing$", "e"}, {"ly$", ""}} do
        local v, n = w:gsub(rule[1], rule[2])
        if n > 0 then add(v); if v:find("(%a)%1$") then add(v:sub(1, -2)) end end
    end
    return out
end
-- Exact lookups in KOReader's dictionaries: one process for any number of words.
function M.lookup(words, wants)
    local found = {}
    if #words == 0 then return found end
    local function quote(s) return "'"..s:gsub("'", "'\\''").."'" end
    local cmd = {"./sdcv --utf8-input --utf8-output -nj -e --data-dir", quote(os.getenv("STARDICT_DATA_DIR") or "data/dict"), "--"}
    for _, w in ipairs(words) do cmd[#cmd + 1] = quote(w) end
    local pipe = io.popen(table.concat(cmd, " ").." 2>/dev/null", "r")
    if not pipe then return found end
    local i, json = 0, require("json")
    for line in pipe:lines() do
        i = i + 1
        local ok, results = pcall(json.decode, line)
        if ok and type(results) == "table" and words[i] then
            local e = {ipa = "", kind = "", vi = "", en = "", origin = ""}
            local want = wants and wants[i]
            for _, r in ipairs(results) do
                local text = tostring(r.definition or "")
                if e.vi == "" and text:find("^%s*@") then
                    local first
                    e.ipa, e.kind, e.vi, first = M.parseVietnamese(text, want)
                    want = first or want
                end
            end
            local matched
            for _, r in ipairs(results) do
                local text = tostring(r.definition or "")
                if text:find("^%s*@") then
                elseif tostring(r.dict):find("Etymology", 1, true) then if e.origin == "" then e.origin = M.parseOrigin(text) end
                elseif tostring(r.dict):find("Dictionary of English", 1, true) and not matched then
                    local en, same = M.parseEnglish(text, r.word, want)
                    if en ~= "" and (same or e.en == "") then e.en, matched = en, same end
                end
            end
            if e.vi ~= "" or e.en ~= "" or e.origin ~= "" then found[words[i]] = e end
        end
    end
    pipe:close()
    return found
end
-- Forms to try, best first. M.root (set with the hints) also knows irregular forms:
-- "tried" is a form of "try" before it is an adjective.
function M.forms(word)
    local out, seen = {}, {}
    local function add(v) if v and not seen[v] then seen[v] = true; out[#out + 1] = v end end
    local root, verb
    if M.root then root, verb = M.root(word:lower()) end
    if verb then add(root) end
    add(word)
    add(word:lower())
    add(root)
    if not root then for _, v in ipairs(base(word)) do add(v) end end
    return out
end
-- One entry per word. InkLeaf's dictionary comes first; the installed ones add the origin
-- and whatever is missing. The sentences, with the word between \1 and \2, help to pick
-- between noun and verb.
function M.describe(words, sentences, quick)
    local tries, wants, out, class = {}, {}, {}, {}
    for i, w in ipairs(words) do
        local t, from, to = M.tokens(sentences and sentences[i] or "")
        local before = from and from > 1 and not t[from].apart and t[from - 1].low
        local after = from and t[to + 1] and not t[to + 1].apart and t[to + 1].low
        local want = M.class and M.class(w:lower(), before, after)
        local e = {ipa = "", kind = "", vi = "", en = "", origin = "", level = "", form = w}
        for _, v in ipairs(M.forms(w)) do
            local list = not e.list and M.find(v) or {}
            if not w:find(" ", 1, true) or not e.list and not list[1] then  -- a phrase has no origin to look for
                tries[#tries + 1] = v
                wants[#tries] = want
            end
            if list[1] then
                local best = list[1]
                for k = #list, 1, -1 do if list[k].class == want then best = list[k] end end
                e.ipa, e.kind, e.vi, e.level, e.list, e.en, e.form = best.ipa, best.kind, best.vi, best.level, best.list, best.list[1] or "", v
                class[w] = {want = best.class, other = list}
            end
        end
        -- "left" and "saw" have their own meanings; otherwise those of the dictionary form.
        local low, sure = w:lower(), nil
        local key = M.senses(low) and low or M.senses(e.form) and e.form
        if key then
            if M.class then want, sure = M.class(low, before, after, key == low) end
            local list = M.senses(key, t, from, want, sure)
            if key ~= e.form then
                local f = M.find(key)[1]
                if f then e.ipa, e.level, e.form = f.ipa, f.level, key end
            end
            e.senses, e.list = {}, {}
            for k, s in ipairs(list) do e.senses[k], e.list[k] = {kind = s.kind, vi = s.vi, en = s.en}, s.en end
            e.kind, e.vi, e.en = list[1].kind, list[1].vi, list[1].en
        end
        out[w] = e
    end
    local found, more = quick and {} or M.lookup(tries, wants), {}  -- quick: only our own dictionary
    for _, w in ipairs(words) do
        local e = out[w]
        local ours = e.list ~= nil
        for _, v in ipairs(M.forms(w)) do
            local f = found[v]
            if f and e.vi == "" and f.vi ~= "" then
                e.vi = trim(f.vi:match("^[^;/]+") or f.vi)
                if not ours then e.ipa, e.kind, e.form = f.ipa, f.kind, v end
            end
            if f and e.en == "" then e.en = f.en end
            if f and e.origin == "" then e.origin = f.origin end
        end
        for _, o in ipairs(class[w] and class[w].other or {}) do if e.vi == "" then e.vi = o.vi end end
        if not e.list or not e.list[1] then e.list = e.en ~= "" and {e.en} or {} end
        -- "see mustache": show that entry instead.
        local other = #e.origin < 60 and e.origin:match("^see (%a+)")
        if other then more[#more + 1] = other; e.see = #more end
    end
    if #more > 0 then
        found = M.lookup(more)
        for _, e in pairs(out) do
            local f = e.see and found[more[e.see]]
            if f and f.origin ~= "" then e.origin = clip(more[e.see]..": "..f.origin, 210) end
            e.see = nil
        end
    end
    return out
end
local function meanings(list)
    local path, json = home.."/cache/meanings11.json", require("json")
    local ok, known = pcall(json.decode, read(path) or "")
    if not ok or type(known) ~= "table" then known = {} end
    local missing, sentences = {}, {}
    for _, c in ipairs(list) do
        if not known[c.word] or not known[c.word].origin then
            missing[#missing + 1] = c.word
            sentences[#missing] = c.sentence
        end
    end
    if #missing == 0 then return known end
    for w, e in pairs(M.describe(missing, sentences)) do known[w] = e end
    os.remove(home.."/cache/meanings.json")  -- before version 0.11
    local good, data = pcall(json.encode, known)
    if good then pcall(write, path, data) end
    return known
end

-- A meaning chosen by hand: word and meaning per line, the last one counts. The native
-- screen adds lines too.
local function choices()
    local out = {}
    for word, vi in (read(home.."/choices.tsv") or ""):gmatch("([^\t\n]+)\t([^\t\n]+)\n") do out[word] = vi end
    return out
end
function M.choose(word, vi)
    local f = io.open(home.."/choices.tsv", "ab")
    if not f then return end
    f:write(word, "\t", vi, "\n")
    f:close()
end
function M.use(c, vi)
    for _, s in ipairs(c.senses or {}) do
        if s.vi == vi then c.vi, c.en, c.kind = s.vi, s.en, s.kind; return true end
    end
end
-- The next meanings after the one in use, at most three.
function M.others(c, most)
    local list, at, out, seen = c.senses or {}, 0, {}, {[c.vi] = true}
    for i, s in ipairs(list) do if s.vi == c.vi then at = i end end
    for i = 1, #list do
        local s = list[(at + i - 1) % #list + 1]
        if #out < (most or 3) and not seen[s.vi] then seen[s.vi] = true; out[#out + 1] = s end  -- noun and adjective can share one
    end
    return out
end

local function open() return require("lua-ljsqlite3/init").open(database) end
local function exists(path) local f = io.open(path, "rb"); if f then f:close() end; return f ~= nil end

-- Write finished reviews into KOReader's database. Repeating this is harmless.
local function sync(db)
    local text = read(reviewsFile)
    if not text then return end
    local touched = {}
    local get = db:prepare("SELECT streak_count, review_count, ifnull(review_time,0) FROM vocabulary WHERE word=?")
    for word, kind, time in text:gmatch("([^\t\n]+)\t(%a+)\t(%d+)\n") do
        local c = touched[word]
        if not c then
            local row = get:reset():bind(word):step()
            if row then
                c = {streak = tonumber(row[1]), reviews = tonumber(row[2]), before = tonumber(row[3])}
                touched[word] = c
            end
        end
        if c and tonumber(time) > c.before then
            if kind == "remove" then c.gone = true else c.gone = nil; M.apply(c, kind, tonumber(time)) end
        end
    end
    get:close()
    db:exec("BEGIN")
    local set = db:prepare("UPDATE vocabulary SET streak_count=?, review_count=?, review_time=?, due_time=? WHERE word=?")
    local drop = db:prepare("DELETE FROM vocabulary WHERE word=?")
    for word, c in pairs(touched) do
        if c.gone then drop:reset():bind(word):step()
        elseif c.due then set:reset():bind(c.streak, c.reviews, c.last, c.due, word):step() end
    end
    set:close()
    drop:close()
    db:exec("COMMIT")
    os.remove(reviewsFile)
end

-- Reload everything from the database and save cards.tsv for the native screen.
function M.refresh()
    if not exists(database) then return end
    local db = open()
    local ok, err = pcall(function()
        sync(db)
        local r, n = db:exec([[SELECT word, due_time, streak_count, review_count, ifnull(review_time,0),
            ifnull(name,''), ifnull(highlight,word), ifnull(prev_context,''), ifnull(next_context,'')
            FROM vocabulary LEFT JOIN title ON title_id=title.id ORDER BY due_time, word]])
        M.cards = {}
        for i = 1, tonumber(n) or 0 do
            M.cards[i] = {word = r[1][i], due = tonumber(r[2][i]), streak = tonumber(r[3][i]), reviews = tonumber(r[4][i]),
                last = tonumber(r[5][i]), book = clean(r[6][i]), sentence = M.widen(M.sentence(r[8][i], r[7][i], r[9][i]), r[1][i])}
        end
    end)
    db:close()
    assert(ok, err)
    local known, chosen, lines = meanings(M.cards), choices(), {}
    for _, c in ipairs(M.cards) do
        local e = known[c.word]
        local function kind(k) return clean(k..(k ~= "" and (e.level or "") ~= "" and "    " or "")..(e.level or "")) end
        c.ipa, c.kind, c.vi, c.en, c.origin = clean(e.ipa), kind(e.kind), clean(e.vi), clean(e.en), clean(e.origin)
        c.senses = {}
        local all = {}
        for i, s in ipairs(e.senses or {}) do
            c.senses[i] = {kind = kind(s.kind), vi = s.vi, en = s.en}
            all[i] = c.senses[i].kind.."|"..s.vi.."|"..s.en
        end
        if chosen[c.word] then M.use(c, chosen[c.word]) end
        lines[#lines + 1] = table.concat({clean(c.word), c.due, c.streak, c.reviews, c.last, c.book, c.ipa, c.kind, c.vi, c.en, c.sentence, c.origin, table.concat(all, "|")}, "\t")
    end
    write(cardsFile, table.concat(lines, "\n").."\n")
end
function M.hasCards() return exists(cardsFile) end

-- First start: bring over words saved in standard KOReader, from a copy.
function M.import(source)
    if not exists(source) then return 0 end
    local copy = home.."/cache/import.sqlite3"
    write(copy, read(source))
    local db = open()
    local ok, n = pcall(function()
        db:exec([[CREATE TABLE IF NOT EXISTS vocabulary (word TEXT NOT NULL UNIQUE, title_id INTEGER, create_time INTEGER NOT NULL,
            review_time INTEGER, due_time INTEGER NOT NULL, review_count INTEGER NOT NULL DEFAULT 0, prev_context TEXT,
            next_context TEXT, streak_count INTEGER NOT NULL DEFAULT 0, highlight TEXT, PRIMARY KEY(word));
            CREATE TABLE IF NOT EXISTS title (id INTEGER NOT NULL UNIQUE, name TEXT UNIQUE, filter INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(id));]])
        if tonumber(db:rowexec("PRAGMA user_version")) == 0 then db:exec("PRAGMA user_version=20240905") end
        db:exec("ATTACH '"..copy:gsub("'", "''").."' AS old")
        db:exec([[BEGIN; INSERT OR IGNORE INTO title(name) SELECT name FROM old.title;
            INSERT OR IGNORE INTO vocabulary(word,title_id,create_time,review_time,due_time,review_count,prev_context,next_context,streak_count,highlight)
            SELECT word,(SELECT t.id FROM title t JOIN old.title o ON o.name=t.name WHERE o.id=v.title_id),create_time,review_time,
            due_time,review_count,prev_context,next_context,streak_count,highlight FROM old.vocabulary v; COMMIT;]])
        local remove = db:prepare("DELETE FROM vocabulary WHERE word=? AND review_count=0")
        for w in pairs(common) do remove:reset():bind(w):step() end
        remove:close()
        return tonumber(db:rowexec("SELECT count(*) FROM vocabulary"))
    end)
    db:close()
    os.remove(copy)
    assert(ok, n)
    return n
end

local function change(action)
    if not exists(database) then return false end
    local db = open()
    local ok, result = pcall(function()
        sync(db)  -- a word removed on the native screen may have just come back
        return action(db)
    end)
    db:close()
    if not ok then print("InkLeaf words:", result) end
    return ok and result
end
local function has(db, word)
    local find = db:prepare("SELECT 1 FROM vocabulary WHERE word=?")
    local row = find:bind(word):step()
    find:close()
    return row ~= nil
end
-- Saved words: word -> times remembered in a row.
function M.words()
    local out = {}
    change(function(db)
        local r, n = db:exec("SELECT word, streak_count FROM vocabulary")
        for i = 1, tonumber(n) or 0 do out[r[1][i]] = tonumber(r[2][i]) end
        return true
    end)
    return out
end
function M.savedFrom(title)
    return change(function(db)
        local find = db:prepare("SELECT count(*) FROM vocabulary JOIN title ON title_id=title.id WHERE name=?")
        local row = find:bind(title):step()
        local n = row and tonumber(row[1]) or 0
        find:close()
        return n
    end) or 0
end
-- Save words chosen from a chapter: {word=, sentence= with the word between \1 and \2}.
function M.add(list, title)
    return change(function(db)
        local now = os.time()
        db:exec("BEGIN")
        local name = db:prepare("INSERT OR IGNORE INTO title(name) VALUES(?)")
        name:bind(title):step()
        name:close()
        local put = db:prepare([[INSERT OR IGNORE INTO vocabulary(word,title_id,create_time,due_time,prev_context,next_context,highlight)
            VALUES(?,(SELECT id FROM title WHERE name=?),?,?,?,?,?)]])
        for _, e in ipairs(list) do
            local before, form, after = e.sentence:match("^([^\1]*)\1([^\2]*)\2(.*)$")
            -- The full stop in front says that the sentence starts here.
            put:reset():bind(e.word, title, now, now + M.interval(0), before and ". "..before or "", after or "", form or e.word):step()
        end
        put:close()
        db:exec("COMMIT")
        return true
    end)
end
function M.has(word) return change(function(db) return has(db, word) end) end
function M.remove(word)
    return change(function(db)
        local drop = db:prepare("DELETE FROM vocabulary WHERE word=?")
        drop:bind(word):step()
        drop:close()
        return true
    end)
end
-- Looking a saved word up again means it was forgotten. True if it was saved.
function M.seenAgain(word)
    return change(function(db)
        if not has(db, word) then return false end
        local set = db:prepare("UPDATE vocabulary SET streak_count=0, due_time=? WHERE word=?")
        set:bind(os.time() + M.interval(0), word):step()
        set:close()
        return true
    end)
end

-- Seconds spent on reviews and words looked up, per day. The log is shortened on load.
function M.loadStudy()
    local days, order, lines = {}, {}, 0
    for date, seconds, lookups in (read(studyFile) or ""):gmatch("(%d+%-%d+%-%d+)\t(%d+)\t(%d+)\n") do
        if not days[date] then days[date] = {seconds = 0, lookups = 0}; order[#order + 1] = date end
        days[date].seconds, days[date].lookups = days[date].seconds + tonumber(seconds), days[date].lookups + tonumber(lookups)
        lines = lines + 1
    end
    M.study = days
    if lines > #order + 50 then
        local out = {}
        for _, d in ipairs(order) do out[#out + 1] = d.."\t"..days[d].seconds.."\t"..days[d].lookups.."\n" end
        pcall(write, studyFile, table.concat(out))
    end
    return days
end
function M.log(seconds, lookups)
    local f = io.open(studyFile, "ab")
    if not f then return end
    local date = os.date("%Y-%m-%d")
    f:write(date, "\t", seconds, "\t", lookups, "\n")
    f:close()
    if M.study then
        local d = M.study[date] or {seconds = 0, lookups = 0}
        M.study[date] = {seconds = d.seconds + seconds, lookups = d.lookups + lookups}
    end
end

function M.list(kind, now)
    local out = {}
    for _, c in ipairs(M.cards) do
        if kind == 0 and c.due <= now or kind == 1 and c.streak < LEARNED or kind == 2 and c.streak >= LEARNED or kind == 3 and c.word:find(" ", 1, true) then out[#out + 1] = c end
    end
    table.sort(out, function(a, b)
        if kind == 0 and a.due ~= b.due then return a.due < b.due end
        return a.word < b.word
    end)
    return out
end
function M.start(now, cards)
    local due = cards or M.list(0, now)
    local s = {queue = {}, done = 0, missed = {}, misses = 0, mark = os.time()}
    for i = 1, math.min(cards and #cards or SESSION, #due) do s.queue[i] = due[i] end
    s.total, s.early = #s.queue, {}
    for _, c in ipairs(s.queue) do s.early[c] = c.due > now or nil end
    return s
end
function M.review(card, kind)
    local now = os.time()
    local f = assert(io.open(reviewsFile, "ab"))
    f:write(card.word, "\t", kind, "\t", now, "\n")
    f:close()
    if kind == "remove" then
        for i, c in ipairs(M.cards) do if c == card then table.remove(M.cards, i); break end end
    else M.apply(card, kind, now) end
end
function M.answer(s, kind)
    local card = table.remove(s.queue, 1)
    -- Practised before it is due: a right answer does not move it further away.
    if kind == "forgot" then s.early[card] = nil end
    if not s.early[card] then M.review(card, kind) end
    local now = os.time()
    local seconds = math.max(0, math.min(60, now - s.mark))  -- long pauses are not study time
    s.mark = now
    if seconds > 0 then M.log(seconds, 0) end
    if kind == "forgot" then
        if not s.missed[card] then s.missed[card] = true; s.misses = s.misses + 1 end
        s.queue[#s.queue + 1] = card
    else s.done = s.done + 1 end
end
-- How to practise: 0 cards, then typing for words remembered twice; 1 cards; 2 typing.
function M.practice() return tonumber((read(home.."/practice") or ""):match("^[012]")) or 0 end
function M.setPractice(n) pcall(write, home.."/practice", n.."\n") end
-- The form of the word that stands in its sentence.
function M.form(card) return card.sentence:match("\1([^\2]*)\2") or card.word end
function M.types(card, practice)
    return practice ~= 1 and (practice == 2 or card.streak >= TYPED) and card.vi..card.en ~= "" and #M.form(card) < 20
        and M.form(card):find("^%a[%a ]*$") ~= nil and select(2, card.sentence:gsub("\1", "")) < 2
end
function M.right(card, text)
    text = text:lower():gsub("^ +", ""):gsub(" +$", ""):gsub(" +", " ")
    return text == M.form(card):lower() or text == card.word:lower()
end
-- Hide the answer where a definition uses it.
function M.mask(text, card)
    local function stem(w) w = w:lower():match("^[^ ]*"); return #w > 3 and w:sub(1, -2) or w end
    local a, b = stem(card.word), stem(M.form(card))
    return (text:gsub("%a+", function(w)
        local low = w:lower()
        if low:sub(1, #a) == a or low:sub(1, #b) == b then return "____" end
    end))
end
function M.gap(card, text, result)
    local shown = result ~= 0 and M.form(card) or text == "" and "______" or text.."_"
    if not card.sentence:find("\1", 1, true) then return "\1"..shown.."\2" end
    return (card.sentence:gsub("\1[^\2]*\2", function() return "\1"..shown.."\2" end))
end
function M.again(card, s)
    return M.span(s.early[card] and math.max(60, card.due - os.time()) or M.interval(card.streak + 1))
end
function M.span(seconds)
    if seconds < 3600 then return math.max(1, math.ceil(seconds/60)).." min"
    elseif seconds < 86400 then return math.ceil(seconds/3600).." h"
    else local d = math.ceil(seconds/86400); return d..(d == 1 and " day" or " days") end
end
return M
