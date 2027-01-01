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
local layout = dofile(home.."/shelf.lua")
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
-- Log where the time goes when the native home opens a book.
local timer = package.loaded.inkleaf_timer
package.loaded.inkleaf_timer = nil
if timer then
    local function mark(name) print(string.format("InkLeaf timing: %s %.0f ms",name,timer.now()-timer.start)) end
    mark("KOReader ready")
    local RUI = require("apps/reader/readerui")
    local open = RUI.doShowReader
    RUI.doShowReader = function(...)
        RUI.doShowReader = open
        mark("book opening")
        open(...)
        mark("book loaded")
        UI:nextTick(function() mark("first page drawn") end)
    end
end
local Shelf = require("ui/widget/container/inputcontainer"):extend{covers_fullscreen=true}
local normal, active = FM.showFiles, nil
local tab, filter, page = 0,0,1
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
local function covers() return S:readSetting("inkleaf_covers")~=false end
for path in (read(home.."/catalog") or ""):gmatch("([^%z]+)%z") do
    local name,ext = path:match("([^/]+)%.(%w+)$")
    if name and path:sub(1,18)=="/mnt/us/documents/" and not byPath[path] then
        name = name:gsub("[_%c]"," ")
        local b = {path=path,title=name,key=name:lower(),ext=ext:upper()}
        books[#books+1],byPath[path]=b,b
    end
end
table.sort(books,function(a,b) return a.key<b.key end)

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
-- Called by 8-inkleaf-state.lua while KOReader is closing.
package.loaded.inkleaf_export=function()
    local list,opened=homeBooks()
    local lines={"history\t"..opened}
    local started=os.time()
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
    lines[#lines+1]="options\t"..(S:readSetting("inkleaf_compact") and 1 or 0).."\t"..(covers() and 1 or 0)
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
    self.state={progress={}}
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
    st.tab,st.filter=tab,filter
    st.compact=S:readSetting("inkleaf_compact") and 1 or 0
    st.rows=(self.dimen.h>self.dimen.w and 7 or 4)+st.compact*2
    self.visible={}
    local list=self.visible
    if tab==0 then
        local read
        list,read=homeBooks()
        self.visible=list
        st.has_last=read>0 and 1 or 0
        st.recent=read==4 and 1 or 0
        for i,b in ipairs(list) do
            b.progress=progress(b)
            st.progress[i-1]=b.progress
        end
    elseif tab==1 then
        if self.cachedFilter~=filter then
            self.filtered={}
            for _,b in ipairs(books) do
                local kind=b.ext=="EPUB" and 1 or b.ext=="PDF" and 2 or 3
                if filter==0 or filter==kind then self.filtered[#self.filtered+1]=b end
            end
            self.cachedFilter=filter
        end
        st.pages=math.max(1,math.ceil(#self.filtered/st.rows))
        page=math.max(1,math.min(st.pages,page))
        st.page=page
        for i=(page-1)*st.rows+1,math.min(#self.filtered,page*st.rows) do list[#list+1]=self.filtered[i] end
    elseif tab==2 then
        self.values=stats()
    else
        local function toggle(v) return v and "On" or "Off" end
        self.values={toggle(st.compact==1),toggle(covers()),toggle(S:readSetting("screensaver_type")=="cover"),
            toggle(vocabulary().enabled),available() and toggle(preferred()) or "Missing","›"}
    end
    st.count=#list
    self.nodes,self.count=layout.layout(st)
    self:scheduleCover()
end

function Shelf:resolve(key,i)
    local b=self.visible[i+1]
    if key=="@title" then return b.title
    elseif key=="@author" then return b.author or b.ext
    elseif key=="@percent" then return b.progress>0 and b.progress.."% read" or "Open book  ›"
    elseif key=="@short" then return tab==0 and b.progress>0 and b.progress.."%" or b.ext
    elseif key=="@value" then return tostring(self.values[i+1])
    elseif key=="@pages" then return page.." / "..self.state.pages.."   ·   "..#self.filtered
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
        if tab~=1 then return true end
        local nextPage=math.min(self.state.pages,math.max(1,page+(action==3 and -1 or 1)))
        if nextPage==page then return true end
        page=nextPage
    elseif action>=10 and action<14 then tab=action-10
    elseif action>=20 and action<24 then filter,page=action-20,1
    elseif action>=30 and action<40 then
        local b=self.visible[action-29]
        if b then require("apps/reader/readerui"):showReader(b.path) end
        return true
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
