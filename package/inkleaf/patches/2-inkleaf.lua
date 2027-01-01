local home = os.getenv("KO_HOME")
if not home or home ~= require("datastorage"):getDataDir() then return end
local ffi, band = require("ffi"), require("bit").band
local function read(path)
    local f = io.open(path,"rb")
    if not f then return end
    local data = f:read("*a")
    f:close()
    return data
end
local layout,learn,library = dofile(home.."/shelf.lua"),dofile(home.."/learn.lua"),dofile(home.."/library.lua")
local FM = require("apps/filemanager/filemanager")
local UI = require("ui/uimanager")
local Device = require("device")
local BB = require("ffi/blitbuffer")
local Font = require("ui/font")
local Text = require("ui/widget/textwidget")
local Geom = require("ui/geometry")
local Range = require("ui/gesturerange")
local lfs = require("libs/libkoreader-lfs")
local S = G_reader_settings
local Shelf = require("ui/widget/container/inputcontainer"):extend{covers_fullscreen=true}
local normal, active = FM.showFiles, nil
local tab, sort, page = 0,0,1
local shelf, query, shelves = "","",{""}
local view, list, word, session, confirm = 0,1,nil,nil,false
local typed, result, digits = "",0,false
local books, byPath = {},{}
local dict = (os.getenv("STARDICT_DATA_DIR") or "data/dict").."/English-Vietnamese dictionary/en_vi.ifo"
local function available() return lfs.attributes(dict,"mode")=="file" end
local function prefer(enable)
    local order = S:readSetting("dicts_order",{})
    order[dict] = enable and 0 or nil
    S:saveSetting("dicts_order",order)
    if enable then
        local disabled = S:readSetting("dicts_disabled",{})
        disabled[dict]=nil
        S:saveSetting("dicts_disabled",disabled)
    end
end
local function vocabulary()
    return S:readSetting("vocabulary_builder",{enabled=false,with_context=true})
end
local function englishFirst() return S:readSetting("inkleaf_english_first")==true end
-- Learning setup, once: Vietnamese first, save looked-up words, bring over old ones.
if not S:readSetting("inkleaf_learning") then
    local v=vocabulary()
    v.enabled=true
    S:saveSetting("vocabulary_builder",v)
    if available() then prefer(true) end
    local ok,n=pcall(learn.import,"settings/vocabulary_builder.sqlite3")
    print("InkLeaf words imported:",n)
    if ok then S:saveSetting("inkleaf_learning",true) end
end
-- Automatic saving: skip very common words, and never interrupt for a known one.
do
    local Loader=require("pluginloader")
    local load=Loader.loadPlugins
    Loader.loadPlugins=function(self,...)
        local on,off=load(self,...)
        if not package.loaded.inkleaf_words then
            package.loaded.inkleaf_words=true
            for _,plugin in ipairs(on or {}) do
                if (plugin.name=="vocabbuilder" or plugin.name=="vocabulary_builder") and plugin.onWordLookedUp then
                    local save=plugin.onWordLookedUp
                    plugin.onWordLookedUp=function(this,word,title,manual)
                        if learn.quiet then return true end  -- same word, opened again in the full window
                        learn.looked=learn.looked or {}
                        learn.looked[word]=true  -- for the end of the chapter
                        if not manual and not learn.again then learn.log(0,1) end
                        if not manual and vocabulary().enabled and (learn.isCommon(word) or word:find("^%u") and not learn.known(word) or word:find(" ",1,true) and not learn.find(word)[1] or learn.seenAgain(word)) then return true end
                        return save(this,word,title,manual)
                    end
                end
            end
        end
        return on,off
    end
end
local function covers() return S:readSetting("inkleaf_covers")~=false end
for path in (read(home.."/catalog") or ""):gmatch("([^%z]+)%z") do
    local name,ext = path:match("([^/]+)%.(%w+)$")
    if name and path:sub(1,18)=="/mnt/us/documents/" and not byPath[path] then
        name = library.title(name)
        local b = {path=path,title=name,key=name:lower(),ext=ext:upper(),shelf=library.shelf(path)}
        b.search = library.fold(name.." "..b.shelf)
        books[#books+1],byPath[path]=b,b
        if not shelves[b.shelf] then shelves[b.shelf]=true; shelves[#shelves+1]=b.shelf end
    end
end
table.sort(books,function(a,b) if a.key~=b.key then return a.key<b.key end; return a.path<b.path end)
table.sort(shelves,function(a,b) return library.fold(a)<library.fold(b) end)

-- Reading goal and minutes per day, from KOReader's statistics.
local function goal()
    local n=tonumber((read(home.."/goal") or ""):match("%d+"))
    return n and n>=1 and n<=999 and n or 20
end
local function readingDays()
    local out,path={},home.."/settings/statistics.sqlite3"
    if not lfs.attributes(path) then return out end
    local db
    local ok,err=pcall(function()
        db=require("lua-ljsqlite3/init").open(path)
        local r,n=db:exec([[SELECT date(start_time,'unixepoch','localtime') d, sum(duration) FROM page_stat_data
            WHERE duration>0 GROUP BY d ORDER BY d DESC LIMIT 400]])
        for i=1,tonumber(n) or 0 do out[i]={r[1][i],math.floor(tonumber(r[2][i])/60)} end
    end)
    if db then db:close() end
    if not ok then print("InkLeaf reading days unavailable",err) end
    return out
end
local function dayBefore(n)
    local t=os.date("*t")
    return os.time{year=t.year,month=t.month,day=t.day-n,hour=12}
end

-- Pages read with InkLeaf: path, title inside the book, words, seconds.
local function readSpeeds()
    for path,title,words,seconds in (read(home.."/reading.tsv") or ""):gmatch("([^\t\n]+)\t([^\t\n]*)\t(%d+)\t(%d+)\n") do
        local b=byPath[path]
        if b then b.name,b.words,b.seconds=library.fold(title),tonumber(words),tonumber(seconds) end
    end
end
local function savedFrom(b)
    local title,n=library.fold(b.title),0
    for _,c in ipairs(learn.cards) do
        local from=library.fold(c.book)
        if from~="" and (from==b.name or from==title or library.fold(library.title(c.book))==title) then n=n+1 end
    end
    return n
end
-- What the sleep screen shows: a word to remember, the book cover, or KOReader's own choice.
local function sleepMode()
    if S:readSetting("inkleaf_sleep_word")~=false then return "Word" end
    return S:readSetting("screensaver_type")=="cover" and "Book cover" or "Standard"
end

local function stats()
    local result={#books,0,"–","–","–"}
    for _,entry in ipairs(require("readhistory").hist) do
        if byPath[entry.file] then result[2]=result[2]+1 end
    end
    local path=home.."/settings/statistics.sqlite3"
    if not lfs.attributes(path) then return result end
    local db
    local function duration(seconds)
        local minutes=math.floor((tonumber(seconds) or 0)/60)
        return minutes<60 and minutes.." min" or string.format("%dh %02dm",math.floor(minutes/60),minutes%60)
    end
    local ok,err=pcall(function()
        db=require("lua-ljsqlite3/init").open(path)
        local days,total,today=db:rowexec([[
            SELECT count(distinct date(start_time,'unixepoch','localtime')), sum(duration),
              sum(case when date(start_time,'unixepoch','localtime')=date('now','localtime')
                  then duration else 0 end) FROM page_stat_data WHERE duration>0]])
        result[3],result[4],result[5]=tonumber(days) or 0,duration(total),duration(today)
    end)
    if db then db:close() end
    if not ok then print("InkLeaf stats unavailable",err) end
    return result
end

-- Extract only visible covers, one per idle callback. Persist thumbnails, never
-- full-size pages. A changed document gets a new cache key.
local cache=home.."/cache/inkleaf"
local function cacheBase(b)
    local attrs=lfs.attributes(b.path)
    if not attrs then return end
    return cache.."/"..require("ffi/sha2").md5(b.path..":"..attrs.size..":"..attrs.modification)
end
local function writePGM(img,path)
    local w,h=img:getWidth(),img:getHeight()
    local gray=BB.new(w,h,BB.TYPE_BB8)
    gray:blitFrom(img,0,0,0,0,w,h)
    local out=io.open(path,"wb")
    if out then
        out:write("P5 "..w.." "..h.." 255\n")
        for y=0,h-1 do out:write(ffi.string(ffi.cast("const char*",gray.data)+y*tonumber(gray.stride),w)) end
        out:close()
    end
    gray:free()
end
local function metadata(b)
    local base=cacheBase(b)
    if not base then return end
    local json=require("json")
    local raw=read(base..".json")
    if raw then
        local ok,m=pcall(json.decode,raw)
        if ok and type(m)=="table" then
            b.title,b.author=library.tidy(m.title or b.title),m.author
            if not m.cover then return end
            local thumb=require("ui/renderimage"):renderImageFile(base..".png",false)
            if thumb then
                if not lfs.attributes(base..".pgm") then writePGM(thumb,base..".pgm") end
                return thumb
            end
        end
    end
    if b.ext=="TXT" then return end
    local function save(cover)
        local out=io.open(base..".json","wb")
        if not out then return end
        out:write(json.encode({title=b.title,author=b.author,cover=cover}))
        out:close()
    end
    -- Record "no cover" first: if a broken book crashes the native renderer,
    -- the next launch skips it instead of crashing again.
    lfs.mkdir(cache)
    save(false)
    local doc=require("document/documentregistry"):openDocument(b.path)
    if not doc then return end
    local ok,thumb=pcall(function()
        if doc.loadDocument and not doc:loadDocument(false) then return end
        local props=doc:getProps() or {}
        -- Converted PDFs often carry a raw file name as their title: keep ours instead.
        if type(props.title)=="string" and props.title:find("%S") and not props.title:find("\\",1,true)
            and not props.title:lower():find("%.%a%a%a%a?$") then b.title=library.tidy(props.title) end
        if type(props.authors)=="string" and props.authors:lower()~="unknown" then b.author=props.authors:gsub("%c"," ") end
        local source=doc:getCoverPageImage()
        if not source then return end
        local scale=math.min(300/source:getWidth(),400/source:getHeight())
        return require("ui/renderimage"):scaleBlitBuffer(source,
            math.max(1,math.floor(source:getWidth()*scale)),math.max(1,math.floor(source:getHeight()*scale)))
    end)
    doc:close()
    if not ok then print("InkLeaf cover unavailable",thumb); return end
    save(thumb and pcall(thumb.writePNG,thumb,base..".png") or false)
    if thumb then writePGM(thumb,base..".pgm") end
    return thumb
end

-- Last read, then history, then the rest of the library. Returns list, number read.
local function homeBooks()
    local list,seen={},{}
    local function push(b)
        if b and not seen[b] and #list<4 then list[#list+1]=b; seen[b]=true end
    end
    push(byPath[S:readSetting("lastfile")])
    for _,entry in ipairs(require("readhistory").hist) do push(byPath[entry.file]) end
    local read=#list
    for _,b in ipairs(books) do push(b); if #list==4 then break end end
    return list,read
end
local function progress(b)
    local info=require("ui/widget/booklist").getBookInfo(b.path)
    return math.min(100,math.max(0,math.floor((info.percent_finished or 0)*100+.5)))
end
-- Progress of every opened book; sidecar files are read once per visit at most.
local function opened()
    local list={}
    for i,entry in ipairs(require("readhistory").hist) do
        local b=byPath[entry.file]
        if b and #list<80 then
            local info=require("ui/widget/booklist").getBookInfo(b.path)
            b.progress,b.outside=progress(b),nil
            b.opened=tonumber(entry.time) or 1
            b.finished=info.status=="complete" or b.progress>=99
            list[#list+1]=b
        end
    end
    -- Books read in standard KOReader: not in InkLeaf's history, but with saved progress.
    for _,b in ipairs(books) do
        local time=(not b.opened or b.outside) and #list<80 and tonumber((lfs.attributes(b.path:gsub("%.%w+$",".sdr"),"modification")))
        if time then
            local info=require("ui/widget/booklist").getBookInfo(b.path)
            if info.been_opened then
                b.outside,b.progress,b.opened=true,progress(b),math.min(time,os.time())
                b.finished=info.status=="complete" or b.progress>=99
                list[#list+1]=b
            end
        end
    end
    return list
end
-- Called by 8-inkleaf-state.lua while KOReader is closing.
package.loaded.inkleaf_learn=learn
package.loaded.inkleaf_export=function()
    local saved,why=pcall(learn.refresh)
    if not saved then print("InkLeaf words not saved",why) end
    local list,count=homeBooks()
    local lines={"history\t"..count}
    local started=os.time()
    for _,b in ipairs(opened()) do
        lines[#lines+1]=table.concat({"read",b.path,b.progress,b.opened,b.finished and 1 or 0},"\t")
    end
    for _,d in ipairs(readingDays()) do lines[#lines+1]="day\t"..d[1].."\t"..d[2] end
    for _,b in ipairs(list) do
        local base=cacheBase(b)
        -- Add missing covers, but do not hold up closing for long.
        if base and covers() and not lfs.attributes(base..".json") and os.time()-started<2 then
            local ok,img=pcall(metadata,b)
            if ok and img then img:free() end
        elseif base and not b.author then
            local raw=read(base..".json")
            local ok,m=pcall(require("json").decode,raw or "")
            if ok and type(m)=="table" then b.title,b.author=library.tidy(m.title or b.title),m.author end
        end
        local cover=base and lfs.attributes(base..".pgm") and base..".pgm" or ""
        local function clean(v) return (tostring(v or ""):gsub("%c"," ")) end
        lines[#lines+1]=table.concat({"book",b.path,progress(b),cover,clean(b.title),clean(b.author)},"\t")
    end
    local v=stats()
    lines[#lines+1]=table.concat({"stats",v[2],v[3],v[4],v[5],os.date("%Y-%m-%d")},"\t")
    lines[#lines+1]="options\t0\t"..(covers() and 1 or 0).."\t"..(englishFirst() and 1 or 0).."\t"..(sleepMode()=="Word" and 1 or 0)
    local out=assert(io.open(home.."/home.state.new","wb"))
    out:write(table.concat(lines,"\n"),"\n")
    out:close()
    os.rename(home.."/home.state.new",home.."/home.state")
end

function Shelf:init()
    local screen=Device.screen
    self.dimen=Geom:new{x=0,y=0,w=screen:getWidth(),h=screen:getHeight()}
    self.ges_events={
        ShelfTap={Range:new{ges="tap",range=self.dimen}},
        ShelfSwipe={Range:new{ges="swipe",range=self.dimen}},
    }
    local ok,err=pcall(learn.refresh)  -- words looked up since the last time
    if not ok then print("InkLeaf words unavailable",err) end
    if not self.overlay then opened() end
    learn.loadStudy()
    readSpeeds()
    self.days={}
    for _,d in ipairs(readingDays()) do self.days[d[1]]=d[2] end
    self.state={progress={},week={}}
    self.images,self.fetched={},{}
    self.loadNext=function()
        if active~=self or tab~=0 or not covers() then return end
        for _,b in ipairs(self.visible) do
            if not self.fetched[b] then
                self.fetched[b]=true
                local ok,img=pcall(metadata,b)
                if ok then self.images[b]=img else print("InkLeaf metadata unavailable",img) end
                self:scheduleCover()
                if not self.pending then UI:setDirty(self,"ui") end
                return
            end
        end
    end
    if self.overlay then
        local wanted,cards={},{}
        for _,w in ipairs(self.review) do wanted[w]=true end
        for _,c in ipairs(learn.cards) do if wanted[c.word] then cards[#cards+1]=c end end
        session=learn.start(os.time(),cards)
        tab=2
        self:nextCard()
    end
    self:update()
end
function Shelf:scheduleCover()
    self.pending=false
    if tab==0 and covers() then
        for _,b in ipairs(self.visible) do
            if not self.fetched[b] then
                self.pending=true
                UI:scheduleIn(.12,self.loadNext)
                break
            end
        end
    end
end
function Shelf:update()
    UI:unschedule(self.loadNext)
    local st=self.state
    st.tab,st.sort,st.view,st.list,st.goal=tab,sort,view,list,goal()
    st.today=(tonumber(os.date("%w"))+6)%7
    for i=0,6 do st.week[i]=i<=st.today and self:minutes(st.today-i) or 0 end
    st.chips,st.chip,st.shelved,st.confirm=0,0,0,confirm and 1 or 0
    st.practice,st.result,st.digits,st.finished,st.pages=learn.practice(),result,digits and 1 or 0,0,1
    if tab==1 then self:makeChips() end
    st.due,st.saved=#learn.list(0,os.time()),#learn.cards
    self.card=view==5 and word or (view==1 or view==2 or view==11) and session.queue[1] or nil
    st.phrase=view==11 and self.card and learn.form(self.card):find(" ",1,true) and 1 or 0
    self.others=view==5 and self.card and learn.others(self.card,2) or {}
    st.others=#self.others
    st.learned=self.card and self.card.streak>=learn.LEARNED and 1 or 0
    st.has_last=byPath[S:readSetting("lastfile")] and 1 or 0
    st.rows=self.dimen.h>self.dimen.w and 7 or 4
    self.visible={}
    local shown=self.visible
    if tab==0 then
        local read
        shown,read=homeBooks()
        self.visible=shown
        st.has_last=read>0 and 1 or 0
        for i,b in ipairs(shown) do
            b.progress=progress(b)
            st.progress[i-1]=b.progress
        end
    elseif tab==1 then
        self.filtered={}
        local words={}
        for w in library.fold(query):gmatch("%S+") do words[#words+1]=w end
        for i,b in ipairs(books) do
            local keep
            if view==9 then
                keep=query~=""
                for _,w in ipairs(words) do keep=keep and b.search:find(w,1,true) end
            else keep=shelf=="" or b.shelf==shelf end
            b.order=i
            if keep then self.filtered[#self.filtered+1]=b end
        end
        if view==9 or view==10 or sort==0 then
            table.sort(self.filtered,function(a,b)
                local x,y=a.opened or 0,b.opened or 0
                if x~=y then return x>y end
                return a.order<b.order
            end)
        end
        local rows=view==9 and 5 or view==8 and 8 or view==10 and 6 or st.rows
        st.pages=math.max(1,math.ceil((view==8 and #shelves or #self.filtered)/rows))
        page=view==9 and 1 or math.max(1,math.min(st.pages,page))
        st.page=page
        if #self.filtered>0 then st.finished=math.floor(self:finished()*1000/#self.filtered) end
        if view~=8 then
            for i=(page-1)*rows+1,math.min(#self.filtered,page*rows) do shown[#shown+1]=self.filtered[i] end
        end
    elseif tab==2 then
        if view==4 then
            self.words=learn.list(list,os.time())
            st.pages=math.max(1,math.ceil(#self.words/7))
            page=math.max(1,math.min(st.pages,page))
            st.page=page
        elseif view==0 or view==6 then
            local v=stats()
            self.values={[0]=v[1],v[2],v[3],v[4],self:minutes(0).." min",[8]=self:practiceName()}
        end
    else
        local function toggle(v) return v and "On" or "Off" end
        self.values={[0]=self:practiceName(),toggle(covers()),sleepMode()=="Word" and "A word to remember" or sleepMode(),toggle(vocabulary().enabled),"",
            englishFirst() and "English" or "Vietnamese",[9]=toggle(S:readSetting("inkleaf_chapter_words")~=false),
            ({[0]="Off","B1 and harder","B2 and harder","C1 and harder"})[S:readSetting("inkleaf_hints_hidden") and 0 or S:readSetting("inkleaf_hints") or 2],st.goal.." min",""}
    end
    st.count=#shown
    if tab==1 and view==8 then st.count=math.min(8,#shelves-(page-1)*8) end
    if tab==2 and view==4 then st.count=math.min(7,#self.words-(page-1)*7) end
    self.nodes,self.count=layout.layout(st)
    self:scheduleCover()
end

local function plural(n) return n..(n==1 and " word" or " words") end
function Shelf:minutes(daysAgo)
    local day=os.date("%Y-%m-%d",dayBefore(daysAgo))
    return (self.days[day] or 0)+(learn.study[day] and math.floor(learn.study[day].seconds/60) or 0)
end
function Shelf:finished()
    local n=0
    for _,b in ipairs(self.filtered) do if b.finished then n=n+1 end end
    return n
end
function Shelf:practiceName() return ({[0]="Cards and typing","Cards only","Typing only"})[learn.practice()] end
function Shelf:nextCard()
    typed,result="",0
    local c=session.queue[1]
    view=not c and 3 or learn.types(c,learn.practice()) and 11 or 1
end
-- "All", then the three largest shelves; the open shelf is always one of them.
function Shelf:makeChips()
    local sizes,st={},self.state
    for i,name in ipairs(shelves) do
        if name~="" then
            local n=0
            for _,b in ipairs(books) do if b.shelf==name then n=n+1 end end
            sizes[#sizes+1]={name=name,n=n,i=i}
        end
    end
    table.sort(sizes,function(a,b) if a.n~=b.n then return a.n>b.n end; return a.i<b.i end)
    self.chips={""}
    for i=1,math.min(3,#sizes) do self.chips[i+1]=sizes[i].name end
    local at
    for i,name in ipairs(self.chips) do if name==shelf then at=i end end
    if not at then at=#self.chips; self.chips[at]=shelf end
    st.chips,st.chip,st.shelved=#self.chips,at-1,shelf~="" and 1 or 0
end
-- The book to go on with on a shelf: the last one opened that is not finished.
function Shelf:nextBook()
    for _,b in ipairs(self.filtered) do if b.opened and not b.finished then return b end end
    for _,b in ipairs(self.filtered) do if not b.finished then return b end end
    return self.filtered[1]
end
function Shelf:streak()
    local target,n=self.state.goal,0
    local today=self:minutes(0)>=target and 0 or 1
    while n<400 and self:minutes(n+today)>=target do n=n+1 end
    return n
end
function Shelf:libraryText(key,i)
    if key=="@shelftitle" then return shelf=="" and "All books" or shelf
    elseif key=="@progresslink" then return shelf.." progress  ›"
    elseif key=="@sorted" then return sort~=0 and "Sort:  Title" or "Sort:  Recent"
    elseif key=="@books" then return #self.filtered..(#self.filtered==1 and " book" or " books")
    elseif key=="@chip" then return self.chips[i+1]=="" and "All" or self.chips[i+1] or ""
    elseif key=="@finishedof" then
        return self:finished().." of "..#self.filtered.." finished"
    elseif key=="@speed" then  -- self.filtered is sorted by last opened here
        for _,b in ipairs(self.filtered) do if (b.seconds or 0)>=60 then return math.floor(b.words*60/b.seconds).." words per minute" end end
        return ""
    elseif key=="@continue" then
        local b=self:nextBook()
        return b and (b.opened and "Continue: " or "Start: ")..b.title or "No books here yet"
    elseif key=="@query" then return query=="" and "Type part of a title" or query.."|"
    elseif key=="@clear" then return query=="" and "" or "Clear"
    elseif key=="@empty" then return query=="" and "You can leave out accents." or "No title contains “"..query.."”." end
    local name=shelves[(page-1)*8+i+1]
    if not name then return "" end
    if key=="@shelfname" then return name=="" and "All books" or name end
    local total,done=0,0
    for _,b in ipairs(books) do if name=="" or b.shelf==name then total=total+1; if b.finished then done=done+1 end end end
    return done>0 and done.." of "..total.." finished" or total..(total==1 and " book" or " books")
end
local libraryKeys={["@shelftitle"]=true,["@progresslink"]=true,["@sorted"]=true,["@books"]=true,["@clear"]=true,["@chip"]=true,["@finishedof"]=true,["@speed"]=true,["@continue"]=true,["@query"]=true,["@empty"]=true,["@shelfname"]=true,["@shelfinfo"]=true}
function Shelf:learnText(key,i)
    local st,now=self.state,os.time()
    local today=self:minutes(0)
    if key=="@goalline" then return today.." of "..st.goal.." min today"
    elseif key=="@goaltext" then return "goal "..st.goal.." min a day"
    elseif key=="@streakline" then return self:streak()>0 and self:streak().."-day streak" or ""
    elseif key=="@reached" then
        local n=0
        for d=0,st.today do if st.week[d]>=st.goal then n=n+1 end end
        return n.." of "..(st.today+1)..(st.today>0 and " days reached" or " day reached")
    elseif key=="@list" then return ({"Due","Learning","Known","Phrases"})[i+1].." "..#learn.list(i,now)
    elseif key=="@speedname" or key=="@speedlast" then
        local b=byPath[S:readSetting("lastfile")]
        if b and (b.seconds or 0)<60 then b=nil end
        if key=="@speedname" then return b and "Speed in "..b.title or "Reading speed" end
        return b and math.floor(b.words*60/b.seconds).." words a minute" or "Read a few pages first"
    elseif key=="@goalnum" then return tostring(st.goal)
    elseif key=="@minutes" then return i<=st.today and tostring(st.week[i]) or ""
    elseif key=="@day" then return ("MonTueWedThuFriSatSun"):sub(i*3+1,i*3+3)
    elseif key=="@duenum" then return tostring(st.due)
    elseif key=="@duewords" then return st.due==1 and "word to" or "words to"
    elseif key=="@donewords" then return session.done==1 and "word reviewed" or "words reviewed"
    elseif key=="@total" then return tostring(self.values[3])
    elseif key=="@lookedup" then
        local n=0
        for d=0,st.today do
            local s=learn.study[os.date("%Y-%m-%d",dayBefore(d))]
            n=n+(s and s.lookups or 0)
        end
        return tostring(n)
    end
    local function wait()
        local first=math.huge
        for _,c in ipairs(learn.cards) do first=math.min(first,c.due) end
        return learn.span(first-now)
    end
    if key=="@review" then return plural(st.due).." to review"
    elseif key=="@due" then return st.due>0 and plural(st.due) or st.saved>0 and "All done" or "No words yet"
    elseif key=="@next" then
        if st.saved==0 then return "Hold a word in a book to save it here." end
        return "Next words in "..wait()
    elseif key=="@saved" then return view>0 and plural(st.saved) or st.saved.." saved, "..#learn.list(2,now).." known"
    elseif key=="@learned" then return plural(#learn.list(2,now))
    elseif key=="@session" then return (session.done+1).." of "..session.total
    elseif key=="@donenum" then return tostring(session.done)
    elseif key=="@nextready" then return st.due>0 and "now" or st.saved==0 and "–" or "in "..wait()
    elseif key=="@continueread" then
        local b=byPath[S:readSetting("lastfile")]
        return "Continue reading"..(b and " "..b.title or "")
    elseif key=="@first" then return tostring(session.done-session.misses)
    elseif key=="@missed" then return tostring(session.misses) end
    local c=view==4 and self.words[(page-1)*7+i+1] or self.card
    if not c then return "" end
    local en=englishFirst() and c.en~=""
    if view==11 then
        if key=="@sentence" then return learn.gap(c,typed,result)
        elseif key=="@count" then return st.phrase>0 and select(2,learn.form(c):gsub("%S+","")).." words" or ""
        elseif key=="@letter" then return "Show the first letter"
        elseif key=="@verdict" then return result==1 and "Correct" or typed=="" and "This is the word." or "Not quite. Look at the spelling."
        elseif key=="@typed" then return result==1 and "Again in "..learn.again(c,session) or typed~="" and "You typed: "..typed or ""
        elseif result==0 and key=="@second" then return en and c.vi or c.vi~="" and learn.mask(c.en,c) or ""
        elseif result==0 and key=="@main" and (en or c.vi=="") then return learn.mask(c.en,c) end
    end
    if key=="@word" then return c.word
    elseif key=="@other" then return self.others[i+1] and self.others[i+1].vi or ""
    elseif key=="@meaning" then return c.vi~="" and c.vi or c.en
    elseif key=="@main" then return en and c.en or c.vi~="" and c.vi or c.en~="" and c.en or "Not in the dictionaries"
    elseif key=="@second" then return en and c.vi or c.vi~="" and c.en or ""
    elseif key=="@sound" then return c.ipa..(c.ipa~="" and c.kind~="" and "    " or "")..c.kind
    elseif key=="@sentence" then return c.sentence
    elseif key=="@book" then return c.book~="" and "From "..c.book or ""
    elseif key=="@origincap" then return c.origin~="" and "Word origin" or ""
    elseif key=="@metcap" then return c.sentence~="" and "Where you met it" or ""
    elseif key=="@origin" then return c.origin
    elseif key=="@again" then return "again in "..learn.again(c,session)
    elseif key=="@when" then return c.due<=now and "today" or "in "..learn.span(c.due-now) end
    return ""
end
function Shelf:resolve(key,i)
    if key:sub(1,1)~="@" then return key end
    if libraryKeys[key] then return self:libraryText(key,i) end
    local b=self.visible[i+1]
    if key=="@review" or key=="@goalline" or key=="@streakline" or tab==2 and key~="@value" and key~="@status" and key~="@pages" then return self:learnText(key,i) end
    if key=="@title" then return b.title
    elseif key=="@author" then return b.author or b.ext
    elseif key=="@found" then return library.mark(b.title,query)
    elseif key=="@mark" then return "›"
    elseif key=="@short" then return b.finished and "Finished" or (b.progress or 0)>0 and b.progress.."%" or b.opened and "Started" or "New"
    elseif key=="@where" then return b.shelf
    elseif key=="@pstate" then
        local n=savedFrom(b)
        return self:resolve("@short",i)..(n>0 and ", "..plural(n).." saved" or "")
    elseif key=="@value" then return tostring(self.values[i])
    elseif key=="@pages" then return page.." of "..self.state.pages
    elseif key=="@status" then
        local ok,v=pcall(function() return Device:getPowerDevice():getCapacity() end)
        return os.date("%H:%M")..(ok and tonumber(v) and "   "..v.."%" or "")
    end
    return key
end
function Shelf:paintTo(bb,x,y)
    local w,h=self.dimen.w,self.dimen.h
    local function face(size,style) return Font:getFace(band(style,2)>0 and "tfont" or "cfont",size) end
    local function label(text,a,b,c,d,size,style)
        local color=band(style,8)>0 and BB.COLOR_WHITE or BB.COLOR_BLACK
        local head,part=text:match("^(.-)\3(.-)\4")  -- underlined
        local function make(v,width) return Text:new{text=v,face=face(size,style),fgcolor=color,max_width=width} end
        local t=make(text:gsub("[\3\4]",""),c)
        local dim=t:getSize()
        local left=a+math.floor(band(style,4)>0 and (c-dim.w)/2 or band(style,512)>0 and c-dim.w or 0)
        t:paintTo(bb,left,b+math.floor((d-dim.h)/2))
        t:free()
        if part then
            local from=0
            if head~="" then local h=make(head); from=h:getSize().w; h:free() end
            local p=make(part)
            local wide=math.min(p:getSize().w,dim.w-from)
            p:free()
            if wide>0 then bb:paintRect(left+from,b+math.floor(d/2+dim.h*.36),wide,2,color) end
        end
    end
    local function wrapped(text,a,b,c,d,size,style)
        local Box=require("ui/widget/textboxwidget")
        if text:find("\1",1,true) then text=Box.PTF_HEADER..text:gsub("\1",Box.PTF_BOLD_START):gsub("\2",Box.PTF_BOLD_END) end
        local t=Box:new{text=text,face=face(size,style),width=c,height=d,alignment=band(style,4)>0 and "center" or "left",
            height_adjust=true,height_overflow_show_ellipsis=true}
        t:paintTo(bb,a,b)
        local used=t:getSize().h
        t:free()
        return used
    end
    bb:paintRect(x,y,w,h,BB.COLOR_WHITE)
    local below=0  -- where a flowing node continues
    for i=0,self.count-1 do
        local n=self.nodes[i]
        local flows=band(n.style,1024)>0
        local a,b=x+math.floor(n.x*w/1000),y+math.floor(n.y*h/1000)+(flows and below or 0)
        local c,d=math.max(1,math.floor(n.w*w/1000)),math.max(1,math.floor(n.h*h/1000))
        if band(n.style,32)>0 then
            bb:paintRect(a,b,c,d,band(n.style,2048)>0 and BB.COLOR_DARK_GRAY or BB.COLOR_BLACK)
            below=b-y+d
        elseif n.style==16 then
            local book=self.visible[n.slot+1]
            local img=covers() and self.images[book]
            if img then
                local ratio=math.min(c/img:getWidth(),d/img:getHeight())
                local iw,ih=math.max(1,math.floor(img:getWidth()*ratio)),math.max(1,math.floor(img:getHeight()*ratio))
                local scaled=require("ui/renderimage"):scaleBlitBuffer(img,iw,ih,false)
                bb:blitFrom(scaled,a+math.floor((c-iw)/2),b+math.floor((d-ih)/2),0,0,iw,ih)
                if scaled~=img then scaled:free() end
            else
                bb:paintRect(a,b,c,d,BB.COLOR_BLACK)
                bb:paintRect(a+4,b+4,c-8,d-8,BB.COLOR_WHITE)
                local pad=math.floor(w/50)
                wrapped(book.title,a+pad,b+math.floor(d/5),c-2*pad,math.floor(d*.7),n.slot>0 and 16 or 18,6)
            end
        elseif band(n.style,1)>0 then
            if band(n.style,256)>0 then
                bb:paintRect(a,b,c,d,BB.COLOR_BLACK)
                bb:paintRect(a+3,b+3,c-6,d-6,BB.COLOR_WHITE)
            end
            local text=self:resolve(n.text,n.slot)
            if text~="" then
                if band(n.style,128)>0 then below=b-y+wrapped(text,a,b,c,d,n.size,n.style)
                else label(text,a,b,c,d,n.size,n.style); below=b-y+d end
            elseif not flows then below=b-y+d end
        end
    end
end

function Shelf:onShowingReader()
    UI:unschedule(self.loadNext)
    for _,img in pairs(self.images) do img:free() end
    self.images={}
    active=nil
    UI:close(self)
end
function Shelf:act(action)
    -- A review opened from a book closes back into it.
    if self.overlay and (action==64 or action==67 or action==10) then
        if view==11 and result>0 then learn.answer(session,result==1 and "got" or "forgot") end
        typed,result,tab,view="",0,0,0
        local done=self.overlay
        UI:close(self)
        active=nil
        done()
        return true
    end
    local sure=confirm and action==69
    confirm=action==69 and not sure
    if action==1 then self:onShowingReader(); UI:quit(); return true
    elseif action==2 then self:onShowingReader(); normal(FM,"/mnt/us/documents"); return true
    elseif action==3 or action==4 then
        if not (tab==1 and view~=9 or tab==2 and view==4) then return true end
        local nextPage=math.min(self.state.pages,math.max(1,page+(action==3 and -1 or 1)))
        if nextPage==page then return true end
        page=nextPage
    elseif action>=10 and action<14 then tab,view,page=action-10,0,1
    elseif action==20 then sort,page=1-sort,1
    elseif action==21 then view,page=8,1
    elseif action==22 then view,page=9,1
    elseif action==23 then view,page=10,1
    elseif action==24 then
        local b=self:nextBook()
        if b then require("apps/reader/readerui"):showReader(b.path) end
        return true
    elseif action>=25 and action<29 then
        if not self.chips[action-24] then return true end
        shelf,page=self.chips[action-24],1
    elseif action==69 then
        if sure then learn.review(word,"remove"); view=4 end
    elseif action>=40 and action<48 then
        local name=shelves[(page-1)*8+action-39]
        if not name then return true end
        shelf,view,page=name,0,1
    elseif action==68 then tab,view=2,7
    elseif action>=90 and action<94 then
        local out=io.open(home.."/goal","wb")
        if out then out:write(({10,20,30,45})[action-89],"\n"); out:close() end
    elseif view==11 and action>=100 and action<139 then
        if action==137 then typed=typed:sub(1,-2)
        elseif (action<126 or action==136 and typed~="") and #typed<20 then typed=typed..(action==136 and " " or string.char(action-3))
        else return true end
    elseif action==139 then digits=not digits
    elseif action==140 then
        if typed=="" then return true end
        result=learn.right(self.card,typed) and 1 or 2
    elseif action==141 then typed=learn.form(self.card):sub(1,1):lower()
    elseif action==142 then typed,result="",2
    elseif action==143 then learn.answer(session,result==1 and "got" or "forgot"); self:nextCard()
    elseif action>=145 and action<147 then
        local other=self.others[action-144]
        if not other or not self.card then return true end
        learn.use(self.card,other.vi)
        learn.choose(self.card.word,other.vi)
    elseif action==59 then S:saveSetting("inkleaf_chapter_words",S:readSetting("inkleaf_chapter_words")==false)
    elseif action==144 or action==50 then learn.setPractice((learn.practice()+1)%3)
    elseif action==138 then query=""
    elseif action==137 then query=query:sub(1,-2)
    elseif action>=100 and action<137 then
        if #query<30 then query=query..(action==136 and " " or string.char(action<126 and action-3 or action-78)) end
    elseif action>=30 and action<40 then
        local b=self.visible[action-29]
        if b then require("apps/reader/readerui"):showReader(b.path) end
        return true
    elseif action==60 then
        session=learn.start(os.time())
        if session.total==0 then return true end
        tab=2
        self:nextCard()
    elseif action==61 then view=2
    elseif action==62 or action==63 then
        if not session.queue[1] then return true end
        learn.answer(session,action==63 and "got" or "forgot")
        self:nextCard()
    elseif action==64 then
        if view==11 and result>0 then learn.answer(session,result==1 and "got" or "forgot") end  -- already checked
        view,result=view==5 and 4 or 0,0
    elseif action==65 then view=6
    elseif action==66 then learn.review(word,"know"); view=4
    elseif action==67 then
        require("apps/reader/readerui"):showReader(S:readSetting("lastfile"))
        return true
    elseif action>=70 and action<74 then list,page,view=action-70,1,4
    elseif action>=80 and action<87 then
        word=self.words[(page-1)*7+action-79]
        if not word then return true end
        view=5
    elseif action==51 then S:saveSetting("inkleaf_covers",not covers())
    elseif action==52 then
        -- Word, book cover, then whatever KOReader was set to before.
        local mode=sleepMode()
        if mode=="Word" then
            local old=S:readSetting("screensaver_type")
            if old~="cover" then S:saveSetting("inkleaf_previous_sleep",old or "disable") end
            S:saveSetting("inkleaf_sleep_word",false)
            S:saveSetting("screensaver_type","cover")
        else
            if mode=="Book cover" then S:saveSetting("screensaver_type",S:readSetting("inkleaf_previous_sleep","disable"))
            else S:saveSetting("inkleaf_sleep_word",true) end
        end
    elseif action==53 then
        local v=vocabulary()
        v.enabled=not v.enabled
        S:saveSetting("vocabulary_builder",v)
    elseif action==56 then 
        local now=S:readSetting("inkleaf_hints_hidden") and 0 or S:readSetting("inkleaf_hints") or 2
        S:saveSetting("inkleaf_hints_hidden",false)
        S:saveSetting("inkleaf_hints",(now+1)%4)
    elseif action==55 then
        S:saveSetting("inkleaf_english_first",not englishFirst())
        if available() then prefer(not englishFirst()) end
    else return true end
    self:update()
    -- Typing changes only the part above the keys.
    if action>=100 and action<139 then
        local area=Geom:new{x=0,y=math.floor(self.dimen.h*.082),w=self.dimen.w,h=math.floor(self.dimen.h*.546)}
        UI:setDirty(self,function() return "ui",area end)
    else UI:setDirty(self,"ui") end
    return true
end
-- Turn the tapped button black at once when a book has to open first.
function Shelf:press(action)
    for i=self.count-1,0,-1 do
        local n=self.nodes[i]
        if n.action==action then
            local w,h,bb=self.dimen.w,self.dimen.h,Device.screen.bb
            local a,b=math.floor(n.x*w/1000),math.floor(n.y*h/1000)
            local c,d=math.min(w-a,math.floor(n.w*w/1000)),math.min(h-b,math.floor(n.h*h/1000))
            bb:invertRect(a,b,c,d)
            Device.screen:refreshFast(a,b,c,d)
            return
        end
    end
end
function Shelf:onShelfSwipe(_,g)
    return self:act(g.direction=="west" and 4 or g.direction=="east" and 3 or 0)
end
function Shelf:onShelfTap(_,g)
    local action=layout.hit(self.nodes,self.count,math.floor(1000*g.pos.x/self.dimen.w),math.floor(1000*g.pos.y/self.dimen.h))
    if action==24 or action==67 or action>=30 and action<40 then pcall(self.press,self,action) end
    return self:act(action)
end
package.loaded.inkleaf_review=function(words,done)
    UI:show(Shelf:new{overlay=done,review=words},"ui")
end
function FM:showFiles(dir,focus,selected)
    if selected or self.instance then return normal(self,dir,focus,selected) end
    if active then return end
    local start=package.loaded.inkleaf_start
    package.loaded.inkleaf_start=nil
    if start=="files" then return normal(self,dir,focus,selected) end
    if start=="settings" then tab=3 end
    active=Shelf:new{}
    UI:show(active)
end
