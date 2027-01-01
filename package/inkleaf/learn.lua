-- Saved words. KOReader's vocabulary database is the source of truth. This file
-- turns it into cards.tsv, which the native home screen also reads, and applies
-- reviews.tsv, which both screens append to. Intervals match KOReader's.
local M = {cards = {}}
local home = os.getenv("KO_HOME")
local cardsFile, reviewsFile = home.."/cards.tsv", home.."/reviews.tsv"
local database = home.."/settings/vocabulary_builder.sqlite3"
local LEARNED, KNOWN, SESSION = 6, 8, 10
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

-- "@word /ipa/", "* part of speech", "- meaning"; later "@" blocks are jargon.
function M.parseVietnamese(text)
    local ipa, kinds, groups, heads = "", {}, {}, 0
    for line in (text or ""):gmatch("[^\n]+") do
        local mark = line:sub(1, 1)
        if mark == "@" then
            heads = heads + 1
            if heads > 1 then break end
            ipa = line:match("(/.+/)") or ""
        elseif mark == "*" then
            local kind = trim((line:sub(2):gsub("%b()", "")))
            kinds[#kinds + 1], groups[#groups + 1] = kind:match("^.-từ") or kind, {}
        elseif mark == "-" then
            if #groups == 0 then kinds[1], groups[1] = "", {} end
            local g = groups[#groups]
            local value = trim(line:sub(2):gsub("%b()", ""):gsub("%b<>", ""):gsub("%s+", " "):gsub(" ,", ","))
            local first, second = value:match("^([^;]+);%s*([^;]+)")
            if first then value = trim(first)..", "..trim(second) end
            if value ~= "" and #g < (#groups == 1 and 2 or 1) then g[#g + 1] = value end
        end
    end
    local meanings, names = {}, {}
    for i, g in ipairs(groups) do
        if #g > 0 and #meanings < 2 then
            meanings[#meanings + 1] = table.concat(g, "; ")
            if kinds[i] ~= "" then names[#names + 1] = kinds[i] end
        end
    end
    return ipa, table.concat(names, " / "), clip(table.concat(meanings, " / "), 190)
end
-- First usable sense of an English HTML entry.
function M.parseEnglish(html, word)
    for p in (html or ""):gsub("\n", " "):gmatch("<p>(.-)</p>") do
        if not p:find("Obs.", 1, true) and not p:find('^%s*<i style="color: #33f">') then
            p = p:gsub('<b style="color: #00b">.-</b>', ""):gsub('<i style="color: #a00">.-</i>', "")
                :gsub("<small>.-</small>", ""):gsub("<i>%(.-%)</i>", ""):gsub("<b>%d+%.</b>", "")
                :gsub("<[^>]*>", ""):gsub("%b[]", ""):gsub("&amp;", "&"):gsub("&[lg]t;", ""):gsub("&%w+;", " ")
                :gsub("%s+", " "):gsub("^[%s,.;:&]+", ""):gsub("^pl%. .-%s%.%s*", ""):gsub("^%b()%s*", ""):gsub("%s*“.-”%s*$", "")
            p = trim(p:gsub("[;,:] as,.*$", ""):gsub("%s%-%-.*$", ""))
            if #p > 11 and not p:find("^See ") and not p:find("^Same as") and not p:find("^from ") and not p:lower():find("^%a+ "..(word or "%z"):lower():gsub("%p", "%%%0")) then return clip(p, 150) end
        end
    end
    return ""
end
-- The sentence around a word; \1 and \2 mark the word itself.
function M.sentence(before, word, after)
    before, after = clean(before), clean(after)
    if before == "" and after == " " or before..after == "" then return "" end
    local start = before:match("^.*[.!?][\"'”’)]*%s+(.-)$")
    local stop = after:match("^(.-[.!?][\"'”’)]*)%s") or after:match("^(.-[.!?][\"'”’)]*)$")
    local function glue(a, b, c)
        if a ~= "" and not a:find("[%s(%-\"'“‘—]$") then a = a.." " end
        if c ~= "" and not c:find("^[%s%p]") and not c:find("^[”’…—]") then c = " "..c end
        return a.."\1"..b.."\2"..c
    end
    return glue(start or (before ~= "" and "… "..trim(before) or ""), clean(word), stop or (after ~= "" and after:gsub("%s+$", "").." …" or ""))
end

local function base(word)
    local out, w = {}, word:lower()
    local function add(v) if #v > 1 and v ~= word then out[#out + 1] = v end end
    add(w)
    for _, rule in ipairs{{"ies$", "y"}, {"ied$", "y"}, {"es$", ""}, {"s$", ""}, {"ed$", ""}, {"ed$", "e"},
        {"ing$", ""}, {"ing$", "e"}, {"er$", ""}, {"er$", "e"}, {"est$", ""}, {"ly$", ""}} do
        local v, n = w:gsub(rule[1], rule[2])
        if n > 0 then add(v); if v:find("(%a)%1$") then add(v:sub(1, -2)) end end
    end
    return out
end
-- Exact lookups in KOReader's dictionaries: one process for any number of words.
local function lookup(words)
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
            local e = {ipa = "", kind = "", vi = "", en = ""}
            for _, r in ipairs(results) do
                local text = tostring(r.definition or "")
                if text:find("^%s*@") then
                    if e.vi == "" then e.ipa, e.kind, e.vi = M.parseVietnamese(text) end
                elseif tostring(r.dict):find("Dictionary of English", 1, true) and e.en == "" then e.en = M.parseEnglish(text, r.word) end
            end
            if e.vi ~= "" or e.en ~= "" then found[words[i]] = e end
        end
    end
    pipe:close()
    return found
end
local function meanings(list)
    local path, json = home.."/cache/words.json", require("json")
    local ok, known = pcall(json.decode, read(path) or "")
    if not ok or type(known) ~= "table" then known = {} end
    local missing, tries, owner = {}, {}, {}
    for _, c in ipairs(list) do if not known[c.word] then missing[#missing + 1] = c.word end end
    if #missing == 0 then return known end
    local found = lookup(missing)
    for _, w in ipairs(missing) do
        if not found[w] then for _, v in ipairs(base(w)) do tries[#tries + 1] = v; owner[#tries] = w end end
    end
    local more = lookup(tries)
    for i, v in ipairs(tries) do found[owner[i]] = found[owner[i]] or more[v] end
    for _, w in ipairs(missing) do known[w] = found[w] or {ipa = "", kind = "", vi = "", en = ""} end
    local good, data = pcall(json.encode, known)
    if good then pcall(write, path, data) end
    return known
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
        if c and tonumber(time) > c.before then M.apply(c, kind, tonumber(time)) end
    end
    get:close()
    db:exec("BEGIN")
    local set = db:prepare("UPDATE vocabulary SET streak_count=?, review_count=?, review_time=?, due_time=? WHERE word=?")
    for word, c in pairs(touched) do
        if c.due then set:reset():bind(c.streak, c.reviews, c.last, c.due, word):step() end
    end
    set:close()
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
                last = tonumber(r[5][i]), book = clean(r[6][i]), sentence = M.sentence(r[8][i], r[7][i], r[9][i])}
        end
    end)
    db:close()
    assert(ok, err)
    local known, lines = meanings(M.cards), {}
    for _, c in ipairs(M.cards) do
        local e = known[c.word]
        c.ipa, c.kind, c.vi, c.en = clean(e.ipa), clean(e.kind), clean(e.vi), clean(e.en)
        lines[#lines + 1] = table.concat({clean(c.word), c.due, c.streak, c.reviews, c.last, c.book, c.ipa, c.kind, c.vi, c.en, c.sentence}, "\t")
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

-- Looking a saved word up again means it was forgotten. True if it was saved.
function M.seenAgain(word)
    if not exists(database) then return false end
    local db = open()
    local ok, found = pcall(function()
        local find = db:prepare("SELECT 1 FROM vocabulary WHERE word=?")
        local row = find:bind(word):step()
        find:close()
        if row then
            local set = db:prepare("UPDATE vocabulary SET streak_count=0, due_time=? WHERE word=?")
            set:bind(os.time() + M.interval(0), word):step()
            set:close()
        end
        return row ~= nil
    end)
    db:close()
    return ok and found
end

function M.list(kind, now)
    local out = {}
    for _, c in ipairs(M.cards) do
        if kind == 0 and c.due <= now or kind == 1 and c.streak < LEARNED or kind == 2 and c.streak >= LEARNED then out[#out + 1] = c end
    end
    table.sort(out, function(a, b)
        if kind == 0 and a.due ~= b.due then return a.due < b.due end
        return a.word < b.word
    end)
    return out
end
function M.start(now)
    local due = M.list(0, now)
    local s = {queue = {}, done = 0, missed = {}, misses = 0}
    for i = 1, math.min(SESSION, #due) do s.queue[i] = due[i] end
    s.total = #s.queue
    return s
end
function M.review(card, kind)
    local now = os.time()
    local f = assert(io.open(reviewsFile, "ab"))
    f:write(card.word, "\t", kind, "\t", now, "\n")
    f:close()
    M.apply(card, kind, now)
end
function M.answer(s, kind)
    local card = table.remove(s.queue, 1)
    M.review(card, kind)
    if kind == "forgot" then
        if not s.missed[card] then s.missed[card] = true; s.misses = s.misses + 1 end
        s.queue[#s.queue + 1] = card
    else s.done = s.done + 1 end
end
function M.span(seconds)
    if seconds < 3600 then return math.max(1, math.ceil(seconds/60)).." min"
    elseif seconds < 86400 then return math.ceil(seconds/3600).." h"
    else local d = math.ceil(seconds/86400); return d..(d == 1 and " day" or " days") end
end
return M
