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
local view, list, word, session = 0,1,nil,nil
local books, byPath = {},{}
local dict = (os.getenv("STARDICT_DATA_DIR") or "data/dict").."/English-Vietnamese dictionary/en_vi.ifo"
local function available() return lfs.attributes(dict,"mode")=="file" end
local function preferred() return S:readSetting("dicts_order",{})[dict]==0 end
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
                        if not manual and vocabulary().enabled and (learn.isCommon(word) or learn.seenAgain(word)) then return true end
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
        return string.format("%dh %02dm",math.floor(minutes/60),minutes%60)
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
            b.title,b.author=m.title or b.title,m.author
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
            and not props.title:lower():find("%.%a%a%a%a?$") then b.title=props.title end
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
            b.progress=progress(b)
            b.opened=tonumber(entry.time) or 1
            b.finished=info.status=="complete" or b.progress>=99
            list[#list+1]=b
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
            if ok and type(m)=="table" then b.title,b.author=m.title or b.title,m.author end
        end
        local cover=base and lfs.attributes(base..".pgm") and base..".pgm" or ""
        local function clean(v) return (tostring(v or ""):gsub("%c"," ")) end
        lines[#lines+1]=table.concat({"book",b.path,progress(b),cover,clean(b.title),clean(b.author)},"\t")
    end
    local v=stats()
    lines[#lines+1]=table.concat({"stats",v[2],v[3],v[4],v[5],os.date("%Y-%m-%d")},"\t")
    lines[#lines+1]="options\t"..(S:readSetting("inkleaf_compact") and 1 or 0).."\t"..(covers() and 1 or 0).."\t"..(englishFirst() and 1 or 0)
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
    opened()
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
    for i=0,6 do st.week[i]=self:minutes(6-i) end
    st.due,st.saved=#learn.list(0,os.time()),#learn.cards
    self.card=view==5 and word or (view==1 or view==2) and session.queue[1] or nil
    st.learned=self.card and self.card.streak>=learn.LEARNED and 1 or 0
    st.has_last=byPath[S:readSetting("lastfile")] and 1 or 0
    st.compact=S:readSetting("inkleaf_compact") and 1 or 0
    st.rows=(self.dimen.h>self.dimen.w and 7 or 4)+st.compact*2
    self.visible={}
    local shown=self.visible
    if tab==0 then
        local read
        shown,read=homeBooks()
        self.visible=shown
        st.has_last=read>0 and 1 or 0
        st.recent=read==4 and 1 or 0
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
        if view==9 or sort==0 then
            table.sort(self.filtered,function(a,b)
                local x,y=a.opened or 0,b.opened or 0
                if x~=y then return x>y end
                return a.order<b.order
            end)
        end
        local rows=view==9 and 4 or view==8 and 7 or st.rows
        st.pages=math.max(1,math.ceil((view==8 and #shelves or #self.filtered)/rows))
        page=view==9 and 1 or math.max(1,math.min(st.pages,page))
        st.page=page
        if view~=8 then
            for i=(page-1)*rows+1,math.min(#self.filtered,page*rows) do shown[#shown+1]=self.filtered[i] end
        end
    elseif tab==2 then
        if view==4 then
            self.words=learn.list(list,os.time())
            st.pages=math.max(1,math.ceil(#self.words/7))
            page=math.max(1,math.min(st.pages,page))
            st.page=page
        elseif view==0 or view==6 then self.values=stats() end
    else
        local function toggle(v) return v and "On" or "Off" end
        self.values={toggle(st.compact==1),toggle(covers()),toggle(S:readSetting("screensaver_type")=="cover"),
            toggle(vocabulary().enabled),available() and toggle(preferred()) or "Missing",englishFirst() and "English" or "Vietnamese",
            ({[0]="Off","B1 and up","B2 and up","C1 and up"})[S:readSetting("inkleaf_hints") or 2],"›"}
    end
    st.count=#shown
    if tab==1 and view==8 then st.count=math.min(7,#shelves-(page-1)*7) end
    if tab==2 and view==4 then st.count=math.min(7,#self.words-(page-1)*7) end
    self.nodes,self.count=layout.layout(st)
    self:scheduleCover()
end

local function plural(n) return n..(n==1 and " word" or " words") end
function Shelf:minutes(daysAgo) return self.days[os.date("%Y-%m-%d",dayBefore(daysAgo))] or 0 end
function Shelf:streak()
    local target,n=self.state.goal,0
    local today=self:minutes(0)>=target and 0 or 1
    while n<400 and self:minutes(n+today)>=target do n=n+1 end
    return n
end
function Shelf:libraryText(key,i)
    if key=="@shelf" then return (shelf=="" and "All books" or shelf).."  ›"
    elseif key=="@query" then return query=="" and "Type a title" or query.."_"
    elseif key=="@empty" then return query=="" and "You can leave out accents." or "No books found" end
    local name=shelves[(page-1)*7+i+1]
    if not name then return "" end
    if key=="@shelfname" then return name=="" and "All books" or name end
    local total,done=0,0
    for _,b in ipairs(books) do if name=="" or b.shelf==name then total=total+1; if b.finished then done=done+1 end end end
    return done>0 and done.." of "..total.." finished" or total..(total==1 and " book" or " books")
end
local libraryKeys={["@shelf"]=true,["@query"]=true,["@empty"]=true,["@shelfname"]=true,["@shelfinfo"]=true}
function Shelf:learnText(key,i)
    local st,now=self.state,os.time()
    if key=="@today" then return st.week[6].." of "..st.goal.." min   ›"
    elseif key=="@goal" then return st.goal.." minutes"
    elseif key=="@minutes" then return tostring(st.week[i])
    elseif key=="@day" then return ({"Sun","Mon","Tue","Wed","Thu","Fri","Sat"})[tonumber(os.date("%w",dayBefore(6-i)))+1]
    elseif key=="@streak" or key=="@hint" then
        local n=self:streak()
        if n>0 then return "Goal reached "..(n==1 and (st.week[6]>=st.goal and "today" or "yesterday") or n.." days in a row") end
        return key=="@hint" and "Hold a word in a book to save it here." or math.max(0,st.goal-st.week[6]).." min to go today"
    end
    if key=="@review" then return plural(st.due).." to review"
    elseif key=="@due" then return st.due>0 and plural(st.due) or st.saved>0 and "All done" or "No words yet"
    elseif key=="@next" then
        if st.saved==0 then return "No saved words yet" end
        local first=math.huge
        for _,c in ipairs(learn.cards) do first=math.min(first,c.due) end
        return "Next words in "..learn.span(first-now)
    elseif key=="@saved" then return st.saved.."   ›"
    elseif key=="@learned" then return #learn.list(2,now).."   ›"
    elseif key=="@session" then return (session.done+1).." of "..session.total
    elseif key=="@reviewed" then return plural(session.done).." reviewed"
    elseif key=="@first" then return tostring(session.done-session.misses)
    elseif key=="@missed" then return tostring(session.misses)
    elseif key=="@left" then return tostring(st.due) end
    local c=view==4 and self.words[(page-1)*7+i+1] or self.card
    if not c then return "" end
    local en=englishFirst() and c.en~=""
    if key=="@word" then return c.word
    elseif key=="@meaning" then return c.vi~="" and c.vi or c.en
    elseif key=="@main" then return en and c.en or c.vi~="" and c.vi or c.en~="" and c.en or "Not in the dictionaries"
    elseif key=="@second" then return en and c.vi or c.vi~="" and c.en or ""
    elseif key=="@sound" then return c.ipa..(c.ipa~="" and c.kind~="" and "    " or "")..c.kind
    elseif key=="@sentence" then return c.sentence
    elseif key=="@book" then return c.book~="" and "From "..c.book or ""
    elseif key=="@again" then return "again in "..learn.span(learn.interval(c.streak+1))
    elseif key=="@when" then return c.due<=now and "Ready to review" or "Next review in "..learn.span(c.due-now) end
    return ""
end
function Shelf:resolve(key,i)
    if key:sub(1,1)~="@" then return key end
    if libraryKeys[key] then return self:libraryText(key,i) end
    local b=self.visible[i+1]
    if key=="@review" or tab==2 and key~="@value" and key~="@status" and key~="@pages" then return self:learnText(key,i) end
    if key=="@title" then return b.title
    elseif key=="@author" then return b.author or b.ext
    elseif key=="@percent" then return b.progress>0 and b.progress.."% read" or "Open book  ›"
    elseif key=="@short" then return b.finished and "Finished" or (b.progress or 0)>0 and b.progress.."%" or b.ext
    elseif key=="@value" then return tostring(self.values[i+1])
    elseif key=="@pages" then return page.." / "..self.state.pages.."   ·   "..(tab==2 and #self.words or view==8 and #shelves or #self.filtered)
    elseif key=="@status" then
        local ok,v=pcall(function() return Device:getPowerDevice():getCapacity() end)
        return os.date("%H:%M")..(ok and tonumber(v) and "   "..v.."%" or "")
    end
    return key
end
function Shelf:paintTo(bb,x,y)
    local w,h=self.dimen.w,self.dimen.h
    local function label(text,a,b,c,d,size,style)
        local t=Text:new{text=text,face=Font:getFace(band(style,2)>0 and "tfont" or "cfont",size),
            fgcolor=band(style,8)>0 and BB.COLOR_WHITE or BB.COLOR_BLACK,max_width=c}
        local dim=t:getSize()
        t:paintTo(bb,a+math.floor(band(style,4)>0 and (c-dim.w)/2 or 0),b+math.floor((d-dim.h)/2))
        t:free()
    end
    local function wrapped(text,a,b,c,d,size,style)
        if text=="" then return end
        local Box=require("ui/widget/textboxwidget")
        if text:find("\1",1,true) then text=Box.PTF_HEADER..text:gsub("\1",Box.PTF_BOLD_START):gsub("\2",Box.PTF_BOLD_END) end
        local t=Box:new{text=text,face=Font:getFace(band(style,2)>0 and "tfont" or "cfont",size),width=c,height=d,
            height_adjust=true,height_overflow_show_ellipsis=true}
        t:paintTo(bb,a,b)
        t:free()
    end
    bb:paintRect(x,y,w,h,BB.COLOR_WHITE)
    for i=0,self.count-1 do
        local n=self.nodes[i]
        local a,b=x+math.floor(n.x*w/1000),y+math.floor(n.y*h/1000)
        local c,d=math.max(1,math.floor(n.w*w/1000)),math.max(1,math.floor(n.h*h/1000))
        if n.style==32 then bb:paintRect(a,b,c,d,BB.COLOR_BLACK)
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
                bb:paintRect(a+8,b+8,c-16,d-16,BB.COLOR_WHITE)
                label(book.ext,a,b,c,d,18,6)
            end
        elseif band(n.style,257)==257 then
            bb:paintRect(a,b,c,d,BB.COLOR_BLACK)
            bb:paintRect(a+3,b+3,c-6,d-6,BB.COLOR_WHITE)
            label(self:resolve(n.text,n.slot),a,b,c,d,n.size,n.style)
        elseif band(n.style,128)>0 then
            wrapped(self:resolve(n.text,n.slot),a,b,c,d,n.size,n.style)
        elseif band(n.style,1)>0 then
            label(self:resolve(n.text,n.slot),a,b,c,d,n.size,n.style)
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
    elseif action>=40 and action<47 then
        local name=shelves[(page-1)*7+action-39]
        if not name then return true end
        shelf,view,page=name,0,1
    elseif action==68 then view=7
    elseif action>=90 and action<94 then
        local out=io.open(home.."/goal","wb")
        if out then out:write(({10,20,30,45})[action-89],"\n"); out:close() end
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
        tab,view=2,1
    elseif action==61 then view=2
    elseif action==62 or action==63 then
        if not session.queue[1] then return true end
        learn.answer(session,action==63 and "got" or "forgot")
        view=session.queue[1] and 1 or 3
    elseif action==64 then view=view==5 and 4 or 0
    elseif action==65 then view=6
    elseif action==66 then learn.review(word,"know"); view=4
    elseif action==67 then
        require("apps/reader/readerui"):showReader(S:readSetting("lastfile"))
        return true
    elseif action>=70 and action<73 then list,page,view=action-70,1,4
    elseif action>=80 and action<87 then
        word=self.words[(page-1)*7+action-79]
        if not word then return true end
        view=5
    elseif action==50 then S:saveSetting("inkleaf_compact",self.state.compact==0)
    elseif action==51 then S:saveSetting("inkleaf_covers",not covers())
    elseif action==52 then
        local old=S:readSetting("screensaver_type")
        if old~="cover" then S:saveSetting("inkleaf_previous_sleep",old or "disable") end
        S:saveSetting("screensaver_type",old=="cover" and S:readSetting("inkleaf_previous_sleep","disable") or "cover")
    elseif action==53 then
        local v=vocabulary()
        v.enabled=not v.enabled
        S:saveSetting("vocabulary_builder",v)
    elseif action==54 and available() then prefer(not preferred())
    elseif action==56 then S:saveSetting("inkleaf_hints",((S:readSetting("inkleaf_hints") or 2)+1)%4)
    elseif action==55 then S:saveSetting("inkleaf_english_first",not englishFirst())
    else return true end
    self:update()
    UI:setDirty(self,"ui")
    return true
end
function Shelf:onShelfSwipe(_,g)
    return self:act(g.direction=="west" and 4 or g.direction=="east" and 3 or 0)
end
function Shelf:onShelfTap(_,g)
    return self:act(layout.hit(self.nodes,self.count,math.floor(1000*g.pos.x/self.dimen.w),math.floor(1000*g.pos.y/self.dimen.h)))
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
